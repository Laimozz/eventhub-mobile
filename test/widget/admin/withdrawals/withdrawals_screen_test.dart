import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/theme/app_theme.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/data/admin_withdrawals_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/data/admin_withdrawal_uncertainty_store.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/domain/models/admin_withdrawal.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/presentation/screens/admin_withdrawals_screen.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/presentation/screens/admin_withdrawal_detail_screen.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/presentation/controllers/admin_withdrawals_controller.dart';
import '../../../support/admin_withdrawal_fixtures.dart';
import '../../../unit/core/auth_interceptor_test.dart'
    show makeClient, MemorySecureBackend;
import '../../../unit/core/network_error_test.dart' show FakeAdapter, response;
import '../../../unit/router/app_router_test.dart' show TestAuth, signed;

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Inter', 'assets/fonts/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf')
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  Future<ProviderContainer> mount(WidgetTester t, FakeAdminWithdrawals repo,
      {bool detail = false,
      double width = 390,
      double scale = 1,
      double keyboard = 0}) async {
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final c = ProviderContainer(overrides: [
      apiClientProvider.overrideWithValue(
          makeClient(FakeAdapter((_) async => response('', 204)))),
      authControllerProvider
          .overrideWith(() => TestAuth(signed(UserRole.admin))),
      adminWithdrawalsRepositoryProvider.overrideWithValue(repo),
      adminWithdrawalUncertaintyStoreProvider.overrideWithValue(
          AdminWithdrawalUncertaintyStore(
              MemorySecureBackend(), 'https://qa.test', 'test')),
    ]);
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    viewInsets: EdgeInsets.only(bottom: keyboard)),
                child: child!),
            home: Scaffold(
                body: detail
                    ? const AdminWithdrawalDetailScreen(requestId: 8)
                    : const AdminWithdrawalsScreen()))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    return c;
  }

  Future<void> tap(WidgetTester t, String text) async {
    final finder = find.text(text).last;
    await t.ensureVisible(finder);
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  testWidgets('list filters page reset and no sensitive prefetch', (t) async {
    final repo = FakeAdminWithdrawals();
    await mount(t, repo);
    await t.pumpAndSettle();
    expect(find.text('Ẩn — xem chi tiết'), findsOneWidget);
    expect(find.text('001234567890'), findsNothing);
    expect(repo.details, isEmpty);
    await tap(t, 'Trang sau');
    expect(repo.lists.last, (1, null));
    for (final status in withdrawalStatuses) {
      await t
          .tap(find.widgetWithText(ChoiceChip, withdrawalStatusLabel(status)));
      await t.pumpAndSettle();
      expect(repo.lists.last, (0, status));
    }
    await t.tap(find.widgetWithText(ChoiceChip, 'Tất cả'));
    await t.pumpAndSettle();
    expect(repo.lists.last, (0, null));
    expect(repo.details, isEmpty);
  });
  testWidgets('empty error retry and loading', (t) async {
    final gate = Completer<AdminWithdrawalPage>();
    final repo = FakeAdminWithdrawals()..onList = (_, __) => gate.future;
    final c = await mount(t, repo);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    gate.completeError(ServerException(status: 403, message: 'private'));
    await t.pumpAndSettle();
    expect(find.textContaining('không có quyền'), findsOneWidget);
    repo.onList = (_, __) async =>
        AdminWithdrawalPage.fromJson(withdrawalPageJson(empty: true));
    c.invalidate(adminWithdrawalsProvider);
    await t.pumpAndSettle();
    expect(find.text('Chưa có yêu cầu'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
  });
  testWidgets('explicit reveal remasks on background and session loss',
      (t) async {
    final c = await mount(t, FakeAdminWithdrawals(), detail: true);
    await t.pumpAndSettle();
    expect(find.text('001234567890'), findsNothing);
    await tap(t, 'Xem số tài khoản');
    expect(find.text('001234567890'), findsOneWidget);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(find.text('001234567890'), findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('001234567890'), findsNothing);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await t.pumpAndSettle();
    expect(find.text('QA Organizer'), findsNothing);
  });
  for (final approve in [true, false]) {
    testWidgets('explicit $approve validation confirmation and one submission',
        (t) async {
      final repo = FakeAdminWithdrawals();
      await mount(t, repo, detail: true);
      await t.pumpAndSettle();
      await tap(t, approve ? 'Ghi nhận chuyển khoản' : 'Từ chối yêu cầu');
      await tap(t, 'Tiếp tục');
      expect(find.text('Vui lòng nhập trường này.'), findsOneWidget);
      expect(repo.writes, isEmpty);
      await t.enterText(find.byType(TextFormField), 'a' * 256);
      await tap(t, 'Tiếp tục');
      expect(find.text('Tối đa 255 ký tự.'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), ' code ');
      await tap(t, 'Tiếp tục');
      expect(repo.writes, isEmpty);
      expect(find.text('Xác nhận quyết định'), findsOneWidget);
      await tap(t, 'Xác nhận quyết định');
      expect(repo.writes, [(8, approve, 'code')]);
      expect(find.byType(AlertDialog), findsNothing);
    });
  }
  testWidgets('timeout keeps both actions disabled after dialog closes',
      (t) async {
    final repo = FakeAdminWithdrawals()
      ..onDecide = (_, __, ___) async =>
          throw const NetworkException(NetworkFailureKind.timeout, 'private');
    await mount(t, repo, detail: true);
    await t.pumpAndSettle();
    await tap(t, 'Ghi nhận chuyển khoản');
    await t.enterText(find.byType(TextFormField), 'code');
    await tap(t, 'Tiếp tục');
    await tap(t, 'Xác nhận quyết định');
    expect(find.textContaining('PENDING không chứng minh'), findsOneWidget);
    for (final label in ['Ghi nhận chuyển khoản', 'Từ chối yêu cầu']) {
      expect(
          t.widget<AppButton>(find.widgetWithText(AppButton, label)).onPressed,
          null);
    }
    await tap(t, 'Tải lại để đối chiếu');
    expect(repo.writes, hasLength(1));
  });
  testWidgets('background dismisses unsent confirmation without POST',
      (t) async {
    final repo = FakeAdminWithdrawals();
    await mount(t, repo, detail: true);
    await t.pumpAndSettle();
    await tap(t, 'Ghi nhận chuyển khoản');
    await t.enterText(find.byType(TextFormField), 'secret-code');
    await tap(t, 'Tiếp tục');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(repo.writes, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
  });
  for (final width in [320.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('detail width $width scale $scale with keyboard', (t) async {
        await mount(t, FakeAdminWithdrawals(),
            detail: true, width: width, scale: scale, keyboard: 280);
        await t.pumpAndSettle();
        await tap(t, 'Ghi nhận chuyển khoản');
        await t.enterText(find.byType(TextFormField), 'code');
        await tap(t, 'Tiếp tục');
        expect(t.takeException(), null);
        await tap(t, 'Hủy');
      });
    }
  }
  for (final detail in [false, true]) {
    testWidgets('golden ${detail ? 'detail' : 'list'}', (t) async {
      await mount(t, FakeAdminWithdrawals(), detail: detail);
      await t.pumpAndSettle();
      await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile(
              'goldens/withdrawal_${detail ? 'detail' : 'list'}.png'));
    });
  }
}

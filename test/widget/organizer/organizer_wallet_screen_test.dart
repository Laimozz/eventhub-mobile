import 'package:eventhub_mobile/features/admin/events/data/admin_events_repository_impl.dart';
import '../../support/admin_event_fixtures.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/utils/money.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/withdrawal_operation.dart';
import 'package:eventhub_mobile/core/widgets/loading_indicator.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/notifications/data/notification_repository.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:eventhub_mobile/features/organizer/data/organizer_wallet_repository_impl.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/organizer_wallet.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/withdrawal_request.dart';
import 'package:eventhub_mobile/features/organizer/presentation/controllers/organizer_wallet_controller.dart';
import '../../support/wallet_fixtures.dart';
import '../../support/notification_fixtures.dart';
import '../../support/event_fixtures.dart';
import '../../support/staff_fixtures.dart';
import '../../unit/router/app_router_test.dart' show TestAuth, signed;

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
  Future<ProviderContainer> mount(WidgetTester t, FakeWallet repo,
      {String path = '/organizer/wallet',
      UserRole role = UserRole.organizer,
      WithdrawalOperationStore? journal,
      bool settle = true}) async {
    final c = ProviderContainer(overrides: [
      adminEventsRepositoryProvider.overrideWithValue(FakeAdminEvents()),
      organizerWalletRepositoryProvider.overrideWithValue(repo),
      withdrawalOperationStoreProvider
          .overrideWithValue(journal ?? testWithdrawalStore()),
      notificationRepositoryProvider.overrideWithValue(FakeNotifications()),
      eventRepositoryProvider.overrideWithValue(FixtureEventRepository()),
      staffRepositoryProvider.overrideWithValue(FixtureStaffRepository()),
      authControllerProvider.overrideWith(() => TestAuth(signed(role)))
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go(path);
    await t.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    if (settle) await t.pumpAndSettle();
    return c;
  }

  Future<void> enter(WidgetTester t, String key, String value) async {
    final field = find.descendant(
        of: find.byKey(ValueKey(key)), matching: find.byType(TextFormField));
    await t.ensureVisible(field);
    await t.enterText(field, value);
    await t.pump();
  }

  Future<void> tap(WidgetTester t, String text) async {
    t.testTextInput.hide();
    await t.pumpAndSettle();
    await t.ensureVisible(find.text(text));
    await t.pumpAndSettle();
    await t.tap(find.text(text));
    await t.pumpAndSettle();
  }

  Future<void> fill(WidgetTester t) async {
    await enter(t, 'amount', '125000,25');
    await enter(t, 'bankName', 'QA Bank');
    await enter(t, 'accountNumber', '1234567890');
    await tap(t, 'Kiểm tra yêu cầu');
  }

  testWidgets(
      'loading then four distinct balances event revenue and masked history',
      (t) async {
    final gate = Completer<OrganizerWallet>();
    final repo = FakeWallet()..fetch = () => gate.future;
    await mount(t, repo, settle: false);
    expect(find.byType(LoadingIndicator), findsOneWidget);
    gate.complete(repo.value);
    await t.pumpAndSettle();
    expect(find.text('1.000.000,25 đ'), findsOneWidget);
    expect(find.text('Doanh thu tạm giữ'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Yêu cầu #1'), 400);
    expect(find.textContaining('••••7890'), findsOneWidget);
    expect(find.textContaining('1234567890'), findsNothing);
    expect(find.text('29/11/2026 10:00 (GMT+7)'), findsOneWidget);
    expect(repo.posts, 0);
  });
  testWidgets('empty and error retry do not fabricate balance', (t) async {
    final repo = FakeWallet()
      ..fetch = () => Future.error(StateError('offline'));
    await mount(t, repo);
    expect(find.textContaining('Không tải được ví'), findsOneWidget);
    expect(find.text('0 đ'), findsNothing);
    repo.fetch = null;
    repo.value =
        OrganizerWallet.fromJson(walletJson(available: '0', empty: true));
    repo.items = [];
    await tap(t, 'Thử lại');
    expect(find.text('Chưa có doanh thu sự kiện'), findsOneWidget);
    expect(repo.posts, 0);
  });
  testWidgets('complete history filters include all returned statuses',
      (t) async {
    final repo = FakeWallet()
      ..items = [
        WithdrawalRequest.fromJson(withdrawalJson()),
        WithdrawalRequest.fromJson(withdrawalJson(id: 2, status: 'REJECTED'))
      ];
    await mount(t, repo);
    await t.scrollUntilVisible(
        find.byType(DropdownButtonFormField<String>), 450);
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Bị từ chối').last);
    await t.pumpAndSettle();
    expect(find.text('Yêu cầu #1'), findsNothing);
    expect(find.text('Yêu cầu #2'), findsOneWidget);
    expect(repo.lists, 1);
  });
  testWidgets(
      'amount validation immediate and confirmation cancellation issues no POST',
      (t) async {
    final repo = FakeWallet();
    await mount(t, repo, path: '/organizer/withdrawals/new');
    await enter(t, 'amount', '1000000.26');
    expect(find.text('Số tiền rút không được vượt quá số dư khả dụng'),
        findsOneWidget);
    await fill(t);
    expect(repo.posts, 0);
    expect(find.text('Xác nhận yêu cầu rút tiền'), findsOneWidget);
    final dialog = t.widget<AlertDialog>(find.byType(AlertDialog));
    expect((dialog.content as Text).data, contains('••••7890'));
    expect((dialog.content as Text).data, isNot(contains('1234567890')));
    await tap(t, 'Hủy');
    expect(repo.posts, 0);
  });
  testWidgets(
      'confirmed POST held then route leave result preserves exactly one operation',
      (t) async {
    final gate = Completer<WithdrawalRequest>();
    final repo = FakeWallet()..create = (_) => gate.future;
    final c = await mount(t, repo, path: '/organizer/withdrawals/new');
    await fill(t);
    await t.tap(find.text('Xác nhận gửi'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(repo.posts, 1);
    c.read(appRouterProvider).go('/organizer/wallet');
    await t.pumpAndSettle();
    repo.value = OrganizerWallet.fromJson(walletJson(available: '875000'));
    gate.complete(WithdrawalRequest.fromJson(withdrawalJson(after: '875000')));
    await t.pumpAndSettle();
    expect(repo.posts, 1);
    expect(c.read(organizerWalletControllerProvider)!.outcome,
        WithdrawalOutcome.accepted);
    expect(find.text('875.000 đ'), findsOneWidget);
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/organizer/wallet');
  });
  testWidgets('timeout unknown survives route recreation and history refresh',
      (t) async {
    final repo = FakeWallet()
      ..create = (_) => Future.error(
          const NetworkException(NetworkFailureKind.timeout, 'timeout'));
    final c = await mount(t, repo, path: '/organizer/withdrawals/new');
    await fill(t);
    await tap(t, 'Xác nhận gửi');
    expect(find.textContaining('Chưa xác định kết quả'), findsOneWidget);
    expect(repo.posts, 1);
    c.read(appRouterProvider).go('/organizer/wallet');
    await t.pumpAndSettle();
    c.read(appRouterProvider).go('/organizer/withdrawals/new');
    await t.pumpAndSettle();
    await tap(t, 'Đối soát kết quả yêu cầu');
    expect(c.read(organizerWalletControllerProvider)!.outcome,
        WithdrawalOutcome.unknown);
    expect(repo.posts, 1);
  });
  testWidgets(
      'UNKNOWN replay reentry confirmation cancel then same-key success',
      (t) async {
    final repo = FakeWallet()
      ..create = (_) => Future.error(
          const NetworkException(NetworkFailureKind.timeout, 'timeout'));
    final c = await mount(t, repo, path: '/organizer/withdrawals/new');
    await fill(t);
    await tap(t, 'Xác nhận gửi');
    final key = repo.lastKey;
    await enter(t, 'amount', '125000.25');
    await enter(t, 'bankName', 'QA Bank');
    await enter(t, 'accountNumber', '1234567890');
    await tap(t, 'Kiểm tra và gửi lại yêu cầu cũ');
    expect(find.text('Gửi lại đúng yêu cầu cũ'), findsOneWidget);
    final dialog = t.widget<AlertDialog>(find.byType(AlertDialog));
    expect((dialog.content as Text).data, isNot(contains('1234567890')));
    await tap(t, 'Hủy');
    expect(repo.posts, 1);
    await tap(t, 'Kiểm tra và gửi lại yêu cầu cũ');
    repo.create = null;
    await tap(t, 'Xác nhận gửi lại yêu cầu cũ');
    expect(repo.posts, 2);
    expect(repo.lastKey, key);
    expect(c.read(organizerWalletControllerProvider)!.outcome,
        WithdrawalOutcome.accepted);
    expect(
        find.textContaining('chưa phải xác nhận chuyển tiền'), findsOneWidget);
  });
  testWidgets('restart lookup restores original receipt without financial POST',
      (t) async {
    final journal = testWithdrawalStore();
    await journal.prepare(
        1,
        WithdrawalDraft(Money.parse('125000.25'), 'QA Bank', '1234567890'),
        () => true);
    final repo = FakeWallet()
      ..lookup = (key) async => WithdrawalOperationResult(key,
          WithdrawalRequest.fromJson(withdrawalJson(after: '875000')), null);
    await mount(t, repo, path: '/organizer/withdrawals/new', journal: journal);
    expect(find.textContaining('Đã tạo yêu cầu #1'), findsOneWidget);
    expect(find.text('Số dư sau yêu cầu #1: 875.000 đ'), findsOneWidget);
    expect(repo.posts, 0);
    expect(repo.lookups, 1);
    expect(find.text('Bắt đầu yêu cầu khác'), findsOneWidget);
  });
  testWidgets('logout during confirmation removes bank data and cannot submit',
      (t) async {
    final repo = FakeWallet();
    final c = await mount(t, repo, path: '/organizer/withdrawals/new');
    await fill(t);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await t.pumpAndSettle();
    expect(find.text('Xác nhận gửi'), findsNothing);
    expect(find.textContaining('1234567890'), findsNothing);
    expect(repo.posts, 0);
    expect(c.read(organizerWalletControllerProvider), isNull);
  });
  for (final role in [UserRole.customer, UserRole.staff, UserRole.admin]) {
    testWidgets('$role cannot access withdrawal route', (t) async {
      final repo = FakeWallet();
      await mount(t, repo, path: '/organizer/withdrawals/new', role: role);
      expect(repo.gets, 0);
      expect(find.byKey(const ValueKey('accountNumber')), findsNothing);
    });
  }
  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (430.0, 1.3)]) {
    for (final form in [false, true]) {
      testWidgets('wallet form=$form fonts $width/$scale', (t) async {
        t.view.physicalSize = Size(width, 1100);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          t.view.resetPhysicalSize();
          t.view.resetDevicePixelRatio();
          t.platformDispatcher.clearTextScaleFactorTestValue();
        });
        await mount(t, FakeWallet(),
            path: form ? '/organizer/withdrawals/new' : '/organizer/wallet');
        expect(t.takeException(), isNull);
        await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
                'goldens/${form ? 'withdrawal' : 'wallet'}_${width.toInt()}_$scale.png'));
        if (form) {
          t.view.viewInsets = const FakeViewPadding(bottom: 300);
          await enter(t, 'accountNumber', '1234567890');
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          t.view.resetViewInsets();
        }
      });
    }
  }
}

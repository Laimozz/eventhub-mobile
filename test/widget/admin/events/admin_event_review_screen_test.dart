import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/app/theme/app_theme.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/widgets/confirmation_dialog.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/admin/events/data/admin_events_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/events/domain/models/admin_event_review.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/notifications/data/notification_repository.dart';
import '../../../support/admin_event_fixtures.dart';
import '../../../support/event_fixtures.dart';
import '../../../support/notification_fixtures.dart';
import '../../../unit/router/app_router_test.dart' show TestAuth, signed;
import '../../../unit/core/auth_interceptor_test.dart' show makeClient;
import '../../../unit/core/network_error_test.dart' show FakeAdapter, response;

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
  Future<ProviderContainer> mount(WidgetTester t, FakeAdminEvents repo,
      {String path = '/admin/events/pending',
      bool settle = true,
      double width = 390,
      double scale = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 844);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final c = ProviderContainer(overrides: [
      adminEventsRepositoryProvider.overrideWithValue(repo),
      apiClientProvider.overrideWithValue(
          makeClient(FakeAdapter((_) async => response('', 204)))),
      authControllerProvider
          .overrideWith(() => TestAuth(signed(UserRole.admin))),
      notificationRepositoryProvider.overrideWithValue(FakeNotifications()),
      eventRepositoryProvider
          .overrideWithValue(FixtureEventRepository(empty: true)),
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go(path);
    await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          routerConfig: c.read(appRouterProvider),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  padding: const EdgeInsets.only(top: 24, bottom: 24)),
              child: child!),
        )));
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
    }
    return c;
  }

  Future<void> tap(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await t.tap(find.text(text).last);
    await t.pumpAndSettle();
  }

  testWidgets('list actual card opens complete detail and safe Back',
      (t) async {
    final repo = FakeAdminEvents();
    final c = await mount(t, repo);
    expect(find.text('Nhà tổ chức QA'), findsOneWidget);
    expect(find.textContaining('SLA'), findsNothing);
    expect(find.text('Từ chối'), findsNothing);
    await tap(t, 'Xem hồ sơ');
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/admin/events/pending/42');
    expect(find.text('Phiên bản 7'), findsOneWidget);
    expect(find.textContaining('07/12/2026 00:30'), findsOneWidget);
    await t.ensureVisible(find.text('Khách mời QA'));
    await t.pumpAndSettle();
    expect(find.text('Vé QA'), findsOneWidget);
    expect(repo.decisions, isEmpty);
    await t.tap(find.byTooltip('Quay lại'));
    await t.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/admin/events/pending');
  });
  testWidgets(
      'approval confirmation cancel and receipt without pending detail GET',
      (t) async {
    final repo = FakeAdminEvents();
    await mount(t, repo, path: '/admin/events/pending/42');
    await tap(t, 'Phê duyệt');
    expect(find.byType(ConfirmationDialog), findsOneWidget);
    expect(find.textContaining('Phiên bản: 7'), findsOneWidget);
    await tap(t, 'Hủy');
    expect(repo.decisions, isEmpty);
    await tap(t, 'Phê duyệt');
    final reads = repo.details;
    await tap(t, 'Xác nhận duyệt');
    expect(find.text('Đã phê duyệt'), findsOneWidget);
    expect(repo.decisions.length, 1);
    expect(repo.details, reads);
    expect(find.text('Từ chối'), findsNothing);
  });
  testWidgets('rejection blank/too long and actual trimmed reason confirmation',
      (t) async {
    final repo = FakeAdminEvents();
    await mount(t, repo, path: '/admin/events/pending/42');
    await tap(t, 'Từ chối');
    expect(repo.decisions, isEmpty);
    expect(find.text('Vui lòng nhập lý do từ chối.'), findsWidgets);
    final field = find.byType(TextFormField);
    await t.ensureVisible(field);
    await t.enterText(field, 'x' * 256);
    await t.pump();
    await tap(t, 'Từ chối');
    expect(repo.decisions, isEmpty);
    await t.ensureVisible(field);
    await t.enterText(field, '  Cần mô tả rõ hơn  ');
    await t.pump();
    await tap(t, 'Từ chối');
    expect(find.textContaining('Lý do: Cần mô tả rõ hơn'), findsOneWidget);
    await tap(t, 'Xác nhận từ chối');
    expect(find.text('Đã từ chối'), findsOneWidget);
    expect(repo.decisions.single.$3, 'Cần mô tả rõ hơn');
  });
  testWidgets('400 reason survives;409 reload shows new version and reconfirm',
      (t) async {
    final repo = FakeAdminEvents();
    await mount(t, repo, path: '/admin/events/pending/42');
    final field = find.byType(TextFormField);
    await t.ensureVisible(field);
    await t.enterText(field, 'Lý do giữ lại');
    repo.decideWith = (_, __, ___) =>
        Future.error(ServerException(status: 400, message: 'bad input'));
    await tap(t, 'Từ chối');
    await tap(t, 'Xác nhận từ chối');
    await t.ensureVisible(find.byType(TextFormField));
    expect(find.text('Lý do giữ lại'), findsOneWidget);
    repo.decideWith = (_, __, ___) => Future.error(ServerException(
        status: 409, code: 'EVENT_VERSION_CONFLICT', message: 'conflict'));
    repo.read =
        (_) async => AdminReviewDetail.fromJson(adminDetailJson(version: 9));
    await tap(t, 'Từ chối');
    await tap(t, 'Xác nhận từ chối');
    expect(find.text('Phiên bản 9'), findsOneWidget);
    expect(repo.decisions.length, 2);
    await tap(t, 'Phê duyệt');
    expect(find.textContaining('Phiên bản: 9'), findsOneWidget);
    await tap(t, 'Hủy');
    expect(repo.decisions.length, 2);
  });
  testWidgets('UNKNOWN persists after route exit/resume and409 disappearance',
      (t) async {
    final repo = FakeAdminEvents();
    final c = await mount(t, repo, path: '/admin/events/pending/42');
    repo.decideWith = (_, __, ___) => Future.error(TimeoutException('timeout'));
    repo.read = (_) => Future.error(ServerException(
        status: 409, code: 'EVENT_NOT_PENDING', message: 'gone'));
    await tap(t, 'Phê duyệt');
    await tap(t, 'Xác nhận duyệt');
    expect(find.textContaining('Kết quả chưa xác định'), findsOneWidget);
    c.read(appRouterProvider).go('/admin/more');
    await t.pumpAndSettle();
    c.read(appRouterProvider).go('/admin/events/pending/42');
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.textContaining('Kết quả chưa xác định'), findsOneWidget);
    expect(find.text('Đã phê duyệt'), findsNothing);
    expect(repo.decisions.length, 1);
  });
  testWidgets(
      'logout while confirmation is open hides identity and never submits',
      (t) async {
    final repo = FakeAdminEvents();
    final c = await mount(t, repo, path: '/admin/events/pending/42');
    await tap(t, 'Phê duyệt');
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await t.pumpAndSettle();
    expect(find.textContaining('Nhà tổ chức QA'), findsNothing);
    expect(find.byType(ConfirmationDialog), findsNothing);
    expect(repo.decisions, isEmpty);
  });
  for (final mode in ['loading', 'empty', 'error', 'list']) {
    testWidgets('font-backed list $mode', (t) async {
      final repo = FakeAdminEvents();
      final gate = Completer<AdminPendingPage>();
      if (mode == 'loading') repo.fetch = (_) => gate.future;
      if (mode == 'empty') {
        repo.fetch = (_) async =>
            AdminPendingPage.fromJson(adminPageJson(pages: 0, items: []));
      }
      if (mode == 'error') {
        repo.fetch = (_) => Future.error(StateError('offline'));
      }
      await mount(t, repo, settle: mode != 'loading');
      await expectLater(
          find.byType(MaterialApp), matchesGoldenFile('goldens/$mode.png'));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      if (!gate.isCompleted) {
        gate.complete(AdminPendingPage.fromJson(adminPageJson()));
      }
    });
  }
  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (430.0, 1.3)]) {
    testWidgets('detail confirm keyboard SafeArea $width $scale', (t) async {
      await mount(t, FakeAdminEvents(),
          path: '/admin/events/pending/42', width: width, scale: scale);
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/detail_${width.toInt()}.png'));
      await tap(t, 'Phê duyệt');
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/confirm_${width.toInt()}.png'));
      await tap(t, 'Hủy');
      final field = find.byType(TextFormField);
      await t.ensureVisible(field);
      await t.tap(field);
      await t.enterText(field, 'Lý do từ chối QA');
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await tap(t, 'Từ chối');
      expect(t.takeException(), isNull);
      await tap(t, 'Hủy');
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}

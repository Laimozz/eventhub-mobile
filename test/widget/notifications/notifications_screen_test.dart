import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import '../../support/staff_fixtures.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/widgets/loading_indicator.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/notifications/data/notification_repository.dart';
import 'package:eventhub_mobile/features/notifications/domain/models/app_notification.dart';
import '../../support/notification_fixtures.dart';
import '../../support/event_fixtures.dart';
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
  Future<ProviderContainer> mount(WidgetTester t, FakeNotifications repo,
      {UserRole role = UserRole.customer, bool settle = true}) async {
    final c = ProviderContainer(overrides: [
      notificationRepositoryProvider.overrideWithValue(repo),
      staffRepositoryProvider.overrideWithValue(FixtureStaffRepository()),
      eventRepositoryProvider.overrideWithValue(FixtureEventRepository()),
      authControllerProvider.overrideWith(() => TestAuth(signed(role)))
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go('/common/notifications');
    await t.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    if (settle) await t.pumpAndSettle();
    return c;
  }

  testWidgets('loading then title/content/type/read/time and badge', (t) async {
    final gate = Completer<NotificationPage>();
    final repo = FakeNotifications()..fetch = (_) => gate.future;
    await mount(t, repo, settle: false);
    expect(find.byType(LoadingIndicator), findsOneWidget);
    gate.complete(notificationPage());
    await t.pumpAndSettle();
    expect(find.text('Đặt vé thành công'), findsOneWidget);
    expect(find.text('Đơn hàng'), findsOneWidget);
    expect(find.text('29/11/2026 10:00 (GMT+7)'), findsOneWidget);
    expect(find.text('Chưa đọc'), findsOneWidget);
    expect(find.text('1 chưa đọc'), findsOneWidget);
  });
  testWidgets('empty and error/retry do not invent notifications', (t) async {
    final repo = FakeNotifications()
      ..fetch = (_) => Future.error(StateError('offline'));
    await mount(t, repo);
    expect(find.text('Không tải được thông báo.'), findsOneWidget);
    repo.fetch = (_) async => notificationPage(items: [], totalPages: 0);
    await t.tap(find.text('Thử lại'));
    await t.pumpAndSettle();
    expect(find.text('Bạn không có thông báo mới'), findsOneWidget);
    expect(repo.mutations, isEmpty);
  });
  testWidgets('tap notification marks read; no unsupported deep link',
      (t) async {
    final repo = FakeNotifications();
    final c = await mount(t, repo);
    await t.tap(find.text('Đặt vé thành công'));
    await t.pumpAndSettle();
    expect(repo.mutations, [1]);
    expect(find.text('Đã đọc'), findsOneWidget);
    expect(find.text('0 chưa đọc'), findsOneWidget);
    expect(
        c
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        '/common/notifications');
  });
  testWidgets('mark all duplicate taps one mutation and authoritative count',
      (t) async {
    final gate = Completer<void>();
    final repo = FakeNotifications()..mutate = (_) => gate.future;
    await mount(t, repo);
    await t.tap(find.text('Đánh dấu tất cả đã đọc'));
    await t.pump();
    await t.tap(find.text('Đánh dấu tất cả đã đọc'));
    expect(repo.mutations, [null]);
    expect(find.text('Chưa đọc'), findsOneWidget);
    repo.read = true;
    gate.complete();
    await t.pumpAndSettle();
    expect(find.text('0 chưa đọc'), findsOneWidget);
  });
  testWidgets('mutation failure and unknown outcome never fake read',
      (t) async {
    final repo = FakeNotifications()
      ..mutate = (_) => Future.error(TimeoutException('unknown'));
    await mount(t, repo);
    await t.tap(find.text('Đánh dấu đã đọc'));
    await t.pumpAndSettle();
    expect(find.text('Chưa đọc'), findsOneWidget);
    expect(find.textContaining('Chưa xác nhận được thay đổi'), findsOneWidget);
    expect(repo.mutations, [1]);
  });
  testWidgets('pagination deduplicates and refresh resets list', (t) async {
    final repo = FakeNotifications()
      ..fetch = (p) async => notificationPage(
          page: p,
          items: [notificationJson(), if (p == 1) notificationJson(id: 2)],
          totalPages: 2);
    await mount(t, repo);
    await t.tap(find.text('Tải thêm'));
    await t.pumpAndSettle();
    expect(find.text('Đặt vé thành công'), findsNWidgets(2));
    await t.tap(find.text('Làm mới'));
    await t.pumpAndSettle();
    expect(find.text('Đặt vé thành công'), findsOneWidget);
  });
  testWidgets('poll once per60s, stop background, resume, stop logout',
      (t) async {
    final repo = FakeNotifications();
    final c = await mount(t, repo);
    final initial = repo.counts;
    await t.pump(const Duration(seconds: 61));
    await t.pumpAndSettle();
    expect(repo.counts, initial + 1);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    final stopped = repo.counts;
    await t.pump(const Duration(seconds: 120));
    expect(repo.counts, stopped);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(repo.counts, stopped + 1);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await t.pumpAndSettle();
    final loggedOut = repo.counts;
    await t.pump(const Duration(seconds: 120));
    expect(repo.counts, loggedOut);
  });
  testWidgets('STAFF route denied; no notification repository access',
      (t) async {
    final repo = FakeNotifications();
    final c = ProviderContainer(overrides: [
      notificationRepositoryProvider.overrideWithValue(repo),
      staffRepositoryProvider.overrideWithValue(FixtureStaffRepository()),
      authControllerProvider
          .overrideWith(() => TestAuth(signed(UserRole.staff)))
    ]);
    addTearDown(c.dispose);
    final router = c.read(appRouterProvider);
    router.go('/common/notifications');
    await t.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await t.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path,
        isNot('/common/notifications'));
    expect(repo.reads, 0);
    expect(repo.counts, 0);
  });
  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (430.0, 1.3)]) {
    testWidgets('notification real fonts $width $scale', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 1000);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final repo = FakeNotifications()
        ..fetch = (_) async => notificationPage(items: [
              notificationJson(),
              {
                ...notificationJson(id: 2, read: true, type: null),
                'title': null,
                'content': null
              }
            ]);
      await mount(t, repo);
      await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile(
              'goldens/notifications_${width.toInt()}_$scale.png'));
      expect(t.takeException(), isNull);
    });
  }
}

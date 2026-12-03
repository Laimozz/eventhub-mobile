import 'package:flutter/services.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_assigned_event.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/staff_events_controller.dart';
import 'package:eventhub_mobile/features/staff/presentation/widgets/staff_event_card.dart';
import '../../support/staff_fixtures.dart';
import '../../unit/router/app_router_test.dart' show TestAuth, signed;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, path) in [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Inter', 'assets/fonts/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf')
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  ProviderContainer container(FixtureStaffRepository repo) {
    final c = ProviderContainer(overrides: [
      staffRepositoryProvider.overrideWithValue(repo),
      authControllerProvider
          .overrideWith(() => TestAuth(signed(UserRole.staff)))
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Future<void> mount(WidgetTester t, ProviderContainer c) async {
    c.read(appRouterProvider).go('/staff/events');
    await t.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await t.pump();
  }

  testWidgets(
      'loading, populated DTO, status filter, refresh and eventId navigation',
      (t) async {
    final pending = Completer<List<StaffAssignedEvent>>();
    var first = true;
    final repo = FixtureStaffRepository(
        load: (_) => first
            ? (first = false, pending.future).$2
            : Future.value([StaffAssignedEvent.fromJson(staffJson())]));
    final c = container(repo);
    await mount(t, c);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    pending.complete([StaffAssignedEvent.fromJson(staffJson())]);
    await t.pumpAndSettle();
    expect(find.text('QA Staff Event 42'), findsOneWidget);
    await t.tap(find.text('Đang diễn ra'));
    await t.pumpAndSettle();
    expect(repo.filters.last.query, {'status': 'ONGOING'});
    await t.tap(find.byTooltip('Làm mới sự kiện'));
    await t.pumpAndSettle();
    expect(repo.filters.length, 3);
    await t.ensureVisible(find.text('Xem sự kiện'));
    await t.pumpAndSettle();
    await t.tap(find.text('Xem sự kiện'));
    await t.pumpAndSettle();
    expect(
        c
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        '/staff/events/42');
    expect(find.byType(StaffEventCard), findsNothing);
  });
  testWidgets('failure retry and empty result; date picker clears status',
      (t) async {
    var fail = true;
    final repo = FixtureStaffRepository(load: (_) async {
      if (fail) throw StateError('offline');
      return [];
    });
    final c = container(repo);
    await mount(t, c);
    await t.pumpAndSettle();
    expect(find.text('Không thể tải sự kiện phân công.'), findsOneWidget);
    fail = false;
    await t.tap(find.text('Thử lại'));
    await t.pumpAndSettle();
    expect(find.text('Bạn hiện chưa có ca làm việc nào được phân công'),
        findsOneWidget);
    await t.tap(find.text('Đã duyệt'));
    await t.pumpAndSettle();
    await t.tap(find.text('Chọn ngày'));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(repo.filters.last.query.keys, ['date']);
    expect(find.textContaining('UTC của máy chủ'), findsOneWidget);
  });
  testWidgets('inactive assignment cannot open detail, narrow large text fits',
      (t) async {
    t.view.physicalSize = const Size(320, 1500);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final c = container(FixtureStaffRepository(
        load: (_) async =>
            [StaffAssignedEvent.fromJson(staffJson(status: 'INACTIVE'))]));
    c.read(appRouterProvider).go('/staff/events');
    await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: EventHubApp())));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Phân công không hoạt động'));
    await t.pumpAndSettle();
    await t.tap(find.text('Phân công không hoạt động'));
    await t.pumpAndSettle();
    expect(
        c
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        '/staff/events');
    expect(t.takeException(), isNull);
  });
  test('late account A response never replaces B and resets filters', () async {
    final old = Completer<List<StaffAssignedEvent>>();
    var calls = 0;
    final repo = FixtureStaffRepository(
        load: (_) => ++calls == 1
            ? old.future
            : Future.value([StaffAssignedEvent.fromJson(staffJson(id: 43))]));
    final c = container(repo);
    final sub = c.listen(staffEventsControllerProvider, (_, __) {});
    addTearDown(sub.close);
    final oldFuture = c.read(staffEventsControllerProvider.future);
    unawaited(oldFuture.catchError((_) => <StaffAssignedEvent>[]));
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.authenticated(User(id: 2, role: UserRole.staff)));
    await c.read(staffEventsControllerProvider.future);
    old.complete([StaffAssignedEvent.fromJson(staffJson())]);
    await Future<void>.delayed(Duration.zero);
    expect(
        c.read(staffEventsControllerProvider).requireValue.single.eventId, 43);
    expect(repo.tokens.first!.isCancelled, isTrue);
  });
  test('logout clears private data and blocks late requests', () async {
    final pending = Completer<List<StaffAssignedEvent>>();
    final repo = FixtureStaffRepository(load: (_) => pending.future);
    final c = container(repo);
    final sub = c.listen(staffEventsControllerProvider, (_, __) {});
    addTearDown(sub.close);
    final old = c.read(staffEventsControllerProvider.future);
    unawaited(old.catchError((_) => <StaffAssignedEvent>[]));
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    expect(await c.read(staffEventsControllerProvider.future), isEmpty);
    pending.complete([StaffAssignedEvent.fromJson(staffJson())]);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(staffEventsControllerProvider).requireValue, isEmpty);
    expect(repo.filters.length, 1);
  });
  test('latest filter response wins and recovery hides private data', () async {
    final pending = Completer<List<StaffAssignedEvent>>();
    var calls = 0;
    final repo = FixtureStaffRepository(
        load: (_) => ++calls == 2
            ? pending.future
            : Future.value(
                [StaffAssignedEvent.fromJson(staffJson(id: calls))]));
    final c = container(repo);
    final sub = c.listen(staffEventsControllerProvider, (_, __) {});
    addTearDown(sub.close);
    await c.read(staffEventsControllerProvider.future);
    final ctrl = c.read(staffEventsControllerProvider.notifier);
    final first = ctrl.setFilter(
        const StaffEventFilter(status: StaffEventStatusFilter.approved));
    await c.pump();
    await ctrl.setFilter(
        const StaffEventFilter(status: StaffEventStatusFilter.completed));
    pending.complete([StaffAssignedEvent.fromJson(staffJson(id: 2))]);
    await first;
    expect(
        c.read(staffEventsControllerProvider).requireValue.single.eventId, 3);
    expect(repo.filters.last.query, {'status': 'COMPLETED'});
    c.read(sessionRecoveryEventProvider.notifier).state++;
    expect(await c.read(staffEventsControllerProvider.future), isEmpty);
    expect(calls, 3);
  });
  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (430.0, 1.3)]) {
    testWidgets('STF01 real fonts $width $scale', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 950);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final c = container(FixtureStaffRepository(
          load: (_) async => [StaffAssignedEvent.fromJson(staffJson())]));
      await mount(t, c);
      await t.pumpAndSettle();
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/staff_${width.toInt()}_$scale.png'));
      await t.ensureVisible(find.text('Xem sự kiện'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
  for (final role in [UserRole.customer, UserRole.organizer, UserRole.admin]) {
    test('nonstaff $role never loads assigned events', () async {
      final repo = FixtureStaffRepository();
      final c = container(repo);
      (c.read(authControllerProvider.notifier) as TestAuth).emit(signed(role));
      final sub = c.listen(staffEventsControllerProvider, (_, __) {});
      addTearDown(sub.close);
      expect(await c.read(staffEventsControllerProvider.future), isEmpty);
      expect(repo.filters, isEmpty);
    });
  }
}

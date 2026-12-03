import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_event_detail.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_ticket_stats.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/staff_event_detail_controller.dart';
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

  Future<void> mount(WidgetTester t, ProviderContainer c,
      {String path = '/staff/events/42'}) async {
    c.read(appRouterProvider).go(path);
    await t.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await t.pump();
  }

  testWidgets(
      'parallel loading, authoritative stats, detail metadata and scanner/manual round trips',
      (t) async {
    final pending = Completer<StaffEventDetail>();
    final repo = FixtureStaffRepository()..detail = (_) => pending.future;
    final c = container(repo);
    await mount(t, c);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    expect(repo.statsIds, [42]);
    expect(repo.detailIds, [42]);
    pending.complete(StaffEventDetail.fromJson(staffDetailJson()));
    await t.pumpAndSettle();
    expect(find.text('QA Staff Event 42'), findsOneWidget);
    expect(find.text('250'), findsOneWidget);
    expect(find.text('74.2%'), findsOneWidget);
    expect(find.text('Sức chứa: 100'), findsOneWidget);
    for (final (label, suffix) in [
      ('Quét mã QR', 'scan'),
      ('Tra cứu thủ công', 'lookup')
    ]) {
      await t.ensureVisible(find.text(label));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(
          c
              .read(appRouterProvider)
              .routerDelegate
              .currentConfiguration
              .last
              .matchedLocation,
          '/staff/events/42/$suffix');
      if (suffix == 'lookup') {
        expect(find.text('Check-in bằng mã đầy đủ'), findsOneWidget);
      } else {
        expect(find.text('Bật / tiếp tục camera'), findsOneWidget);
      }
      c.read(appRouterProvider).pop();
      await t.pumpAndSettle();
    }
    expect(repo.detailIds.length, 3);
    expect(repo.statsIds.length, 3);
    await t.tap(find.byTooltip('Danh sách phân công'));
    await t.pumpAndSettle();
    expect(
        c
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        '/staff/events');
  });
  for (final status in [403, 404]) {
    testWidgets('HTTP$status removes details and provides safe list recovery',
        (t) async {
      final repo = FixtureStaffRepository()
        ..detail = (_) async =>
            throw ServerException(status: status, message: 'denied');
      final c = container(repo);
      await mount(t, c);
      await t.pumpAndSettle();
      expect(find.textContaining('Bạn không có quyền'), findsOneWidget);
      expect(find.text('Quét mã QR'), findsNothing);
      await t.tap(find.byTooltip('Danh sách phân công'));
      await t.pumpAndSettle();
      expect(repo.filters.length, 1);
    });
  }
  testWidgets(
      'stats failure does not retain actions; retry displays zero totals',
      (t) async {
    final repo = FixtureStaffRepository()
      ..stats = (_) async => throw StateError('offline');
    final c = container(repo);
    await mount(t, c);
    await t.pumpAndSettle();
    expect(find.text('Quét mã QR'), findsNothing);
    repo.stats = (_) async => StaffTicketStats.fromJson({
          'totalTickets': 0,
          'checkedInTickets': 0,
          'remainingTickets': 0,
          'checkInRate': 0
        });
    await t.tap(find.text('Thử lại'));
    await t.pumpAndSettle();
    expect(find.text('0.0%'), findsOneWidget);
    expect(find.text('Chưa có vé từ đơn đã thanh toán.'), findsOneWidget);
  });
  testWidgets('invalid route ID sends no requests', (t) async {
    final repo = FixtureStaffRepository();
    final c = container(repo);
    await mount(t, c, path: '/staff/events/2147483648');
    await t.pumpAndSettle();
    expect(repo.detailIds, isEmpty);
    expect(repo.statsIds, isEmpty);
  });
  test(
      'account switch cancels old result; session invalidation discards private state',
      () async {
    final pending = Completer<StaffEventDetail>();
    var calls = 0;
    final repo = FixtureStaffRepository()
      ..detail = (id) => ++calls == 1
          ? pending.future
          : Future.value(StaffEventDetail.fromJson(
              {...staffDetailJson(id: id), 'eventName': 'Account B'}));
    final c = container(repo);
    final p = staffEventDetailControllerProvider(42);
    final sub = c.listen(p, (_, __) {});
    addTearDown(sub.close);
    final old = c.read(p.future);
    unawaited(old.catchError((_) => StaffEventDashboard(
        StaffEventDetail.fromJson(staffDetailJson()),
        StaffTicketStats.fromJson(staffStatsJson()))));
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.authenticated(User(id: 2, role: UserRole.staff)));
    expect((await c.read(p.future))!.event.eventName, 'Account B');
    pending.complete(StaffEventDetail.fromJson(staffDetailJson()));
    await c.pump();
    expect(c.read(p).requireValue!.event.eventName, 'Account B');
    expect(repo.detailTokens.first!.isCancelled, isTrue);
    c.read(sessionInvalidatedEventProvider.notifier).state++;
    expect(await c.read(p.future), isNull);
    expect(c.read(p).valueOrNull, isNull);
  });
  test('late stats after logout never repopulate either provider', () async {
    final pending = Completer<StaffTicketStats>();
    final repo = FixtureStaffRepository()..stats = (_) => pending.future;
    final c = container(repo);
    final p = staffEventDetailControllerProvider(42);
    final sub = c.listen(p, (_, __) {});
    addTearDown(sub.close);
    final old = c.read(p.future);
    unawaited(old.catchError((_) => null));
    c.read(sessionExpiredEventProvider.notifier).state++;
    expect(await c.read(p.future), isNull);
    pending.complete(StaffTicketStats.fromJson(staffStatsJson()));
    await c.pump();
    expect(c.read(p).valueOrNull, isNull);
    expect(await c.read(staffTicketStatsProvider(42).future), isNull);
    expect(repo.statsIds, [42]);
  });
  testWidgets('route switch suppresses late event A; resume refreshes event B',
      (t) async {
    final pending = Completer<StaffEventDetail>();
    final repo = FixtureStaffRepository()
      ..detail = (id) => id == 42
          ? pending.future
          : Future.value(StaffEventDetail.fromJson(staffDetailJson(id: id)));
    final c = container(repo);
    await mount(t, c);
    c.read(appRouterProvider).go('/staff/events/43');
    await t.pumpAndSettle();
    pending.complete(StaffEventDetail.fromJson(staffDetailJson()));
    await t.pumpAndSettle();
    expect(find.text('QA Staff Event 43'), findsOneWidget);
    expect(find.text('QA Staff Event 42'), findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(repo.detailIds, [42, 43, 43]);
    expect(repo.statsIds, [42, 43, 43]);
  });
  for (final role in [UserRole.customer, UserRole.organizer, UserRole.admin]) {
    test('role $role cannot call detail or stats providers', () async {
      final repo = FixtureStaffRepository();
      final c = container(repo);
      (c.read(authControllerProvider.notifier) as TestAuth).emit(signed(role));
      expect(
          await c.read(staffEventDetailControllerProvider(42).future), isNull);
      expect(await c.read(staffTicketStatsProvider(42).future), isNull);
      expect(repo.detailIds, isEmpty);
      expect(repo.statsIds, isEmpty);
    });
  }
  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (430.0, 1.3)]) {
    testWidgets('STF02 real fonts $width $scale', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 1000);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final c = container(FixtureStaffRepository());
      await mount(t, c);
      await t.pumpAndSettle();
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/detail_${width.toInt()}_$scale.png'));
      await t.ensureVisible(find.text('Tra cứu thủ công'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/stats_${width.toInt()}_$scale.png'));
    });
  }
}

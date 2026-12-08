import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/admin/statistics/data/admin_statistics_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/statistics/domain/models/admin_statistics.dart';
import 'package:eventhub_mobile/features/admin/statistics/presentation/controllers/admin_statistics_controller.dart';
import '../../../support/admin_statistics_fixtures.dart';
import '../../router/app_router_test.dart' show TestAuth, signed;
import '../../core/auth_interceptor_test.dart' show makeClient;
import '../../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  ProviderContainer mount(FakeAdminStatistics repo, {AuthState? auth}) {
    final c = ProviderContainer(overrides: [
      adminStatisticsRepositoryProvider.overrideWithValue(repo),
      apiClientProvider.overrideWithValue(
          makeClient(FakeAdapter((_) async => response('', 204)))),
      authControllerProvider
          .overrideWith(() => TestAuth(auth ?? signed(UserRole.admin))),
    ]);
    addTearDown(c.dispose);
    c.listen(adminOverviewProvider, (_, __) {});
    c.listen(adminMonthlyProvider(6), (_, __) {});
    c.listen(adminStatusesProvider, (_, __) {});
    c.listen(adminCategoriesProvider, (_, __) {});
    return c;
  }

  Future<void> settle(ProviderContainer c) async {
    await c.pump();
    await Future.wait([
      c
          .read(adminOverviewProvider.future)
          .then<void>((_) {}, onError: (Object _) {}),
      c
          .read(adminMonthlyProvider(6).future)
          .then<void>((_) {}, onError: (Object _) {}),
      c
          .read(adminStatusesProvider.future)
          .then<void>((_) {}, onError: (Object _) {}),
      c
          .read(adminCategoriesProvider.future)
          .then<void>((_) {}, onError: (Object _) {}),
    ]);
  }

  test('initial reads are independent and shared listeners deduplicate',
      () async {
    final repo = FakeAdminStatistics();
    final c = mount(repo);
    final extra = c.listen(adminOverviewProvider, (_, __) {});
    await settle(c);
    expect(repo.calls, ['overview', 'monthly/6', 'statuses', 'categories']);
    expect(
        c.read(adminOverviewProvider).requireValue!.totalUsers, BigInt.from(4));
    extra.close();
  });
  for (final failure in [
    const NetworkException(NetworkFailureKind.timeout, 'timeout'),
    ServerException(status: 401, message: 'expired'),
    ServerException(status: 403, message: 'denied'),
    ServerException(status: 500, message: 'server')
  ]) {
    test(
        'partial ${failure.runtimeType} ${failure is ServerException ? failure.status : 'timeout'} and retry preserves other sections',
        () async {
      final repo = FakeAdminStatistics()
        ..onMonthly = (_) async => throw failure;
      final c = mount(repo);
      await settle(c);
      expect(c.read(adminMonthlyProvider(6)).hasError, isTrue);
      final overview = c.read(adminOverviewProvider).requireValue;
      expect(c.read(adminStatusesProvider).requireValue, hasLength(2));
      repo.onMonthly = null;
      c.invalidate(adminMonthlyProvider(6));
      await settle(c);
      expect(c.read(adminMonthlyProvider(6)).requireValue, hasLength(1));
      expect(c.read(adminOverviewProvider).requireValue, same(overview));
      expect(repo.calls.where((v) => v == 'overview'), hasLength(1));
    });
  }
  test('new refresh wins over late old response', () async {
    final gate = Completer<AdminOverview>();
    final repo = FakeAdminStatistics()..onOverview = () => gate.future;
    final c = mount(repo);
    repo.onOverview = () async => AdminOverview.fromJson(
        {'totalUsers': 99, 'totalEvents': 0, 'totalTicketsSold': 0});
    c.invalidate(adminOverviewProvider);
    await settle(c);
    gate.complete(overviewFixture());
    await c.pump();
    expect(c.read(adminOverviewProvider).requireValue!.totalUsers,
        BigInt.from(99));
    expect(repo.tokens.first!.isCancelled, isTrue);
  });
  test(
      'months keyed independently; late six-month response cannot replace twelve',
      () async {
    final gate = Completer<List<AdminMonthlyStatistic>>();
    final repo = FakeAdminStatistics()
      ..onMonthly = (m) async => m == 6 ? gate.future : [];
    final c = mount(repo);
    final sub = c.listen(adminMonthlyProvider(12), (_, __) {});
    expect(await c.read(adminMonthlyProvider(12).future), isEmpty);
    gate.complete(fixtureList(monthlyJson, AdminMonthlyStatistic.fromJson));
    await settle(c);
    expect(c.read(adminMonthlyProvider(12)).requireValue, isEmpty);
    sub.close();
  });
  for (final auth in [
    const AuthState.unauthenticated(),
    const AuthState.initial(),
    const AuthState.recoveryRequired(),
    ...UserRole.values.where((r) => r != UserRole.admin).map(signed)
  ]) {
    test('no reads without verified ADMIN ${auth.status} ${auth.user?.role}',
        () async {
      final repo = FakeAdminStatistics();
      final c = mount(repo, auth: auth);
      await settle(c);
      expect(repo.calls, isEmpty);
      expect(c.read(adminOverviewProvider).requireValue, isNull);
    });
  }
  test('restored ADMIN starts reads after initial auth only', () async {
    final repo = FakeAdminStatistics();
    final c = mount(repo, auth: const AuthState.initial());
    await settle(c);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(signed(UserRole.admin));
    await settle(c);
    expect(repo.calls, hasLength(4));
  });
  for (final transition in ['logout', 'account', 'role', 'recovery']) {
    test('late results isolated after $transition', () async {
      final gate = Completer<AdminOverview>();
      final repo = FakeAdminStatistics()..onOverview = () => gate.future;
      final c = mount(repo);
      repo.onOverview = () async => AdminOverview.fromJson(
          {'totalUsers': 99, 'totalEvents': 0, 'totalTicketsSold': 0});
      (c.read(authControllerProvider.notifier) as TestAuth)
          .emit(switch (transition) {
        'account' =>
          const AuthState.authenticated(User(id: 2, role: UserRole.admin)),
        'role' => signed(UserRole.customer),
        'recovery' => const AuthState.recoveryRequired(),
        _ => const AuthState.unauthenticated(),
      });
      await settle(c);
      gate.complete(overviewFixture());
      await c.pump();
      expect(c.read(adminOverviewProvider).requireValue?.totalUsers,
          transition == 'account' ? BigInt.from(99) : isNull);
      expect(repo.tokens.first!.isCancelled, isTrue);
    });
  }
  test('session invalidation hides data and no requests during recovery',
      () async {
    final repo = FakeAdminStatistics();
    final c = mount(repo);
    await settle(c);
    c.read(sessionRecoveryEventProvider.notifier).state++;
    await settle(c);
    expect(c.read(adminOverviewProvider).requireValue, isNull);
    expect(repo.calls, hasLength(4));
  });
  test('background cancels pending reads; resume reloads each section once',
      () async {
    final repo = FakeAdminStatistics();
    final c = mount(repo);
    await settle(c);
    c.read(statisticsForegroundProvider.notifier).state = false;
    await settle(c);
    c.invalidate(adminOverviewProvider);
    await settle(c);
    expect(repo.calls, hasLength(4));
    c.read(statisticsForegroundProvider.notifier).state = true;
    await settle(c);
    expect(repo.calls, hasLength(8));
  });
  test('epoch change rejects late response even before auth UI changes',
      () async {
    final gate = Completer<AdminOverview>();
    final repo = FakeAdminStatistics()..onOverview = () => gate.future;
    final c = mount(repo);
    final pending = c.read(adminOverviewProvider.future);
    final rejected =
        expectLater(pending, throwsA(isA<SessionChangedException>()));
    final client = c.read(apiClientProvider);
    final oldEpoch = client.session!.epoch;
    await client.request<Object?>('/api/auth/logout', method: 'POST');
    expect(client.session!.epoch, greaterThan(oldEpoch));
    gate.complete(overviewFixture());
    await rejected;
    expect(c.read(adminOverviewProvider).hasError, isTrue);
  });
  test('provider disposal cancels token and discards late completion',
      () async {
    final gate = Completer<AdminOverview>();
    final repo = FakeAdminStatistics()..onOverview = () => gate.future;
    final c = ProviderContainer(overrides: [
      adminStatisticsRepositoryProvider.overrideWithValue(repo),
      apiClientProvider.overrideWithValue(
          makeClient(FakeAdapter((_) async => response('', 204)))),
      authControllerProvider
          .overrideWith(() => TestAuth(signed(UserRole.admin))),
    ]);
    c.listen(adminOverviewProvider, (_, __) {});
    c.dispose();
    expect(repo.tokens.single!.isCancelled, isTrue);
    gate.complete(overviewFixture());
    await Future<void>.delayed(Duration.zero);
  });
}

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/admin/events/data/admin_events_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/events/domain/models/admin_event_review.dart';
import 'package:eventhub_mobile/features/admin/events/presentation/controllers/admin_pending_events_controller.dart';
import 'package:eventhub_mobile/features/admin/events/presentation/controllers/admin_event_review_controller.dart';
import '../../../support/admin_event_fixtures.dart';
import '../../router/app_router_test.dart' show TestAuth, signed;
import '../../core/auth_interceptor_test.dart' show makeClient;
import '../../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  ProviderContainer mount(FakeAdminEvents repo,
      {UserRole role = UserRole.admin}) {
    final c = ProviderContainer(overrides: [
      adminEventsRepositoryProvider.overrideWithValue(repo),
      apiClientProvider.overrideWithValue(
          makeClient(FakeAdapter((_) async => response('', 204)))),
      authControllerProvider.overrideWith(() => TestAuth(signed(role))),
    ]);
    addTearDown(c.dispose);
    c.listen(adminPendingEventsProvider, (_, __) {});
    c.listen(adminReviewProvider(42), (_, __) {});
    c.read(adminReviewActionsProvider);
    return c;
  }

  Future<AdminReviewDetail> loaded(ProviderContainer c) async {
    await c.read(adminReviewProvider(42).notifier).ready;
    return c.read(adminReviewProvider(42)).requireValue!;
  }

  Future<void> reconcile(ProviderContainer c) async {
    await c.pump();
    await c.read(adminReviewProvider(42).notifier).ready;
    await c.read(adminPendingEventsProvider.notifier).ready;
  }

  for (final role in UserRole.values.where((r) => r != UserRole.admin)) {
    test('no list/detail request for $role', () async {
      final repo = FakeAdminEvents();
      final c = mount(repo, role: role);
      await reconcile(c);
      expect(repo.reads, 0);
      expect(repo.details, 0);
      await c
          .read(adminReviewActionsProvider.notifier)
          .submit(AdminReviewDetail.fromJson(adminDetailJson()), reject: false);
      expect(repo.decisions, isEmpty);
    });
  }
  test('pagination deduplicates IDs; single next request; refresh resets page',
      () async {
    final gate = Completer<AdminPendingPage>();
    final repo = FakeAdminEvents()
      ..fetch = (p) async => p == 0
          ? AdminPendingPage.fromJson(adminPageJson(pages: 2))
          : gate.future;
    final c = mount(repo);
    final list = c.read(adminPendingEventsProvider.notifier);
    await list.ready;
    final more = list.loadMore();
    await list.loadMore();
    expect(repo.pages, [0, 1]);
    gate.complete(AdminPendingPage.fromJson(adminPageJson(
        page: 1,
        pages: 2,
        items: [adminPendingJson(), adminPendingJson(id: 43)])));
    await more;
    expect(
        c.read(adminPendingEventsProvider).requireValue!.items.map((e) => e.id),
        [42, 43]);
    await list.refresh();
    expect(c.read(adminPendingEventsProvider).requireValue!.page, 0);
  });
  test('next-page error preserves old list with retry and empty refresh',
      () async {
    final repo = FakeAdminEvents()
      ..fetch = (p) async {
        if (p == 1) throw StateError('offline');
        return AdminPendingPage.fromJson(adminPageJson(pages: 2));
      };
    final c = mount(repo);
    final list = c.read(adminPendingEventsProvider.notifier);
    await list.ready;
    await list.loadMore();
    expect(c.read(adminPendingEventsProvider).requireValue!.items.length, 1);
    expect(c.read(adminPendingEventsProvider).requireValue!.message, isNotNull);
    repo.fetch = (_) async =>
        AdminPendingPage.fromJson(adminPageJson(pages: 0, items: []));
    await list.refresh();
    expect(c.read(adminPendingEventsProvider).requireValue!.items, isEmpty);
  });
  test('late page is discarded after newer refresh', () async {
    final gate = Completer<AdminPendingPage>();
    final repo = FakeAdminEvents()..fetch = (_) => gate.future;
    final c = mount(repo);
    final list = c.read(adminPendingEventsProvider.notifier);
    final first = list.ready;
    await Future<void>.delayed(Duration.zero);
    repo.fetch = (_) async => AdminPendingPage.fromJson(
        adminPageJson(items: [adminPendingJson(id: 43)]));
    await list.refresh();
    gate.complete(AdminPendingPage.fromJson(adminPageJson()));
    await first;
    expect(
        c.read(adminPendingEventsProvider).requireValue!.items.single.id, 43);
  });
  for (final reject in [false, true]) {
    test(
        'confirmed ${reject ? 'reject' : 'approve'} retains receipt and refreshes queue',
        () async {
      final repo = FakeAdminEvents();
      final c = mount(repo);
      final d = await loaded(c);
      final a = c.read(adminReviewActionsProvider.notifier);
      a.reason(42, '  Hồ sơ thiếu nội dung  ');
      final before = c.read(adminQueueRevisionProvider);
      await a.submit(d, reject: reject);
      expect(a.action(42).phase, ReviewPhase.confirmed);
      expect(a.action(42).result!.status, reject ? 'REJECTED' : 'APPROVED');
      expect(repo.decisions.single,
          (42, '7', reject ? 'Hồ sơ thiếu nội dung' : null));
      expect(c.read(adminQueueRevisionProvider), before + 1);
      expect(a.canSubmit(d), isFalse);
    });
  }
  test('rapid approve/reject is one POST; submission survives detail disposal',
      () async {
    final gate = Completer<AdminReviewResult>();
    final repo = FakeAdminEvents()..decideWith = (_, __, ___) => gate.future;
    final c = mount(repo);
    final d = await loaded(c);
    final a = c.read(adminReviewActionsProvider.notifier);
    final first = a.submit(d, reject: false);
    await a.submit(d, reject: true);
    c.invalidate(adminReviewProvider(42));
    await c.pump();
    expect(a.action(42).phase, ReviewPhase.submitting);
    expect(repo.decisions.length, 1);
    gate.complete(AdminReviewResult.fromJson(adminResultJson()));
    await first;
    expect(a.action(42).phase, ReviewPhase.confirmed);
  });
  for (final error in [
    TimeoutException('timeout'),
    ServerException(status: 500, message: 'failure'),
    const FormatException('malformed success')
  ]) {
    test('$error UNKNOWN survives missing/nonpending detail and navigation',
        () async {
      final repo = FakeAdminEvents();
      final c = mount(repo);
      final d = await loaded(c);
      repo.decideWith = (_, __, ___) => Future.error(error);
      repo.read = (_) => Future.error(ServerException(
          status: 409, code: 'EVENT_NOT_PENDING', message: 'not pending'));
      final a = c.read(adminReviewActionsProvider.notifier);
      await a.submit(d, reject: false);
      await reconcile(c);
      expect(a.action(42).phase, ReviewPhase.unknown);
      expect(a.action(42).result, isNull);
      c.invalidate(adminReviewProvider(42));
      await reconcile(c);
      expect(a.action(42).phase, ReviewPhase.unknown);
      expect(repo.decisions.length, 1);
      expect(a.reopen(d), isFalse);
      await a.submit(d, reject: false);
      expect(repo.decisions.length, 1);
    });
  }
  test('UNKNOWN fresh pending revision needs explicit reopen and confirmation',
      () async {
    final repo = FakeAdminEvents();
    final c = mount(repo);
    final d = await loaded(c);
    final a = c.read(adminReviewActionsProvider.notifier);
    repo.decideWith = (_, __, ___) => Future.error(TimeoutException('timeout'));
    await a.submit(d, reject: false);
    await reconcile(c);
    final fresh = c.read(adminReviewProvider(42)).requireValue!;
    expect(a.canSubmit(fresh), isFalse);
    expect(a.reopen(fresh), isTrue);
    expect(repo.decisions.length, 1);
    expect(a.canSubmit(fresh), isTrue);
  });
  test('409 version conflict discards old revision and preserves reason',
      () async {
    final repo = FakeAdminEvents();
    final c = mount(repo);
    final d = await loaded(c);
    final a = c.read(adminReviewActionsProvider.notifier);
    a.reason(42, 'Giữ lý do');
    repo.decideWith = (_, __, ___) => Future.error(ServerException(
        status: 409, code: 'EVENT_VERSION_CONFLICT', message: 'conflict'));
    repo.read =
        (_) async => AdminReviewDetail.fromJson(adminDetailJson(version: 9));
    await a.submit(d, reject: true);
    await reconcile(c);
    expect(a.canSubmit(d), isFalse);
    expect(a.action(42).reason, 'Giữ lý do');
    final fresh = c.read(adminReviewProvider(42)).requireValue!;
    expect(fresh.version.toString(), '9');
    expect(a.canSubmit(fresh), isTrue);
    expect(repo.decisions.length, 1);
  });
  for (final status in [400, 401, 403, 404, 409]) {
    test('HTTP$status explicit outcome and no duplicate mutation', () async {
      final repo = FakeAdminEvents();
      final c = mount(repo);
      final d = await loaded(c);
      final a = c.read(adminReviewActionsProvider.notifier);
      a.reason(42, 'Lý do được giữ');
      repo.decideWith = (_, __, ___) => Future.error(ServerException(
          status: status,
          code: status == 409 ? 'EVENT_NOT_PENDING' : null,
          message: 'error'));
      repo.read =
          (_) => Future.error(ServerException(status: 404, message: 'missing'));
      await a.submit(d, reject: true);
      await reconcile(c);
      expect(a.action(42).phase,
          status == 400 ? ReviewPhase.failed : ReviewPhase.blocked);
      expect(a.action(42).reason, 'Lý do được giữ');
      expect(a.action(42).result, isNull);
      expect(repo.decisions.length, 1);
    });
  }
  test('blank rejection never calls repository', () async {
    final repo = FakeAdminEvents();
    final c = mount(repo);
    final d = await loaded(c);
    await c.read(adminReviewActionsProvider.notifier).submit(d, reject: true);
    expect(repo.decisions, isEmpty);
  });
  test(
      'logout/account switch clears all private data; late read/action ignored',
      () async {
    final gate = Completer<AdminReviewResult>();
    final repo = FakeAdminEvents()..decideWith = (_, __, ___) => gate.future;
    final c = mount(repo);
    final d = await loaded(c);
    final a = c.read(adminReviewActionsProvider.notifier);
    final pending = a.submit(d, reject: false);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await c.pump();
    expect(c.read(adminReviewActionsProvider), isEmpty);
    expect(c.read(adminReviewProvider(42)).asData?.value, isNull);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.authenticated(User(id: 2, role: UserRole.admin)));
    await reconcile(c);
    gate.complete(AdminReviewResult.fromJson(adminResultJson()));
    await pending;
    expect(c.read(adminReviewActionsProvider), isEmpty);
  });
  test('old detail response cannot leak after same-role account switch',
      () async {
    final gate = Completer<AdminReviewDetail>();
    final repo = FakeAdminEvents()..read = (_) => gate.future;
    final c = mount(repo);
    final first = c.read(adminReviewProvider(42).notifier).ready;
    await Future<void>.delayed(Duration.zero);
    repo.read =
        (_) async => AdminReviewDetail.fromJson(adminDetailJson(version: 10));
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.authenticated(User(id: 2, role: UserRole.admin)));
    await reconcile(c);
    gate.complete(AdminReviewDetail.fromJson(adminDetailJson()));
    await first;
    expect(
        c.read(adminReviewProvider(42)).requireValue!.version.toString(), '10');
  });
}

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/admin/users/data/admin_users_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/users/domain/models/admin_user.dart';
import 'package:eventhub_mobile/features/admin/users/presentation/controllers/admin_users_controller.dart';
import '../../../support/admin_user_fixtures.dart';
import '../../router/app_router_test.dart' show TestAuth, signed;
import '../../core/auth_interceptor_test.dart' show makeClient;
import '../../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  ProviderContainer mount(FakeAdminUsers repo, {AuthState? auth}) {
    final c = ProviderContainer(overrides: [
      adminUsersRepositoryProvider.overrideWithValue(repo),
      apiClientProvider.overrideWithValue(
          makeClient(FakeAdapter((_) async => response('', 204)))),
      authControllerProvider
          .overrideWith(() => TestAuth(auth ?? signed(UserRole.admin))),
    ]);
    addTearDown(c.dispose);
    c.listen(adminUsersProvider, (_, __) {});
    c.read(adminUserActionsProvider);
    return c;
  }

  Future<void> settle(ProviderContainer c) async {
    await c.pump();
    await c.read(adminUsersProvider.notifier).ready;
  }

  AdminUser row(ProviderContainer c) =>
      c.read(adminUsersProvider).requireValue!.items.first;
  test('server pagination deduplicates IDs and boundary does not fetch',
      () async {
    final repo = FakeAdminUsers()
      ..onList = (_, __, p) async => AdminUsersPage.fromJson(usersPageJson(
          page: p,
          pages: 2,
          items: [adminUserJson(), if (p == 1) adminUserJson(id: 3)]));
    final c = mount(repo);
    await settle(c);
    final list = c.read(adminUsersProvider.notifier);
    await list.loadMore();
    await list.loadMore();
    expect(repo.queries, [('', null, 0), ('', null, 1)]);
    expect(c.read(adminUsersProvider).requireValue!.items.map((u) => u.id),
        [2, 3]);
    await list.refresh();
    expect(c.read(adminUsersProvider).requireValue!.page, 0);
  });
  test('loadMore single flight; failure preserves list and retry', () async {
    final gate = Completer<AdminUsersPage>();
    final repo = FakeAdminUsers()
      ..onList = (_, __, p) async => p == 0
          ? AdminUsersPage.fromJson(usersPageJson(pages: 2))
          : gate.future;
    final c = mount(repo);
    await settle(c);
    final list = c.read(adminUsersProvider.notifier);
    final pending = list.loadMore();
    await list.loadMore();
    gate.completeError(
        const NetworkException(NetworkFailureKind.timeout, 'timeout'));
    await pending;
    expect(repo.queries, hasLength(2));
    expect(c.read(adminUsersProvider).requireValue!.items, hasLength(1));
    expect(c.read(adminUsersProvider).requireValue!.message, isNotNull);
    repo.onList = (_, __, p) async =>
        AdminUsersPage.fromJson(usersPageJson(page: p, pages: 2));
    await list.loadMore();
    expect(c.read(adminUsersProvider).requireValue!.page, 1);
  });
  test(
      'debounced search preserves literal query, role resets page, stale result discarded',
      () async {
    final gate = Completer<AdminUsersPage>();
    final repo = FakeAdminUsers()..onList = (_, __, ___) => gate.future;
    final c = mount(repo);
    await Future<void>.delayed(Duration.zero);
    final list = c.read(adminUsersProvider.notifier);
    list.search('old');
    list.search(' name%!_ ');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(repo.queries, hasLength(1));
    repo.onList = (_, __, p) async => AdminUsersPage.fromJson(
        usersPageJson(page: p, items: [adminUserJson(id: 9)]));
    await Future<void>.delayed(const Duration(milliseconds: 230));
    await settle(c);
    gate.complete(AdminUsersPage.fromJson(usersPageJson()));
    await c.pump();
    expect(row(c).id, 9);
    expect(repo.queries.last, ('name%!_', null, 0));
    list.role('ADMIN');
    await settle(c);
    expect(repo.queries.last, ('name%!_', 'ADMIN', 0));
  });
  test('role selection during debounce uses latest keyword and sends one query',
      () async {
    final repo = FakeAdminUsers();
    final c = mount(repo);
    await settle(c);
    final list = c.read(adminUsersProvider.notifier);
    list.search('new');
    list.role('STAFF');
    await settle(c);
    await Future<void>.delayed(const Duration(milliseconds: 420));
    expect(repo.queries, [('', null, 0), ('new', 'STAFF', 0)]);
  });
  for (final auth in [
    const AuthState.unauthenticated(),
    const AuthState.initial(),
    const AuthState.recoveryRequired(),
    ...UserRole.values.where((r) => r != UserRole.admin).map(signed)
  ]) {
    test('no Admin reads or creates ${auth.status}/${auth.user?.role}',
        () async {
      final repo = FakeAdminUsers();
      final c = mount(repo, auth: auth);
      await settle(c);
      await c
          .read(adminUserActionsProvider.notifier)
          .create(createUserFixture());
      expect(repo.queries, isEmpty);
      expect(repo.mutations, isEmpty);
    });
  }
  test('restoration starts reads; recovery invalidates data', () async {
    final repo = FakeAdminUsers();
    final c = mount(repo, auth: const AuthState.initial());
    await settle(c);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(signed(UserRole.admin));
    await settle(c);
    expect(repo.queries, hasLength(1));
    c.read(sessionRecoveryEventProvider.notifier).state++;
    await settle(c);
    expect(c.read(adminUsersProvider).requireValue, isNull);
  });
  test('self-lock, unknown status and stale object blocked on direct actions',
      () async {
    final repo = FakeAdminUsers()
      ..onList = (_, __, ___) async => AdminUsersPage.fromJson(
          usersPageJson(items: [adminUserJson(id: 1, role: 'ADMIN')]));
    final c = mount(repo);
    await settle(c);
    final actions = c.read(adminUserActionsProvider.notifier);
    await actions.status(row(c));
    await actions.status(AdminUser.fromJson(adminUserJson()));
    expect(repo.mutations, isEmpty);
    repo.onList = (_, __, ___) async => AdminUsersPage.fromJson(
        usersPageJson(items: [adminUserJson(status: 'FUTURE')]));
    await c.read(adminUsersProvider.notifier).refresh();
    await actions.status(row(c));
    expect(repo.mutations, isEmpty);
  });
  test(
      'create only supported roles, local errors, authoritative success refreshes list',
      () async {
    final repo = FakeAdminUsers();
    final c = mount(repo);
    await settle(c);
    final actions = c.read(adminUserActionsProvider.notifier);
    await actions.create(createUserFixture(role: 'ADMIN'));
    expect(repo.mutations, isEmpty);
    for (final role in creatableUserRoles) {
      await actions.create(createUserFixture(role: role));
      await settle(c);
      expect(actions.action(0).phase, UserActionPhase.confirmed);
    }
    expect(repo.mutations, ['create', 'create']);
    expect(repo.queries, hasLength(3));
  });
  for (final create in [true, false]) {
    test(
        '${create ? 'create' : 'status'} duplicate blocked across route disposal, timeout UNKNOWN and explicit reconciliation',
        () async {
      final gate = Completer<AdminUser>();
      final repo = FakeAdminUsers();
      repo.onCreate = (_) => gate.future;
      repo.onStatus = (_, __) => gate.future;
      final c = mount(repo);
      await settle(c);
      final actions = c.read(adminUserActionsProvider.notifier);
      final user = row(c), key = create ? 0 : 2;
      Future<void> send() =>
          create ? actions.create(createUserFixture()) : actions.status(user);
      final first = send();
      await send();
      c.invalidate(adminUsersProvider);
      await settle(c);
      await send();
      expect(repo.mutations, hasLength(1));
      gate.completeError(
          const NetworkException(NetworkFailureKind.timeout, 'timeout'));
      await first;
      await settle(c);
      expect(actions.action(key).phase, UserActionPhase.unknown);
      await send();
      expect(repo.mutations, hasLength(1));
      expect(actions.canReconcile(key), isTrue);
      expect(actions.acknowledge(key), isTrue);
      expect(actions.action(key).phase, UserActionPhase.idle);
      expect(repo.mutations, hasLength(1));
    });
  }
  for (final (status, code) in [
    (400, 'VALIDATION_ERROR'),
    (403, 'FORBIDDEN'),
    (404, 'USER_NOT_FOUND'),
    (409, 'EMAIL_ALREADY_EXISTS'),
    (409, 'CANNOT_LOCK_SELF'),
    (409, 'DATA_CONFLICT'),
    (500, 'ERROR')
  ]) {
    test('action error $status/$code mapped and no retry', () async {
      final repo = FakeAdminUsers()
        ..onCreate = (_) async => throw ServerException(
            status: status,
            message: 'secret payload',
            code: code,
            errors: {'email': 'secret payload'});
      final c = mount(repo);
      await settle(c);
      final actions = c.read(adminUserActionsProvider.notifier);
      await actions.create(createUserFixture());
      await settle(c);
      expect(
          actions.action(0).phase,
          status == 500
              ? UserActionPhase.unknown
              : status == 400 || code == 'EMAIL_ALREADY_EXISTS'
                  ? UserActionPhase.failed
                  : UserActionPhase.blocked);
      expect(actions.action(0).message, isNot(contains('secret payload')));
      expect(actions.action(0).fields.toString(),
          isNot(contains('secret payload')));
      expect(repo.mutations, hasLength(1));
    });
  }
  for (final transition in ['logout', 'account', 'role', 'epoch']) {
    test('late mutation discarded after $transition', () async {
      final gate = Completer<AdminUser>();
      final repo = FakeAdminUsers()..onCreate = (_) => gate.future;
      final c = mount(repo);
      await settle(c);
      final actions = c.read(adminUserActionsProvider.notifier);
      final first = actions.create(createUserFixture());
      if (transition == 'epoch') {
        await c
            .read(apiClientProvider)
            .request<Object?>('/api/auth/logout', method: 'POST');
      } else {
        (c.read(authControllerProvider.notifier) as TestAuth)
            .emit(switch (transition) {
          'account' =>
            const AuthState.authenticated(User(id: 9, role: UserRole.admin)),
          'role' => signed(UserRole.customer),
          _ => const AuthState.unauthenticated(),
        });
        await settle(c);
      }
      gate.complete(AdminUser.fromJson(adminUserJson(id: 3)));
      await first;
      expect(actions.action(0).phase, isNot(UserActionPhase.confirmed));
      expect(repo.mutations, hasLength(1));
    });
  }
  test('late read cannot leak across two Admin accounts and query resets',
      () async {
    final gate = Completer<AdminUsersPage>();
    final repo = FakeAdminUsers()..onList = (_, __, ___) => gate.future;
    final c = mount(repo);
    await Future<void>.delayed(Duration.zero);
    repo.onList = (_, __, ___) async =>
        AdminUsersPage.fromJson(usersPageJson(items: [adminUserJson(id: 8)]));
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.authenticated(User(id: 9, role: UserRole.admin)));
    await settle(c);
    gate.complete(AdminUsersPage.fromJson(usersPageJson()));
    await c.pump();
    expect(row(c).id, 8);
    expect(repo.tokens.first!.isCancelled, isTrue);
    expect(c.read(adminUsersQueryProvider), (keyword: '', role: null));
  });
  for (final code in ['USER_NOT_FOUND', 'CANNOT_LOCK_SELF', 'DATA_CONFLICT']) {
    test('status $code requires fresh reconciliation never success', () async {
      final repo = FakeAdminUsers()
        ..onStatus = (_, __) async => throw ServerException(
            status: code == 'USER_NOT_FOUND' ? 404 : 409,
            code: code,
            message: 'denied');
      final c = mount(repo);
      await settle(c);
      final actions = c.read(adminUserActionsProvider.notifier);
      await actions.status(row(c));
      await settle(c);
      expect(actions.action(2).phase, UserActionPhase.blocked);
      await actions.status(row(c));
      expect(repo.mutations, hasLength(1));
      expect(actions.acknowledge(2), isTrue);
      expect(repo.mutations, hasLength(1));
    });
  }
  test('background stops list reads and resume performs GET only', () async {
    final repo = FakeAdminUsers();
    final c = mount(repo);
    await settle(c);
    c.read(adminUsersForegroundProvider.notifier).state = false;
    await settle(c);
    await c.read(adminUsersProvider.notifier).refresh();
    expect(repo.queries, hasLength(1));
    c.read(adminUsersForegroundProvider.notifier).state = true;
    await settle(c);
    expect(repo.queries, hasLength(2));
    expect(repo.mutations, isEmpty);
  });
}

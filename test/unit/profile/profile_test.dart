import 'dart:async';
import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/profile/data/profile_repository_impl.dart';
import 'package:eventhub_mobile/features/profile/domain/models/user_profile.dart';
import 'package:eventhub_mobile/features/profile/presentation/controllers/profile_controller.dart';
import '../../support/profile_fixtures.dart';
import '../router/app_router_test.dart' show TestAuth, signed;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  ProviderContainer mount(FakeProfile repo,
      {UserRole role = UserRole.customer}) {
    final client =
        ApiClient(baseUrl: 'http://localhost:8080', cookieJar: CookieJar());
    final c = ProviderContainer(overrides: [
      apiClientProvider.overrideWithValue(client),
      profileRepositoryProvider.overrideWithValue(repo),
      authControllerProvider.overrideWith(() => TestAuth(signed(role)))
    ]);
    c.listen(profileControllerProvider, (_, __) {});
    addTearDown(() {
      c.dispose();
      client.close();
    });
    return c;
  }

  test('profile exact nullable DTO and read-only identity omitted from edit',
      () {
    final p = UserProfile.fromJson(
        {...profileJson(), 'phone': null, 'city': null, 'avatarUrl': null});
    expect(p.user.id, 1);
    expect(p.dateOfBirth, '1996-08-15');
    expect(p.city, isNull);
    expect(p.editable.keys, ProfileValidation.fields);
    expect(
        () => UserProfile.fromJson(
            {...profileJson(), 'dateOfBirth': '2026-02-30'}),
        throwsFormatException);
    expect(() => UserProfile.fromJson({...profileJson(), 'city': 7}),
        throwsFormatException);
  });
  test('repository exact GET PUT payloads and CSRF; no server owned fields',
      () async {
    final adapter = FakeAdapter((r) async => response(
        jsonEncode(
            r.path.endsWith('/password') ? {'message': 'OK'} : profileJson()),
        200));
    final client = ApiClient(
        baseUrl: 'http://localhost:8080',
        cookieJar: CookieJar(),
        adapter: adapter,
        enableSession: false);
    addTearDown(client.close);
    final repo = ProfileRepositoryImpl(client);
    await repo.get();
    await repo.save({
      ...UserProfile.fromJson(profileJson()).editable,
      'role': 'ADMIN',
      'id': '9',
      'avatarUrl': 'evil'
    });
    await repo.changePassword('Old123!x', 'New123!x', 'New123!x');
    expect(adapter.requests.map((r) => r.method), ['GET', 'PUT', 'PUT']);
    expect(adapter.requests.map((r) => r.path),
        ['/api/users/me', '/api/users/me', '/api/users/me/password']);
    expect((adapter.requests[1].data as Map).keys, ProfileValidation.fields);
    expect(adapter.requests.last.data, {
      'currentPassword': 'Old123!x',
      'newPassword': 'New123!x',
      'confirmPassword': 'New123!x'
    });
    for (final r in adapter.requests.skip(1)) {
      expect(r.headers['X-CSRF-Protection'], '1');
    }
  });
  for (final value in [
    'short',
    'abcdefgh',
    'ABCDEFGH',
    'Abcdefgh',
    'Abcd1234',
    'A1!bcde',
    'A1!${'a' * 70}',
    'Abc123!\n'
  ]) {
    test(
        'password rejects unsupported strength/length ${value.length} ${value.hashCode}',
        () => expect(ProfileValidation.password('Old123!x', value, value),
            contains('newPassword')));
  }
  test('password boundary same and confirmation validation', () {
    expect(ProfileValidation.password('Old123!x', 'New123!x', 'New123!x'),
        isEmpty);
    expect(
        ProfileValidation.password(
            'Old123!x', 'A1!${'a' * 69}', 'A1!${'a' * 69}'),
        isEmpty);
    expect(ProfileValidation.password('Old123!x', 'Old123!x', 'Old123!x'),
        contains('newPassword'));
    expect(ProfileValidation.password('', 'New123!x', 'mismatch').keys,
        containsAll(['currentPassword', 'confirmPassword']));
  });
  test('profile validation normalizes phone and exact calendar date', () {
    expect(ProfileValidation.field('phone', '0908 123.456'), isNull);
    expect(ProfileValidation.field('phone', '123'), isNotNull);
    expect(ProfileValidation.field('email', 'no@dot'), isNotNull);
    expect(ProfileValidation.field('fullName', ' '), isNotNull);
    expect(ProfileValidation.date('2999-01-01'), isNotNull);
    expect(ProfileValidation.date('1996-02-29'), isNull);
    expect(ProfileValidation.field('gender', 'x' * 21), isNotNull);
    expect(ProfileValidation.field('city', 'x' * 101), isNotNull);
    expect(
        ProfileValidation.field('preferredCategories', 'x' * 256), isNotNull);
  });
  for (final role in UserRole.values) {
    test('profile role $role', () async {
      final repo = FakeProfile()
        ..value =
            UserProfile.fromJson(profileJson(role: role.name.toUpperCase()));
      final c = mount(repo, role: role);
      await c.read(profileControllerProvider.notifier).ready;
      expect(repo.gets, profileRole(role) ? 1 : 0);
    });
  }
  test('save locks duplicates refetches and syncs server display identity',
      () async {
    final gate = Completer<UserProfile>();
    final repo = FakeProfile()..write = (_) => gate.future;
    final c = mount(repo);
    final n = c.read(profileControllerProvider.notifier);
    await n.ready;
    final a = n.save(repo.value.editable);
    expect(await n.save(repo.value.editable), isFalse);
    expect(repo.saves, 1);
    repo.value = UserProfile.fromJson(profileJson(name: 'Server normalized'));
    gate.complete(repo.value);
    expect(await a, isTrue);
    expect(repo.gets, 2);
    expect(c.read(authControllerProvider).user!.fullName, 'Server normalized');
    expect(
        c.read(profileControllerProvider).valueOrNull!.profile!.user.fullName,
        'Server normalized');
  });
  test('late save after account switch cannot overwrite profile/auth',
      () async {
    final gate = Completer<UserProfile>();
    final repo = FakeProfile()..write = (_) => gate.future;
    final c = mount(repo);
    final n = c.read(profileControllerProvider.notifier);
    await n.ready;
    final a = n.save(repo.value.editable);
    repo.value = UserProfile.fromJson(profileJson(id: 2, name: 'Second'));
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(AuthState.authenticated(repo.value.user));
    c.read(profileControllerProvider);
    await n.ready;
    gate.complete(UserProfile.fromJson(profileJson()));
    expect(await a, isFalse);
    expect(c.read(profileControllerProvider).valueOrNull!.profile!.user.id, 2);
    expect(repo.gets, 2);
  });
  test(
      'late GET logout and failed new-account fetch retain no old private data',
      () async {
    final repo = FakeProfile();
    final c = mount(repo);
    final n = c.read(profileControllerProvider.notifier);
    await n.ready;
    final gate = Completer<UserProfile>();
    repo.fetch = () => gate.future;
    final load = n.refresh();
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    expect(c.read(profileControllerProvider).valueOrNull, isNull);
    gate.complete(repo.value);
    await load;
    expect(c.read(profileControllerProvider).valueOrNull, isNull);
    repo.fetch = () => Future.error(StateError('offline'));
    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(User(id: 2, role: UserRole.customer)));
    c.read(profileControllerProvider);
    await n.ready;
    expect(c.read(profileControllerProvider).hasError, isTrue);
    expect(c.read(profileControllerProvider).valueOrNull, isNull);
  });
  test('mismatched backend identity rejected without auth change', () async {
    final repo = FakeProfile()
      ..value = UserProfile.fromJson(profileJson(id: 2));
    final c = mount(repo);
    await c.read(profileControllerProvider.notifier).ready;
    expect(c.read(profileControllerProvider).hasError, isTrue);
    expect(c.read(authControllerProvider).user!.id, 1);
  });
  test('password duplicate lock timeout uncertain no automatic retry',
      () async {
    final gate = Completer<void>();
    final repo = FakeProfile()..password = () => gate.future;
    final c = mount(repo);
    final n = c.read(profileControllerProvider.notifier);
    await n.ready;
    final a = n.changePassword('Old123!x', 'New123!x', 'New123!x');
    expect(await n.changePassword('Old123!x', 'New123!x', 'New123!x'), isFalse);
    gate.completeError(
        const NetworkException(NetworkFailureKind.timeout, 'timeout'));
    expect(await a, isFalse);
    expect(c.read(profileControllerProvider).valueOrNull!.uncertain, isTrue);
    expect(await n.changePassword('Old123!x', 'New123!x', 'New123!x'), isFalse);
    expect(repo.passwords, 1);
  });
  for (final status in [400, 403, 404, 409, 500]) {
    test('server $status safe feedback and field errors', () async {
      final repo = FakeProfile()
        ..write = (_) => Future.error(ServerException(
            status: status,
            message: 'do not echo secrets',
            errors: {'email': 'submitted private value', 'unknown': 'secret'}));
      final c = mount(repo);
      final n = c.read(profileControllerProvider.notifier);
      await n.ready;
      expect(await n.save(repo.value.editable), isFalse);
      final s = c.read(profileControllerProvider).valueOrNull!;
      expect(s.uncertain, status == 500);
      expect(s.message, isNot(contains('secrets')));
      expect(s.fields, isNot(contains('unknown')));
    });
  }
  test(
      'session invalidation drops password completion and sync cannot reactivate auth',
      () async {
    final gate = Completer<void>();
    final repo = FakeProfile()..password = () => gate.future;
    final c = mount(repo);
    final n = c.read(profileControllerProvider.notifier);
    await n.ready;
    final a = n.changePassword('Old123!x', 'New123!x', 'New123!x');
    c.read(sessionInvalidatedEventProvider.notifier).state++;
    c.read(profileControllerProvider);
    gate.complete();
    expect(await a, isFalse);
    expect(c.read(authControllerProvider).isAuthenticated, isFalse);
    expect(
        c
            .read(authControllerProvider.notifier)
            .updateProfileIdentity(repo.value.user, 0),
        isFalse);
  });
}

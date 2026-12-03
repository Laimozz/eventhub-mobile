import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/network/api_endpoints.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/auth/data/auth_repository_impl.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/domain/repositories/auth_repository.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_form_state.dart';
import 'package:eventhub_mobile/features/auth/presentation/screens/auth_form_support.dart';
import '../core/auth_interceptor_test.dart' show makeClient, cookies;
import '../core/network_error_test.dart' show FakeAdapter, response;

ResponseBody loginResponse([String role = 'CUSTOMER']) => response(
        jsonEncode({
          'id': 1,
          'email': 'user@example.test',
          'fullName': 'Test User',
          'role': role,
          'phone': null,
          'avatarUrl': null
        }),
        200,
        headers: {
          'set-cookie': [
            'access_token=test; Path=/api; HttpOnly; Secure; Max-Age=900',
            'refresh_token=test; Path=/api/auth; HttpOnly; Secure; Max-Age=604800'
          ]
        });

ProviderContainer containerFor(ApiClient client, {AuthRepository? repository}) {
  final container = ProviderContainer(overrides: [
    apiClientProvider.overrideWithValue(client),
    if (repository != null) authRepositoryProvider.overrideWithValue(repository)
  ]);
  addTearDown(container.dispose);
  return container;
}

void main() {
  for (final role in [
    'CUSTOMER',
    'STAFF',
    'ORGANIZER',
    'ADMIN',
    'UNRECOGNIZED'
  ]) {
    test(
        'login maps $role, preserves cookie/CSRF and publishes verified identity',
        () async {
      final adapter = FakeAdapter((_) async => loginResponse(role));
      final client = makeClient(adapter);
      final container = containerFor(client);
      expect(
          await container
              .read(authControllerProvider.notifier)
              .login(email: ' USER@EXAMPLE.TEST ', password: 'keep spaces '),
          isTrue);
      final user = container.read(authControllerProvider).user!;
      expect(user.role, UserRole.fromWire(role));
      expect(user.fullName, 'Test User');
      expect(user.email, 'user@example.test');
      expect(jsonDecode(adapter.bodies.single),
          {'email': 'user@example.test', 'password': 'keep spaces '});
      expect(adapter.requests.single.headers['Accept'], 'application/json');
      expect(adapter.requests.single.headers['X-CSRF-Protection'], '1');
      expect((await cookies(client)).map((c) => c.name),
          containsAll(['access_token', 'refresh_token']));
      expect((await cookies(client)).every((c) => c.httpOnly), isTrue);
    });
  }
  for (final role in [UserRole.customer, UserRole.organizer]) {
    test('registration $role consumes 201 text without authenticating',
        () async {
      // Spring's String converter negotiates the raw acknowledgement against
      // Accept. A JSON-only request labels that text JSON and cannot be decoded.
      final adapter = FakeAdapter((options) async => response(
          'Registration successful', 201,
          contentType:
              options.headers['Accept'] == 'text/plain, application/json;q=0.9'
                  ? 'text/plain'
                  : 'application/json'));
      final client = makeClient(adapter);
      final container = containerFor(client);
      expect(
          await container.read(authControllerProvider.notifier).register(
              email: ' USER@EXAMPLE.TEST ',
              password: '12345678',
              fullName: ' Test ',
              role: role,
              phone: ' 0123 '),
          isTrue);
      expect(jsonDecode(adapter.bodies.single), {
        'email': 'user@example.test',
        'password': '12345678',
        'fullName': 'Test',
        'role': role.name.toUpperCase(),
        'phone': '0123'
      });
      expect(container.read(authControllerProvider).isAuthenticated, isFalse);
      expect(await cookies(client), isEmpty);
      expect(adapter.requests.single.headers['X-CSRF-Protection'], '1');
    });
  }
  for (final label in ['invalid credentials', 'locked account']) {
    test('$label shares safe 401 message and never refreshes', () async {
      final refresh = FakeAdapter((_) async => loginResponse());
      final client = makeClient(
          FakeAdapter((_) async => response('{"message":"secret"}', 401)),
          refresh: refresh);
      final container = containerFor(client);
      expect(
          await container
              .read(authControllerProvider.notifier)
              .login(email: 'u@e.test', password: 'secret'),
          isFalse);
      expect(container.read(authFormStateProvider).message,
          'Email hoặc mật khẩu không chính xác');
      expect(container.read(authControllerProvider).isAuthenticated, isFalse);
      expect(refresh.requests, isEmpty);
    });
  }
  for (final status in [400, 403, 409, 500]) {
    test('registration HTTP $status maps safe feedback and field errors',
        () async {
      final client = makeClient(FakeAdapter((_) async => response(
          jsonEncode({
            'message': 'secret',
            'errors': {
              'email': 'secret',
              'passwordWithinByteLimit': 'secret',
              'unexpected': 'secret'
            }
          }),
          status)));
      final container = containerFor(client);
      expect(
          await container.read(authControllerProvider.notifier).register(
              email: 'u@e.test',
              password: '12345678',
              fullName: 'Test',
              role: UserRole.customer),
          isFalse);
      final feedback = container.read(authFormStateProvider);
      expect(feedback.message, isNot(contains('secret')));
      expect(feedback.busy, isFalse);
      if (status == 409) {
        expect(feedback.fields['email'], 'Email đã được sử dụng');
      }
      if (status == 400) {
        expect(feedback.fields.keys, unorderedEquals(['email', 'password']));
        expect(
            feedback.fields.values.every((v) => !v.contains('secret')), isTrue);
      }
    });
  }
  for (final registration in [false, true]) {
    test(
        'network error releases ${registration ? 'register' : 'login'} submit lock',
        () async {
      final client = makeClient(FakeAdapter((options) async =>
          throw DioException(
              requestOptions: options,
              type: DioExceptionType.connectionError)));
      final container = containerFor(client);
      final controller = container.read(authControllerProvider.notifier);
      expect(
          await (registration
              ? controller.register(
                  email: 'u@e.test',
                  password: '12345678',
                  fullName: 'Test',
                  role: UserRole.customer)
              : controller.login(email: 'u@e.test', password: '12345678')),
          isFalse);
      expect(container.read(authFormStateProvider).message,
          contains('Kiểm tra mạng'));
      expect(container.read(authFormStateProvider).busy, isFalse);
    });
  }
  test(
      'pending login deduplicates calls; logout rejects stale result and cookies; new login works',
      () async {
    final entered = Completer<void>(), gate = Completer<ResponseBody>();
    var count = 0;
    late ProviderContainer container;
    final adapter = FakeAdapter((options) async {
      if (options.path == ApiEndpoints.logout) return response('', 204);
      if (count++ == 0) {
        entered.complete();
        return gate.future;
      }
      return loginResponse('STAFF');
    });
    final client = makeClient(adapter,
        invalidated: () =>
            container.read(sessionInvalidatedEventProvider.notifier).state++);
    container = containerFor(client);
    final controller = container.read(authControllerProvider.notifier);
    final pending = controller.login(email: 'u@e.test', password: '12345678');
    await entered.future;
    expect(container.read(authFormStateProvider).busy, isTrue);
    expect(await controller.login(email: 'u@e.test', password: 'duplicate'),
        isFalse);
    final logout = client.request<void>(ApiEndpoints.logout, method: 'POST');
    expect(container.read(authControllerProvider).isAuthenticated, isFalse);
    gate.complete(loginResponse());
    expect(await pending, isFalse);
    await logout;
    expect(await cookies(client), isEmpty);
    expect(await controller.login(email: 'u@e.test', password: '12345678'),
        isTrue);
    expect(container.read(authControllerProvider).user!.role, UserRole.staff);
    expect(count, 2);
  });
  test('late repository continuation cannot publish an old epoch after logout',
      () async {
    final client = makeClient(FakeAdapter((_) async => response('', 204)));
    final gate = Completer<LoginResult>();
    final container = containerFor(client, repository: DelayedRepository(gate));
    final epoch = client.session!.epoch;
    final pending = container
        .read(authControllerProvider.notifier)
        .login(email: 'u@e.test', password: '12345678');
    await client.request<void>(ApiEndpoints.logout, method: 'POST');
    gate.complete(
        LoginResult(const User(id: 1, role: UserRole.customer), epoch));
    expect(await pending, isFalse);
    expect(container.read(authControllerProvider).isAuthenticated, isFalse);
  });
  test('malformed login response fails closed', () async {
    final client =
        makeClient(FakeAdapter((_) async => response('{"id":1}', 200)));
    final container = containerFor(client);
    expect(
        await container
            .read(authControllerProvider.notifier)
            .login(email: 'u@e.test', password: '12345678'),
        isFalse);
    expect(container.read(authControllerProvider).isAuthenticated, isFalse);
  });
  test('registration completing after logout cannot report navigable success',
      () async {
    final entered = Completer<void>(), gate = Completer<ResponseBody>();
    final client = makeClient(FakeAdapter((options) async {
      if (options.path == ApiEndpoints.logout) return response('', 204);
      entered.complete();
      return gate.future;
    }));
    final container = containerFor(client);
    final pending = container.read(authControllerProvider.notifier).register(
        email: 'u@e.test',
        password: '12345678',
        fullName: 'Test',
        role: UserRole.customer);
    await entered.future;
    await client.request<void>(ApiEndpoints.logout, method: 'POST');
    gate.complete(
        response('Registration successful', 201, contentType: 'text/plain'));
    expect(await pending, isFalse);
    expect(container.read(authControllerProvider).isAuthenticated, isFalse);
  });
  test('registration rejects a UserResponse in place of the 201 text contract',
      () async {
    final container = containerFor(
        makeClient(FakeAdapter((_) async => response('{"id":1}', 201))));
    expect(
        await container.read(authControllerProvider.notifier).register(
            email: 'u@e.test',
            password: '12345678',
            fullName: 'Test',
            role: UserRole.customer),
        isFalse);
    expect(container.read(authControllerProvider).isAuthenticated, isFalse);
  });
  test('register rejects unapproved roles before sending', () async {
    final adapter = FakeAdapter((_) async => response('', 201));
    final container = containerFor(makeClient(adapter));
    await expectLater(
        container.read(authRepositoryProvider).register(
            email: 'u@e.test',
            password: '12345678',
            fullName: 'Test',
            role: UserRole.admin),
        throwsArgumentError);
    expect(adapter.requests, isEmpty);
  });
  test(
      'form validation matches required/length/UTF8 boundaries without invented strength rules',
      () {
    expect(AuthValidation.email(''), isNotNull);
    expect(AuthValidation.email('invalid'), isNotNull);
    expect(AuthValidation.email(' u@localhost '), isNull);
    expect(AuthValidation.password(''), isNotNull);
    expect(AuthValidation.password('1234567', registration: true), isNotNull);
    expect(AuthValidation.password('12345678', registration: true), isNull);
    expect(
        AuthValidation.password(List.filled(24, '€').join(),
            registration: true),
        isNull);
    expect(
        AuthValidation.password(List.filled(25, '€').join(),
            registration: true),
        isNotNull);
    expect(AuthValidation.fullName('  '), isNotNull);
    expect(AuthValidation.phone(List.filled(21, '1').join()), isNotNull);
  });
}

class DelayedRepository implements AuthRepository {
  @override
  Future<LoginResult?> restore({bool retryStorage = false}) =>
      throw UnimplementedError();
  @override
  Future<void> logout() => throw UnimplementedError();
  DelayedRepository(this.gate);
  final Completer<LoginResult> gate;
  @override
  Future<LoginResult> login(
          {required String email, required String password}) =>
      gate.future;
  @override
  Future<void> register(
          {required String email,
          required String password,
          required String fullName,
          required UserRole role,
          String? phone}) =>
      throw const SessionChangedException();
}

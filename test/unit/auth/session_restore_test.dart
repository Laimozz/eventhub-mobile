import 'package:eventhub_mobile/features/admin/events/data/admin_events_repository_impl.dart';
import '../../support/admin_event_fixtures.dart';
import 'package:eventhub_mobile/features/profile/data/profile_repository_impl.dart';
import '../../support/profile_fixtures.dart';
import 'package:eventhub_mobile/features/notifications/data/notification_repository.dart';
import '../../support/notification_fixtures.dart';
import 'package:eventhub_mobile/features/tickets/data/ticket_repository_impl.dart';
import 'package:eventhub_mobile/features/tickets/domain/models/electronic_ticket.dart';
import '../../support/ticket_fixtures.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import '../../support/event_fixtures.dart';
import 'dart:async';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/storage/cookie_storage.dart';
import 'package:eventhub_mobile/core/network/api_endpoints.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_form_state.dart';
import '../core/auth_interceptor_test.dart'
    show seed, cookies, MemorySecureBackend, origin;
import '../core/network_error_test.dart' show FakeAdapter, response;
import 'auth_flow_test.dart' show loginResponse;

class SessionHarness {
  SessionHarness(
      {Future<ResponseBody> Function(RequestOptions)? send,
      Future<ResponseBody> Function(RequestOptions)? refresh,
      SecureCookieBackend? storage}) {
    adapter = FakeAdapter(send ?? (_) async => response('', 204));
    refresher = FakeAdapter(refresh ?? (_) async => loginResponse());
    client = ApiClient(
        baseUrl: origin,
        adapter: adapter,
        refreshAdapter: refresher,
        secureStorage: storage ?? MemorySecureBackend(),
        onSessionInvalidated: () =>
            container.read(sessionInvalidatedEventProvider.notifier).state++,
        onSessionExpired: () =>
            container.read(sessionExpiredEventProvider.notifier).state++,
        onSessionRecovery: () =>
            container.read(sessionRecoveryEventProvider.notifier).state++);
    addTearDown(client.close);
    container = ProviderContainer(overrides: [
      adminEventsRepositoryProvider.overrideWithValue(FakeAdminEvents()),
      notificationRepositoryProvider.overrideWithValue(FakeNotifications()),
      profileRepositoryProvider.overrideWithValue(FakeProfile()),
      ticketRepositoryProvider.overrideWithValue(FixtureTicketRepository()
        ..respond = (_, __) async => const TicketPage([], 0, 20, 0, 0)),
      eventRepositoryProvider
          .overrideWithValue(FixtureEventRepository(empty: true)),
      apiClientProvider.overrideWithValue(client)
    ]);
    addTearDown(container.dispose);
    controller = container.read(authControllerProvider.notifier);
  }
  late final FakeAdapter adapter, refresher;
  late final ApiClient client;
  late final ProviderContainer container;
  late final AuthController controller;
  AuthState get state => container.read(authControllerProvider);
}

void main() {
  test('no stored cookies: explicit initial then guest without HTTP', () async {
    final h = SessionHarness();
    final pending = h.controller.restoreSession();
    expect(h.state.status, AuthStatus.initial);
    await pending;
    expect(h.state.status, AuthStatus.unauthenticated);
    expect(h.adapter.requests, isEmpty);
    expect(h.refresher.requests, isEmpty);
  });
  test(
      'valid persisted refresh restores verified user and shares startup flight',
      () async {
    final storage = MemorySecureBackend();
    final original = SessionHarness(storage: storage);
    await seed(original.client);
    original.client.close();
    final h = SessionHarness(storage: storage);
    final first = h.controller.restoreSession();
    expect(identical(first, h.controller.restoreSession()), isTrue);
    await first;
    expect(h.state.user!.role, UserRole.customer);
    expect(h.refresher.requests.length, 1);
    expect(h.refresher.requests.single.headers['X-CSRF-Protection'], '1');
    expect((await cookies(h.client)).every((c) => c.value == 'test'), isTrue);
  });
  test('valid access-only session uses existing /users/me', () async {
    final h = SessionHarness(send: (_) async => loginResponse('ORGANIZER'));
    await h.client.session!.cookies.access(
        (jar) => jar.saveFromResponse(Uri.parse('$origin/api/auth/login'), [
              Cookie.fromSetCookieValue(
                  'access_token=access; Path=/api; HttpOnly; Secure; Max-Age=900')
            ]));
    await h.controller.restoreSession();
    expect(h.adapter.requests.single.path, '/api/users/me');
    expect(h.refresher.requests, isEmpty);
    expect(h.state.user!.role, UserRole.organizer);
  });
  test('expired access with valid refresh restores via one rotation', () async {
    final h = SessionHarness();
    await seed(h.client);
    await h.client.session!.cookies.access((jar) => jar.saveFromResponse(
            Uri.parse('$origin/api/auth/login'), [
          Cookie.fromSetCookieValue(
              'access_token=expired; Path=/api; Max-Age=0')
        ]));
    await h.controller.restoreSession();
    expect(h.state.isAuthenticated, isTrue);
    expect(h.refresher.requests.length, 1);
  });
  test('invalid refresh401 clears durable cookies and identity', () async {
    final h = SessionHarness(refresh: (_) async => response('{}', 401));
    await seed(h.client);
    await h.controller.restoreSession();
    expect(h.state.status, AuthStatus.unauthenticated);
    expect(h.client.session!.blocked, isTrue);
    expect(await cookies(h.client), isEmpty);
  });
  test('expired stored cookies produce guest without an unnecessary request',
      () async {
    final h = SessionHarness();
    await h.client.session!.cookies.access((jar) => jar.saveFromResponse(
            Uri.parse('$origin/api/auth/login'), [
          Cookie.fromSetCookieValue(
              'refresh_token=expired; Path=/api/auth; Max-Age=0')
        ]));
    await h.controller.restoreSession();
    expect(h.state.status, AuthStatus.unauthenticated);
    expect(h.refresher.requests, isEmpty);
  });
  for (final failure in ['offline', 'timeout', '500', '403', 'malformed']) {
    test('$failure restore retains cookies, enters recovery and retries safely',
        () async {
      var fail = true;
      final h = SessionHarness(refresh: (options) async {
        if (!fail) return loginResponse();
        if (failure == 'offline' || failure == 'timeout') {
          throw DioException(
              requestOptions: options,
              type: failure == 'offline'
                  ? DioExceptionType.connectionError
                  : DioExceptionType.receiveTimeout);
        }
        return response(
            '{}', failure == 'malformed' ? 200 : int.parse(failure));
      });
      await seed(h.client);
      await h.controller.restoreSession();
      expect(h.state.status, AuthStatus.recoveryRequired);
      expect((await cookies(h.client)).isNotEmpty, isTrue);
      expect(h.refresher.requests.length, 1);
      fail = false;
      await h.controller.restoreSession(retryStorage: true);
      expect(h.state.isAuthenticated, isTrue);
      expect(h.refresher.requests.length, 2);
    });
  }
  test('secure read failure recovers without deleting session', () async {
    final storage = MemorySecureBackend();
    final first = SessionHarness(storage: storage);
    await seed(first.client);
    first.client.close();
    storage.failRead = true;
    final h = SessionHarness(storage: storage);
    await h.controller.restoreSession();
    expect(h.state.status, AuthStatus.recoveryRequired);
    expect(h.refresher.requests, isEmpty);
    storage.failRead = false;
    await h.controller.restoreSession(retryStorage: true);
    expect(h.state.isAuthenticated, isTrue);
  });
  test(
      'logout during restore blocks synchronously; late refresh cannot save cookies or publish',
      () async {
    final entered = Completer<void>(), gate = Completer<ResponseBody>();
    final h = SessionHarness(refresh: (_) {
      entered.complete();
      return gate.future;
    });
    await seed(h.client);
    final restoring = h.controller.restoreSession();
    await entered.future;
    final logout = h.controller.logout();
    expect(h.client.session!.blocked, isTrue);
    expect(h.state.status, AuthStatus.unauthenticated);
    gate.complete(loginResponse());
    await logout;
    await restoring;
    expect(await cookies(h.client), isEmpty);
    expect(h.state.status, AuthStatus.unauthenticated);
    await h.controller.restoreSession();
    expect(h.refresher.requests.length, 1);
  });
  test('logout during secure read cannot initiate a refresh in a later epoch',
      () async {
    final backend = GatedReadBackend();
    final h = SessionHarness(storage: backend);
    final restoring = h.controller.restoreSession();
    await backend.entered.future;
    final logout = h.controller.logout();
    backend.gate.complete();
    await logout;
    await restoring;
    expect(h.refresher.requests, isEmpty);
    expect(h.state.isAuthenticated, isFalse);
  });
  test(
      'logout coalesces, clears private identity/feedback and epoch-dependent providers',
      () async {
    final entered = Completer<void>(), gate = Completer<ResponseBody>();
    final h = SessionHarness(send: (_) {
      entered.complete();
      return gate.future;
    });
    await seed(h.client);
    await h.controller.restoreSession();
    // Future private features must depend on the existing invalidation event,
    // not keep account-specific state in an independent global provider.
    final privateCache = Provider<List<String>>((ref) {
      ref.watch(sessionInvalidatedEventProvider);
      return <String>[];
    });
    final cache = h.container.read(privateCache)
      ..add('account A private value');
    h.container.read(authFormStateProvider.notifier).state =
        const AuthFormState(message: 'old feedback');
    final first = h.controller.logout();
    final second = h.controller.logout();
    expect(identical(first, second), isTrue);
    expect(h.state.user, isNull);
    expect(h.container.read(authFormStateProvider).message, isNull);
    expect(identical(cache, h.container.read(privateCache)), isFalse);
    expect(h.container.read(privateCache), isEmpty);
    await entered.future;
    expect(h.adapter.requests.single.headers['X-CSRF-Protection'], '1');
    expect(
        h.adapter.requests.single.headers.containsKey('cookie') ||
            h.adapter.requests.single.headers.containsKey('Cookie'),
        isTrue);
    gate.complete(response('', 204));
    final result = await first;
    expect(result.serverAcknowledged, isTrue);
    expect(result.cookiesCleared, isTrue);
    expect(await cookies(h.client), isEmpty);
  });
  for (final failure in [
    DioExceptionType.connectionError,
    DioExceptionType.receiveTimeout
  ]) {
    test('logout $failure clears local cookies but reports server uncertainty',
        () async {
      final h = SessionHarness(
          send: (o) async =>
              throw DioException(requestOptions: o, type: failure));
      await seed(h.client);
      await h.controller.restoreSession();
      final result = await h.controller.logout();
      expect(result.serverAcknowledged, isFalse);
      expect(result.cookiesCleared, isTrue);
      expect(result.message, contains('Chưa xác nhận'));
      expect(h.state.status, AuthStatus.unauthenticated);
      expect(await cookies(h.client), isEmpty);
      expect(h.adapter.requests.length, 1);
    });
  }
  test('failed durable clear stays blocked and can retry logout erasure',
      () async {
    final storage = MemorySecureBackend();
    final h = SessionHarness(storage: storage);
    await seed(h.client);
    storage.failWrite = true;
    final result = await h.controller.logout();
    expect(result.cookiesCleared, isFalse);
    expect(h.state.status, AuthStatus.unauthenticated);
    expect(h.client.session!.blocked, isTrue);
    await h.controller.restoreSession(retryStorage: true);
    expect(h.state.isAuthenticated, isFalse);
    storage.failWrite = false;
    expect((await h.controller.logout()).cookiesCleared, isTrue);
    expect(await cookies(h.client), isEmpty);
  });
  test(
      'logout during login cannot resurrect; fresh login after logout succeeds',
      () async {
    final entered = Completer<void>(), gate = Completer<ResponseBody>();
    var logins = 0;
    final h = SessionHarness(send: (options) async {
      if (options.path == ApiEndpoints.logout) return response('', 204);
      if (logins++ == 0) {
        entered.complete();
        return gate.future;
      }
      return loginResponse('STAFF');
    });
    final login =
        h.controller.login(email: 'test@example.test', password: 'not-real');
    await entered.future;
    final logout = h.controller.logout();
    gate.complete(loginResponse());
    expect(await login, isFalse);
    await logout;
    expect(await cookies(h.client), isEmpty);
    expect(h.state.isAuthenticated, isFalse);
    expect(
        await h.controller
            .login(email: 'test@example.test', password: 'not-real'),
        isTrue);
    expect(h.state.user!.role, UserRole.staff);
  });
  test(
      'explicit logout erases corrupt owned storage without touching other namespaces',
      () async {
    final storage = MemorySecureBackend();
    final first = SessionHarness(storage: storage);
    await seed(first.client);
    final owned = storage.values.keys.single;
    first.client.close();
    storage.values[owned] = 'corrupt secure data';
    storage.values['unrelated.namespace'] = 'preserve';
    final h = SessionHarness(
        storage: storage,
        send: (options) async => options.path == ApiEndpoints.login
            ? loginResponse()
            : response('', 204));
    await h.controller.restoreSession();
    expect(h.state.status, AuthStatus.recoveryRequired);
    final outcome = await h.controller.logout();
    expect(outcome.cookiesCleared, isTrue);
    expect(outcome.serverAcknowledged, isFalse);
    expect(storage.values['unrelated.namespace'], 'preserve');
    expect(await cookies(h.client), isEmpty);
    expect(
        await h.controller
            .login(email: 'test@example.test', password: 'not-real'),
        isTrue);
  });
  test(
      'application disposal during restoration cannot publish into a new controller',
      () async {
    final entered = Completer<void>(), gate = Completer<ResponseBody>();
    final h = SessionHarness(refresh: (_) {
      entered.complete();
      return gate.future;
    });
    await seed(h.client);
    final restoring = h.controller.restoreSession();
    await entered.future;
    h.container.invalidate(authControllerProvider);
    h.client.close();
    gate.complete(loginResponse());
    await restoring;
    expect(h.container.read(authControllerProvider).status,
        AuthStatus.unauthenticated);
  });
  test('logout with no cookies still sends one idempotent request', () async {
    final h = SessionHarness();
    expect((await h.controller.logout()).serverAcknowledged, isTrue);
    expect(h.adapter.requests.single.path, ApiEndpoints.logout);
    expect(h.state.isAuthenticated, isFalse);
  });
}

class GatedReadBackend implements SecureCookieBackend {
  final backend = MemorySecureBackend();
  @override
  Future<void> write(String key, String value) => backend.write(key, value);
  final entered = Completer<void>(), gate = Completer<void>();
  @override
  Future<String?> read(String key) async {
    if (!entered.isCompleted) {
      entered.complete();
      await gate.future;
    }
    return backend.read(key);
  }
}

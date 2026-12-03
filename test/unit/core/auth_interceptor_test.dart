import 'dart:async';
import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/network/api_endpoints.dart';
import 'package:eventhub_mobile/core/network/auth_interceptor.dart';
import 'package:eventhub_mobile/core/storage/cookie_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'network_error_test.dart' show FakeAdapter, response;

final class MemorySecureBackend implements SecureCookieBackend {
  final values = <String, String>{};
  bool failRead = false;
  bool failWrite = false;
  Future<void> Function()? beforeWrite;
  int writes = 0;
  @override
  Future<String?> read(String key) async {
    if (failRead) throw StateError('storage unavailable');
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    writes++;
    await beforeWrite?.call();
    if (failWrite) throw StateError('storage unavailable');
    values[key] = value;
  }
}

const origin = 'https://api.example.test';
ResponseBody rotated([String value = 'new']) =>
    response('{"id":1}', 200, headers: {
      'set-cookie': [
        'access_token=$value; Path=/api; HttpOnly; Secure; Max-Age=900',
        'refresh_token=$value; Path=/api/auth; HttpOnly; Secure; Max-Age=604800'
      ]
    });

ApiClient makeClient(FakeAdapter adapter,
    {FakeAdapter? refresh,
    MemorySecureBackend? backend,
    void Function()? expired,
    void Function()? invalidated,
    void Function()? recovery}) {
  final client = ApiClient(
      baseUrl: origin,
      secureStorage: backend ?? MemorySecureBackend(),
      adapter: adapter,
      refreshAdapter: refresh ?? FakeAdapter((_) async => rotated()),
      onSessionExpired: expired,
      onSessionInvalidated: invalidated,
      onSessionRecovery: recovery);
  addTearDown(client.close);
  return client;
}

Future<void> seed(ApiClient client, [String value = 'old']) => client
    .session!.cookies
    .access((jar) => jar.saveFromResponse(Uri.parse('$origin/api/auth/login'), [
          Cookie.fromSetCookieValue(
              'access_token=$value; Path=/api; HttpOnly; Secure; Max-Age=900'),
          Cookie.fromSetCookieValue(
              'refresh_token=$value; Path=/api/auth; HttpOnly; Secure; Max-Age=604800')
        ]));

Future<List<Cookie>> cookies(ApiClient client,
        [String path = '/api/auth/refresh']) =>
    client.session!.cookies
        .access((jar) => jar.loadForRequest(Uri.parse('$origin$path')));

void main() {
  test('epoch is checked again before each secure write in a cookie save',
      () async {
    final backend = MemorySecureBackend();
    final client = makeClient(FakeAdapter((_) async => response('', 204)),
        backend: backend);
    final started = Completer<void>(), gate = Completer<void>();
    var first = true;
    backend.beforeWrite = () async {
      if (first) {
        first = false;
        started.complete();
        await gate.future;
      }
    };
    final options =
        RequestOptions(path: ApiEndpoints.login, baseUrl: origin, extra: {
      sessionEpochKey: client.session!.epoch,
      tokenVersionKey: client.session!.tokenVersion
    });
    final saving = expectLater(
        EpochCookieManager(client.session!).saveCookies(Response(
            requestOptions: options,
            statusCode: 200,
            headers: Headers.fromMap({
              'set-cookie': ['access_token=late; Path=/api']
            }))),
        throwsA(isA<SessionChangedException>()));
    await started.future;
    final logout = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    gate.complete();
    await saving;
    await logout;
    // First in-flight index write + logout generation clear. No stale host write.
    expect(backend.writes, 2);
    expect(await cookies(client), isEmpty);
  });
  test(
      'storage recovery reloads persisted cookies without deleting credentials',
      () async {
    final backend = MemorySecureBackend();
    final writer = makeClient(FakeAdapter((_) async => response('{}', 200)),
        backend: backend);
    await seed(writer);
    backend.failRead = true;
    final adapter = FakeAdapter((_) async => response('{}', 200));
    final client = makeClient(adapter, backend: backend);
    await expectLater(client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<SessionStorageException>()));
    backend.failRead = false;
    await client.recoverSessionStorage();
    await client.request<Object?>(ApiEndpoints.bookings);
    expect(adapter.requests.single.headers['cookie'], 'access_token=old');
  });

  test(
      'login during refresh cancels old flight and retains only new account cookies',
      () async {
    final started = Completer<void>(), gate = Completer<void>();
    final refresh = FakeAdapter((_) async {
      started.complete();
      await gate.future;
      return rotated('oldRotation');
    });
    final client = makeClient(
        FakeAdapter((r) async =>
            r.path == ApiEndpoints.login ? rotated('B') : response('{}', 401)),
        refresh: refresh);
    final pending = expectLater(client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<AppException>()));
    await started.future;
    await client.request<Object?>(ApiEndpoints.login, method: 'POST');
    gate.complete();
    await pending;
    expect((await cookies(client)).map((c) => c.value), everyElement('B'));
  });

  test('old token version cannot overwrite cookies within the same epoch',
      () async {
    final client = makeClient(FakeAdapter((_) async => response('{}', 200)));
    await seed(client);
    final old =
        RequestOptions(path: ApiEndpoints.bookings, baseUrl: origin, extra: {
      sessionEpochKey: client.session!.epoch,
      tokenVersionKey: client.session!.tokenVersion
    });
    await client.request<Object?>(ApiEndpoints.refresh, method: 'POST');
    await EpochCookieManager(client.session!).saveCookies(Response(
        requestOptions: old,
        statusCode: 200,
        headers: Headers.fromMap({
          'set-cookie': ['access_token=stale; Path=/api']
        })));
    expect((await cookies(client)).map((c) => c.value), everyElement('new'));
  });

  test('session-enabled client sets CSRF for every mutation method', () async {
    final adapter = FakeAdapter((_) async => response('{}', 200));
    final client = makeClient(adapter);
    for (final method in ['POST', 'PUT', 'PATCH', 'DELETE']) {
      await client.request<Object?>(ApiEndpoints.bookings, method: method);
      expect(adapter.requests.last.headers['X-CSRF-Protection'], '1');
    }
  });

  test('expired Secure max-age is rejected on HTTPS after restart', () async {
    final backend = MemorySecureBackend();
    final client = makeClient(FakeAdapter((_) async => response('{}', 200)),
        backend: backend);
    await seed(client);
    // Source-shaped persisted cookie, clock aged without a wall-clock sleep.
    final key = backend.values.keys.single;
    backend.values[key] =
        backend.values[key]!.replaceAll(RegExp(r';_crt=\d+'), ';_crt=1');
    final restarted = makeClient(FakeAdapter((_) async => response('{}', 200)),
        backend: backend);
    expect(await cookies(restarted), isEmpty);
  });

  test(
      'external auth-looking URL cannot trigger a session transition or refresh',
      () async {
    final refresh = FakeAdapter((_) async => rotated());
    final client = makeClient(FakeAdapter((_) async => response('{}', 200)),
        refresh: refresh);
    await seed(client);
    for (final path in [
      'https://other.test/api/auth/login',
      'https://other.test/api/auth/refresh'
    ]) {
      await expectLater(client.request<Object?>(path, method: 'POST'),
          throwsA(isA<NetworkException>()));
    }
    expect(client.session!.epoch, 0);
    expect(refresh.requests, isEmpty);
    expect((await cookies(client)).map((c) => c.value), everyElement('old'));
  });

  test(
      '20 simultaneous401 share one refresh, persist first, retry fresh cookies once',
      () async {
    final allStarted = Completer<void>();
    final release = Completer<void>();
    var initial = 0;
    final adapter = FakeAdapter((request) async {
      if (request.extra[retriedKey] != true) {
        if (++initial == 20) allStarted.complete();
        await release.future;
        return response('{}', 401);
      }
      expect(request.headers['cookie'], 'access_token=new');
      return response('{"ok":true}', 200);
    });
    final refreshGate = Completer<void>();
    final refreshStarted = Completer<void>();
    final refresh = FakeAdapter((request) async {
      expect(request.headers['X-CSRF-Protection'], '1');
      expect(request.headers['cookie'], contains('refresh_token=old'));
      refreshStarted.complete();
      await refreshGate.future;
      return rotated();
    });
    final client = makeClient(adapter, refresh: refresh);
    await seed(client);
    final pending = Future.wait(List.generate(
        20, (_) => client.request<Object?>(ApiEndpoints.bookings)));
    await allStarted.future;
    release.complete();
    await refreshStarted.future;
    refreshGate.complete();
    expect(await pending.timeout(const Duration(seconds: 5)), hasLength(20));
    expect(refresh.requests, hasLength(1));
    expect(adapter.requests, hasLength(40));
    expect(client.session!.tokenVersion, 1);
  });

  test('late401 after version advance retries without another refresh',
      () async {
    final lateStarted = Completer<void>();
    final lateRelease = Completer<void>();
    final adapter = FakeAdapter((request) async {
      if (request.extra[retriedKey] == true) return response('{}', 200);
      if (request.queryParameters['late'] == true) {
        lateStarted.complete();
        await lateRelease.future;
      }
      return response('{}', 401);
    });
    final refresh = FakeAdapter((_) async => rotated());
    final client = makeClient(adapter, refresh: refresh);
    final late = client.request<Object?>(ApiEndpoints.bookings,
        queryParameters: {'late': true});
    await lateStarted.future;
    await client.request<Object?>(ApiEndpoints.bookings);
    lateRelease.complete();
    await late;
    expect(refresh.requests, hasLength(1));
    expect(adapter.requests, hasLength(4));
  });

  test('repeated401 stops at one replay, clears cookies and emits expiry once',
      () async {
    var expired = 0;
    final adapter = FakeAdapter((_) async => response('{}', 401));
    final refresh = FakeAdapter((_) async => rotated());
    final client =
        makeClient(adapter, refresh: refresh, expired: () => expired++);
    await seed(client);
    await expectLater(client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<ServerException>()));
    expect(adapter.requests, hasLength(2));
    expect(refresh.requests, hasLength(1));
    expect(expired, 1);
    expect(await cookies(client), isEmpty);
    await expectLater(client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<SessionChangedException>()));
    expect(expired, 1);
  });

  for (final path in [
    ApiEndpoints.login,
    '${ApiEndpoints.login}/',
    ApiEndpoints.register,
    ApiEndpoints.logout
  ]) {
    test('auth401 excluded from automatic refresh: $path', () async {
      final refresh = FakeAdapter((_) async => rotated());
      final adapter = FakeAdapter((_) async => response('{}', 401));
      final client = makeClient(adapter, refresh: refresh);
      await expectLater(client.request<Object?>(path, method: 'POST'),
          throwsA(isA<ServerException>()));
      expect(refresh.requests, isEmpty);
      expect(adapter.requests.single.headers['X-CSRF-Protection'], '1');
    });
  }

  test('403 never refreshes or deletes cookies', () async {
    final refresh = FakeAdapter((_) async => rotated());
    final client = makeClient(FakeAdapter((_) async => response('{}', 403)),
        refresh: refresh);
    await seed(client);
    await expectLater(client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<ServerException>()));
    expect(refresh.requests, isEmpty);
    expect((await cookies(client)).map((cookie) => cookie.value),
        everyElement('old'));
  });

  for (final outcome in ['401', '403', '500', 'offline', 'timeout']) {
    test('refresh $outcome has correct expiry vs recovery semantics', () async {
      var expired = 0, recovery = 0;
      final refresh = FakeAdapter((request) async {
        if (outcome == 'offline' || outcome == 'timeout') {
          throw DioException(
              requestOptions: request,
              type: outcome == 'offline'
                  ? DioExceptionType.connectionError
                  : DioExceptionType.receiveTimeout);
        }
        return response('{}', int.parse(outcome), headers: {
          'set-cookie': ['refresh_token=; Path=/api/auth; Max-Age=0']
        });
      });
      final adapter = FakeAdapter((_) async => response('{}', 401));
      final client = makeClient(adapter,
          refresh: refresh,
          expired: () => expired++,
          recovery: () => recovery++);
      await seed(client);
      await expectLater(client.request<Object?>(ApiEndpoints.bookings),
          throwsA(isA<AppException>()));
      expect(refresh.requests, hasLength(1));
      expect(adapter.requests, hasLength(1));
      expect(expired, outcome == '401' ? 1 : 0);
      if (outcome == '401') {
        expect(await cookies(client), isEmpty);
      } else {
        expect(
            (await cookies(client)).map((c) => c.value), everyElement('old'));
        expect(recovery, 1);
      }
    });
  }

  test('explicit refresh calls share the same flight and never recurse',
      () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final refresh = FakeAdapter((_) async {
      started.complete();
      await gate.future;
      return response('{}', 401);
    });
    final client = makeClient(FakeAdapter((_) async => response('{}', 200)),
        refresh: refresh);
    final a = expectLater(
        client.request<Object?>(ApiEndpoints.refresh, method: 'POST'),
        throwsA(isA<ServerException>()));
    final b = expectLater(
        client.request<Object?>(ApiEndpoints.refresh, method: 'POST'),
        throwsA(isA<ServerException>()));
    await started.future;
    gate.complete();
    await Future.wait([a, b]);
    expect(refresh.requests, hasLength(1));
  });

  test('cancelling one401 waiter does not cancel refresh for other waiters',
      () async {
    final gate = Completer<void>(), started = Completer<void>();
    final refresh = FakeAdapter((_) async {
      started.complete();
      await gate.future;
      return rotated();
    });
    final adapter = FakeAdapter((request) async =>
        response('{}', request.extra[retriedKey] == true ? 200 : 401));
    final client = makeClient(adapter, refresh: refresh);
    final token = CancelToken();
    final cancelled = expectLater(
        client.request<Object?>(ApiEndpoints.bookings, cancelToken: token),
        throwsA(isA<NetworkException>()
            .having((e) => e.kind, 'cancelled', NetworkFailureKind.cancelled)));
    final other = client.request<Object?>(ApiEndpoints.bookings);
    await started.future;
    token.cancel();
    await cancelled;
    gate.complete();
    await other;
    expect(refresh.requests, hasLength(1));
    expect(adapter.requests.where((r) => r.extra[retriedKey] == true),
        hasLength(1));
  });

  test('consumed FormData fails with user-action error and is not replayed',
      () async {
    final refresh = FakeAdapter((_) async => rotated());
    final adapter = FakeAdapter((_) async => response('{}', 401));
    final client = makeClient(adapter, refresh: refresh);
    await expectLater(
        client.request<Object?>(ApiEndpoints.bookings,
            method: 'POST', data: FormData.fromMap({'x': 'y'})),
        throwsA(isA<RequestReplayException>()));
    expect(adapter.requests, hasLength(1));
    expect(refresh.requests, isEmpty);
  });

  test(
      'logout during refresh blocks private requests, clears locally even offline',
      () async {
    final started = Completer<void>(), gate = Completer<void>();
    final refresh = FakeAdapter((_) async {
      started.complete();
      await gate.future;
      return rotated('stale');
    });
    final adapter = FakeAdapter((request) async {
      if (request.path == ApiEndpoints.logout) {
        throw DioException(
            requestOptions: request, type: DioExceptionType.connectionError);
      }
      return response('{}', 401);
    });
    var invalidations = 0;
    final client = makeClient(adapter,
        refresh: refresh, invalidated: () => invalidations++);
    await seed(client);
    final pending = expectLater(client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<AppException>()));
    await started.future;
    final logout = expectLater(
        client.request<Object?>(ApiEndpoints.logout, method: 'POST'),
        throwsA(isA<NetworkException>()));
    await expectLater(client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<SessionChangedException>()));
    await logout.timeout(const Duration(seconds: 3));
    gate.complete();
    await pending;
    expect(await cookies(client), isEmpty);
    expect(invalidations, 1);
  });

  test('login queued behind logout cannot be overwritten by stale response',
      () async {
    final started = Completer<void>(), gate = Completer<void>();
    final adapter = FakeAdapter((request) async {
      if (request.path == ApiEndpoints.logout) {
        started.complete();
        await gate.future;
        return response('', 204);
      }
      if (request.path == ApiEndpoints.login) return rotated('accountB');
      return response('{}', 200);
    });
    final client = makeClient(adapter);
    await seed(client);
    final old =
        RequestOptions(path: ApiEndpoints.bookings, baseUrl: origin, extra: {
      sessionEpochKey: client.session!.epoch,
      tokenVersionKey: client.session!.tokenVersion
    });
    final logout = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    await started.future;
    final login = client.request<Object?>(ApiEndpoints.login,
        method: 'POST', data: {'email': 'fixture'});
    expect(
        adapter.requests.where((r) => r.path == ApiEndpoints.login), isEmpty);
    gate.complete();
    await logout;
    await login;
    final stale = Response(
        requestOptions: old,
        statusCode: 200,
        headers: Headers.fromMap({
          'set-cookie': ['access_token=stale; Path=/api']
        }));
    await EpochCookieManager(client.session!).saveCookies(stale);
    expect(
        (await cookies(client)).map((c) => c.value), everyElement('accountB'));
    expect(client.session!.blocked, false);
  });

  test('logout invalidates an in-flight login before any stale cookie write',
      () async {
    final started = Completer<void>(), gate = Completer<void>();
    final adapter = FakeAdapter((request) async {
      if (request.path == ApiEndpoints.login) {
        started.complete();
        await gate.future;
        return rotated('staleLogin');
      }
      return response('', 204);
    });
    final client = makeClient(adapter);
    final login = expectLater(
        client.request<Object?>(ApiEndpoints.login, method: 'POST'),
        throwsA(isA<SessionChangedException>()));
    await started.future;
    final logout = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    gate.complete();
    await login;
    await logout;
    expect(await cookies(client), isEmpty);
  });

  test('late success from previous account cannot update private feature state',
      () async {
    final started = Completer<void>(), gate = Completer<void>();
    final adapter = FakeAdapter((request) async {
      if (request.path == ApiEndpoints.bookings) {
        started.complete();
        await gate.future;
        return response('{"private":"old"}', 200);
      }
      return rotated('B');
    });
    final client = makeClient(adapter);
    final stale = expectLater(client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<SessionChangedException>()));
    await started.future;
    await client.request<Object?>(ApiEndpoints.login, method: 'POST');
    gate.complete();
    await stale;
  });

  test('in-flight secure write is serialized before logout clear', () async {
    final backend = MemorySecureBackend();
    final client = makeClient(FakeAdapter((_) async => response('', 204)),
        backend: backend);
    await seed(client);
    final started = Completer<void>(), gate = Completer<void>();
    var blockedOnce = false;
    backend.beforeWrite = () async {
      if (!blockedOnce) {
        blockedOnce = true;
        started.complete();
        await gate.future;
      }
    };
    final options =
        RequestOptions(path: ApiEndpoints.login, baseUrl: origin, extra: {
      sessionEpochKey: client.session!.epoch,
      tokenVersionKey: client.session!.tokenVersion
    });
    final write = EpochCookieManager(client.session!).saveCookies(Response(
        requestOptions: options,
        statusCode: 200,
        headers: Headers.fromMap({
          'set-cookie': ['access_token=late; Path=/api']
        })));
    await started.future;
    final logout = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    gate.complete();
    await write;
    await logout;
    expect(await cookies(client), isEmpty);
    final restarted = makeClient(FakeAdapter((_) async => response('{}', 200)),
        backend: backend);
    expect(await cookies(restarted), isEmpty);
  });

  test(
      'secure persistence survives new client with path/domain/expiry/Secure intact',
      () async {
    final backend = MemorySecureBackend();
    final client = makeClient(FakeAdapter((_) async => response('{}', 200)),
        backend: backend);
    await seed(client);
    await client.session!.cookies.access((jar) =>
        jar.saveFromResponse(Uri.parse('$origin/api/auth/login'), [
          Cookie.fromSetCookieValue('expired=x; Path=/api; Secure; Max-Age=0'),
          Cookie.fromSetCookieValue(
              'domain=ok; Domain=example.test; Path=/api; Max-Age=900')
        ]));
    final restarted = makeClient(FakeAdapter((_) async => response('{}', 200)),
        backend: backend);
    final authCookies = await cookies(restarted);
    expect(authCookies.map((c) => c.name),
        containsAll(['access_token', 'refresh_token', 'domain']));
    expect(authCookies.where((c) => c.name == 'access_token').single.httpOnly,
        true);
    expect((await cookies(restarted, '/api/bookings')).map((c) => c.name),
        isNot(contains('refresh_token')));
    expect((await cookies(restarted, '/apix')).map((c) => c.name), isEmpty);
    final http = await restarted.session!.cookies.access((jar) =>
        jar.loadForRequest(Uri.parse('http://api.example.test/api/auth')));
    expect(http.where((c) => c.secure), isEmpty);
    final other = await restarted.session!.cookies.access((jar) =>
        jar.loadForRequest(Uri.parse('https://unrelated.test/api/auth')));
    expect(other, isEmpty);
    final expired = await cookies(restarted);
    expect(expired.map((c) => c.name), isNot(contains('expired')));
  });

  test(
      'origin/environment namespaces and clearing never touch unrelated secure data',
      () async {
    final backend = MemorySecureBackend()..values['unrelated'] = 'keep';
    final a = SecureCookieStorage(
        origin: origin, environment: 'dev', backend: backend);
    final b = SecureCookieStorage(
        origin: origin, environment: 'prod', backend: backend);
    final c = SecureCookieStorage(
        origin: 'https://other.test', environment: 'dev', backend: backend);
    await a.write('.index', '[]');
    await b.write('.index', '[]');
    await c.write('.index', '[]');
    final before = jsonDecode(backend.values[a.key]!)['generation'];
    await a.deleteAll([]);
    expect(jsonDecode(backend.values[a.key]!)['generation'], isNot(before));
    expect(await a.read('.index'), isNull);
    expect(await b.read('.index'), '[]');
    expect(await c.read('.index'), '[]');
    expect(backend.values['unrelated'], 'keep');
  });

  test(
      'secure storage read/write failure is recovery, never plaintext fallback',
      () async {
    var recovery = 0;
    final backend = MemorySecureBackend()..failRead = true;
    final adapter = FakeAdapter((_) async => rotated());
    final client =
        makeClient(adapter, backend: backend, recovery: () => recovery++);
    await expectLater(client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<SessionStorageException>()));
    expect(adapter.requests, isEmpty);
    expect(recovery, greaterThan(0));
    final writeBackend = MemorySecureBackend();
    final writeClient =
        makeClient(FakeAdapter((_) async => rotated()), backend: writeBackend);
    await seed(writeClient);
    writeBackend.failWrite = true;
    await expectLater(writeClient.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<SessionStorageException>()));
    await expectLater(writeClient.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<SessionStorageException>()));
  });

  test('corrupt secure contents surface recovery without silent deletion',
      () async {
    final backend = MemorySecureBackend();
    final storage = SecureCookieStorage(
        origin: origin, environment: 'development', backend: backend);
    backend.values[storage.key] = 'corrupt';
    final client = makeClient(FakeAdapter((_) async => response('{}', 200)),
        backend: backend);
    await expectLater(client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<SessionStorageException>()));
    expect(backend.values[storage.key], 'corrupt');
  });
}

import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_endpoints.dart';
import 'package:eventhub_mobile/core/network/auth_interceptor.dart';

import 'auth_interceptor_test.dart'
    show makeClient, rotated, seed, cookies, MemorySecureBackend, origin;
import 'network_error_test.dart' show FakeAdapter, response;

void main() {
  // Timeouts are watchdogs only; Completers control each ordering.
  const watchdog = Timeout(Duration(seconds: 10));

  test('queued old login is rejected before HTTP; logout persists empty jar',
      () async {
    final backend = MemorySecureBackend();
    final adapter = FakeAdapter((r) async => r.path == ApiEndpoints.login
        ? rotated('old-login')
        : response('', 204));
    final client = makeClient(adapter, backend: backend);
    await seed(client);
    final oldLogin = expectLater(
        client.request<Object?>(ApiEndpoints.login, method: 'POST'),
        throwsA(isA<SessionChangedException>()));
    final logout = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    expect(client.session!.blocked, isTrue);
    await Future.wait([oldLogin, logout]);
    expect(
        adapter.requests.where((r) => r.path == ApiEndpoints.login), isEmpty);
    expect(await cookies(client), isEmpty);
    final restarted = makeClient(FakeAdapter((_) async => response('', 204)),
        backend: backend);
    expect(await cookies(restarted), isEmpty);
    await expectLater(
        client.session!.refresh(), throwsA(isA<SessionChangedException>()));
    await expectLater(client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<SessionChangedException>()));
  }, timeout: watchdog);

  test(
      'completed login then logout invalidates immediately and clears both cookies',
      () async {
    final client = makeClient(FakeAdapter((r) async =>
        r.path == ApiEndpoints.login ? rotated('A') : response('', 204)));
    await client.request<Object?>(ApiEndpoints.login, method: 'POST');
    expect(await cookies(client), hasLength(2));
    final epoch = client.session!.epoch;
    final logout = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    expect(client.session!.epoch, greaterThan(epoch));
    expect(client.session!.blocked, isTrue);
    await logout;
    expect(await cookies(client), isEmpty);
    expect(client.session!.blocked, isTrue);
  }, timeout: watchdog);

  test('same-turn login A logout login B admits only B after cleanup',
      () async {
    final calls = <String>[];
    final client = makeClient(FakeAdapter((r) async {
      calls.add(r.path);
      return r.path == ApiEndpoints.login ? rotated('B') : response('', 204);
    }));
    final a = expectLater(
        client.request<Object?>(ApiEndpoints.login, method: 'POST'),
        throwsA(isA<SessionChangedException>()));
    final logout = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    final b = client.request<Object?>(ApiEndpoints.login, method: 'POST');
    await Future.wait([a, logout, b]);
    expect(calls, [ApiEndpoints.logout, ApiEndpoints.login]);
    expect(client.session!.blocked, isFalse);
    expect((await cookies(client)).map((c) => c.value), everyElement('B'));
  }, timeout: watchdog);

  test('second logout supersedes both queued logins without reopening session',
      () async {
    final adapter = FakeAdapter((_) async => response('', 204));
    final client = makeClient(adapter);
    final a = expectLater(
        client.request<Object?>(ApiEndpoints.login, method: 'POST'),
        throwsA(isA<SessionChangedException>()));
    final first = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    final b = expectLater(
        client.request<Object?>(ApiEndpoints.login, method: 'POST'),
        throwsA(isA<SessionChangedException>()));
    final last = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    await Future.wait([a, first, b, last]);
    expect(
        adapter.requests.where((r) => r.path == ApiEndpoints.login), isEmpty);
    expect(client.session!.blocked, isTrue);
    expect(await cookies(client), isEmpty);
  }, timeout: watchdog);

  test('late login response cannot persist cookies after logout intent',
      () async {
    final started = Completer<void>(), release = Completer<void>();
    final backend = MemorySecureBackend();
    final client = makeClient(FakeAdapter((r) async {
      if (r.path == ApiEndpoints.login) {
        started.complete();
        await release.future;
        return rotated('stale');
      }
      return response('', 204);
    }), backend: backend);
    final login = expectLater(
        client.request<Object?>(ApiEndpoints.login, method: 'POST'),
        throwsA(isA<SessionChangedException>()));
    await started.future;
    final logout = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    expect(client.session!.blocked, isTrue);
    release.complete();
    await Future.wait([login, logout]);
    expect(await cookies(client), isEmpty);
    final restarted = makeClient(FakeAdapter((_) async => response('', 204)),
        backend: backend);
    expect(await cookies(restarted), isEmpty);
  }, timeout: watchdog);

  test('late refresh transport and Set-Cookie cannot overwrite new login',
      () async {
    final started = Completer<void>(),
        release = Completer<void>(),
        returned = Completer<void>();
    late RequestOptions stale;
    final backend = MemorySecureBackend();
    var recovery = 0;
    final client = makeClient(
        FakeAdapter((r) async =>
            r.path == ApiEndpoints.login ? rotated('B') : response('', 204)),
        backend: backend,
        recovery: () => recovery++,
        refresh: FakeAdapter((r) async {
          stale = r;
          started.complete();
          await release.future;
          returned.complete();
          return rotated('stale-refresh');
        }));
    await seed(client);
    final refresh = expectLater(
        client.request<Object?>(ApiEndpoints.refresh, method: 'POST'),
        throwsA(isA<AppException>()));
    await started.future;
    await client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    await refresh;
    expect(await cookies(client), isEmpty);
    await client.request<Object?>(ApiEndpoints.login, method: 'POST');
    release.complete();
    await returned.future;
    // Also exercise the persistence boundary directly even when Dio discarded
    // the canceled transport response before CookieManager could see it.
    await EpochCookieManager(client.session!).saveCookies(Response(
        requestOptions: stale,
        statusCode: 200,
        headers: Headers.fromMap({
          'set-cookie': [
            'access_token=stale; Path=/api',
            'refresh_token=stale; Path=/api/auth'
          ]
        })));
    expect(recovery, 0);
    expect((await cookies(client)).map((c) => c.value), everyElement('B'));
    final restarted = makeClient(FakeAdapter((_) async => response('', 204)),
        backend: backend);
    expect((await cookies(restarted)).map((c) => c.value), everyElement('B'));
  }, timeout: watchdog);

  test('expiry cleanup callback does not expire a newer login', () async {
    final backend = MemorySecureBackend();
    final clearStarted = Completer<void>(),
        releaseClear = Completer<void>(),
        loginStarted = Completer<void>();
    var invalidations = 0, expirations = 0;
    final client = makeClient(FakeAdapter((_) async => rotated('B')),
        backend: backend,
        expired: () => expirations++,
        invalidated: () {
          invalidations++;
          if (invalidations == 2) loginStarted.complete();
        });
    await seed(client);
    var held = false;
    backend.beforeWrite = () async {
      if (!held) {
        held = true;
        clearStarted.complete();
        await releaseClear.future;
      }
    };
    final expiry = client.session!.expire(client.session!.epoch);
    await clearStarted.future;
    final login = client.request<Object?>(ApiEndpoints.login, method: 'POST');
    await loginStarted.future;
    releaseClear.complete();
    await Future.wait([expiry, login]);
    expect(expirations, 0);
    expect(invalidations, 2);
    expect(client.session!.blocked, isFalse);
    expect((await cookies(client)).map((c) => c.value), everyElement('B'));
  }, timeout: watchdog);

  test('stale secure-write error does not emit recovery for newer epoch',
      () async {
    final backend = MemorySecureBackend();
    final started = Completer<void>(), release = Completer<void>();
    var recovery = 0;
    final client = makeClient(FakeAdapter((_) async => response('', 204)),
        backend: backend, recovery: () => recovery++);
    await seed(client);
    var held = false;
    backend.beforeWrite = () async {
      if (!held) {
        held = true;
        started.complete();
        await release.future;
        throw StateError('fixture write failure');
      }
    };
    final old =
        RequestOptions(path: ApiEndpoints.login, baseUrl: origin, extra: {
      sessionEpochKey: client.session!.epoch,
      tokenVersionKey: client.session!.tokenVersion
    });
    final save = expectLater(
        EpochCookieManager(client.session!).saveCookies(Response(
            requestOptions: old,
            statusCode: 200,
            headers: Headers.fromMap({
              'set-cookie': ['access_token=stale; Path=/api']
            }))),
        throwsA(isA<SessionStorageException>()));
    await started.future;
    // Isolate the stale save callback from a legitimate recovery emitted by
    // logout's own CookieManager read of a failed store. The coordinator still
    // performs its real serialized clear.
    final logout = client.session!.logout((_) async => Response(
        requestOptions: RequestOptions(path: ApiEndpoints.logout),
        statusCode: 204));
    release.complete();
    await Future.wait([save, logout]);
    expect(client.session!.blocked, isTrue);
    expect(await cookies(client), isEmpty);
    expect(recovery, 0);
    client.session!.reportRecovery(old.extra[sessionEpochKey] as int);
    expect(recovery, 0);
  }, timeout: watchdog);

  test('disposed queued login never sends or emits another invalidation',
      () async {
    var invalidations = 0;
    final adapter = FakeAdapter((_) async => rotated());
    final client = makeClient(adapter, invalidated: () => invalidations++);
    final login = expectLater(
        client.request<Object?>(ApiEndpoints.login, method: 'POST'),
        throwsA(isA<SessionChangedException>()));
    client.session!.dispose();
    await login;
    expect(adapter.requests, isEmpty);
    expect(invalidations, 0);
  }, timeout: watchdog);
}

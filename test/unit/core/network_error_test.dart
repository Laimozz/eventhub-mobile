import 'package:cookie_jar/cookie_jar.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/errors/failures.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/network/api_endpoints.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/utils/money.dart';
import 'package:flutter_test/flutter_test.dart';

final class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.respond);
  final Future<ResponseBody> Function(RequestOptions) respond;
  final requests = <RequestOptions>[];
  final bodies = <String>[];
  bool closed = false;
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    if (requestStream != null) {
      bodies.add(
          utf8.decode(await requestStream.expand((bytes) => bytes).toList()));
    }
    return respond(options);
  }

  @override
  void close({bool force = false}) {
    closed = true;
  }
}

ResponseBody response(String body, int status,
        {String contentType = 'application/json',
        Map<String, List<String>> headers = const {}}) =>
    ResponseBody.fromString(body, status, headers: {
      Headers.contentTypeHeader: [contentType],
      ...headers
    });

void main() {
  // Source-derived fixtures: GlobalExceptionHandler.ApiError, not live responses.
  for (final fixture in [
    (400, 'REQUEST_ERROR'),
    (400, 'VALIDATION_ERROR'),
    (401, 'UNAUTHORIZED'),
    (403, 'FORBIDDEN'),
    (404, 'REQUEST_ERROR'),
    (409, 'DATA_CONFLICT'),
    (409, 'EMAIL_ALREADY_EXISTS'),
    (500, 'REQUEST_ERROR')
  ]) {
    test('preserves backend envelope ${fixture.$1}/${fixture.$2}', () async {
      final adapter = FakeAdapter((_) async => response(
          jsonEncode({
            'timestamp': '2026-11-23T00:00:00Z',
            'status': fixture.$1,
            'code': fixture.$2,
            'message': 'Source fixture message',
            'path': '/api/bookings',
            'errors': {'items[0].quantity': 'must be positive'},
          }),
          fixture.$1));
      final client = ApiClient(
          enableSession: false,
          cookieJar: CookieJar(),
          baseUrl: 'https://example.test',
          adapter: adapter);
      addTearDown(client.close);
      try {
        await client.request<Object?>(ApiEndpoints.bookings, method: 'POST');
        fail('Expected ServerException');
      } on ServerException catch (error) {
        expect(error.status, fixture.$1);
        expect(error.envelopeStatus, fixture.$1);
        expect(error.code, fixture.$2);
        expect(error.message, 'Source fixture message');
        expect(error.path, '/api/bookings');
        expect(error.timestamp, '2026-11-23T00:00:00Z');
        expect(Failure(error).fieldErrors,
            {'items[0].quantity': 'must be positive'});
        expect(error.toString(), isNot(contains('Source fixture')));
      }
      expect(adapter.requests,
          hasLength(1)); // Includes 401/403/500: no refresh/retry.
    });
  }
  for (final body in [
    '',
    'Bad gateway',
    '<html>proxy error</html>',
    '{broken',
    '[]',
    'null'
  ]) {
    test('tolerates non-envelope 500: $body', () async {
      final client = ApiClient(
          enableSession: false,
          cookieJar: CookieJar(),
          baseUrl: 'https://example.test',
          adapter: FakeAdapter((_) async => response(body, 500)));
      addTearDown(client.close);
      await expectLater(
          client.request<Object?>(ApiEndpoints.bookings),
          throwsA(isA<ServerException>()
              .having((e) => e.status, 'HTTP status', 500)
              .having((e) => e.message, 'safe fallback', 'Máy chủ gặp sự cố')));
    });
  }
  test('actual HTTP status wins over malformed envelope status', () async {
    final client = ApiClient(
        enableSession: false,
        cookieJar: CookieJar(),
        baseUrl: 'https://example.test',
        adapter: FakeAdapter((_) async => response(
            '{"status":401,"errors":{"field":[],"other":"error"}}', 403)));
    addTearDown(client.close);
    await expectLater(
        client.request<Object?>(ApiEndpoints.bookings),
        throwsA(isA<ServerException>()
            .having((e) => e.status, 'status', 403)
            .having((e) => e.envelopeStatus, 'envelope', 401)
            .having(
                (e) => e.errors, 'valid field errors', {'other': 'error'})));
  });
  test('origin/path composition, CSRF on all mutating methods, safe logs',
      () async {
    final adapter = FakeAdapter((_) async => response('{}', 200));
    final logs = <String>[];
    final client = ApiClient(
        enableSession: false,
        cookieJar: CookieJar(),
        baseUrl: 'https://example.test/',
        adapter: adapter,
        log: logs.add);
    addTearDown(client.close);
    for (final method in ['GET', 'POST', 'PUT', 'PATCH', 'DELETE']) {
      await client.request<Object?>(ApiEndpoints.login,
          method: method,
          queryParameters: {'token': 'secret'},
          data: method == 'GET' ? null : {'password': 'secret'});
      final request = adapter.requests.last;
      expect(request.uri.toString(),
          'https://example.test/api/auth/login?token=secret');
      expect(
          request.headers['X-CSRF-Protection'], method == 'GET' ? isNull : '1');
      expect(request.connectTimeout, const Duration(seconds: 15));
      expect(request.followRedirects, false);
    }
    expect(logs, everyElement('HTTP response 200'));
  });
  test('rejects bases containing API suffix, credentials, query or fragment',
      () {
    for (final base in [
      'https://example.test/api',
      'https://u:p@example.test',
      'https://example.test?q=x',
      'https://example.test/#x',
      'file:///tmp'
    ]) {
      expect(
          () => ApiClient(
              enableSession: false, cookieJar: CookieJar(), baseUrl: base),
          throwsArgumentError);
    }
  });
  test('rejects external or non-API paths before adapter', () async {
    final adapter = FakeAdapter((_) async => response('{}', 200));
    final client = ApiClient(
        enableSession: false,
        cookieJar: CookieJar(),
        baseUrl: 'https://example.test',
        adapter: adapter);
    addTearDown(client.close);
    for (final path in [
      'https://other.test/api/auth/login',
      '//other.test/api/auth/login',
      '/auth/login',
      '/api/../private',
      '/api/%2e%2e/private'
    ]) {
      await expectLater(
          client.request<Object?>(path), throwsA(isA<AppException>()));
    }
    expect(adapter.requests, isEmpty);
  });
  test('CookieManager retains HttpOnly cookie, including on HTTP errors',
      () async {
    var call = 0;
    final adapter = FakeAdapter((_) async => ++call == 1
        ? response('{}', 401, headers: {
            'set-cookie': ['access_token=fixture; Path=/; HttpOnly; Secure']
          })
        : response('{}', 200));
    final client = ApiClient(
        enableSession: false,
        cookieJar: CookieJar(),
        baseUrl: 'https://example.test',
        adapter: adapter);
    addTearDown(client.close);
    await expectLater(
        client.request<Object?>(ApiEndpoints.login, method: 'POST'),
        throwsA(isA<ServerException>()));
    await client.request<Object?>(ApiEndpoints.bookings);
    expect(adapter.requests.last.headers['cookie'],
        contains('access_token=fixture'));
  });
  for (final type in [
    DioExceptionType.connectionTimeout,
    DioExceptionType.sendTimeout,
    DioExceptionType.receiveTimeout,
    DioExceptionType.connectionError,
    DioExceptionType.badCertificate,
    DioExceptionType.cancel,
    DioExceptionType.unknown
  ]) {
    test('transport $type remains distinct and never retries POST', () async {
      final adapter = FakeAdapter((options) async => throw DioException(
          requestOptions: options,
          type: type,
          error: type == DioExceptionType.unknown
              ? const SocketException('offline')
              : null));
      final client = ApiClient(
          enableSession: false,
          cookieJar: CookieJar(),
          baseUrl: 'https://example.test',
          adapter: adapter);
      addTearDown(client.close);
      final expected = switch (type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          NetworkFailureKind.timeout,
        DioExceptionType.badCertificate => NetworkFailureKind.certificate,
        DioExceptionType.cancel => NetworkFailureKind.cancelled,
        _ => NetworkFailureKind.offline,
      };
      await expectLater(
          client.request<Object?>(ApiEndpoints.bookings, method: 'POST'),
          throwsA(
              isA<NetworkException>().having((e) => e.kind, 'kind', expected)));
      expect(adapter.requests, hasLength(1));
    });
  }
  test('pre-cancelled request never reaches network; close disposes adapter',
      () async {
    final adapter = FakeAdapter((_) async => response('{}', 200));
    final client = ApiClient(
        enableSession: false,
        cookieJar: CookieJar(),
        baseUrl: 'https://example.test',
        adapter: adapter);
    final token = CancelToken()..cancel();
    await expectLater(
        client.request<Object?>(ApiEndpoints.bookings, cancelToken: token),
        throwsA(isA<NetworkException>()
            .having((e) => e.kind, 'kind', NetworkFailureKind.cancelled)));
    expect(adapter.requests, isEmpty);
    client.close();
    expect(adapter.closed, true);
  });
  test(
      'real Dio transformation preserves large monetary lexemes in both directions',
      () async {
    final adapter = FakeAdapter((_) async =>
        response('{"id":42,"totalAmount":99999999999999999.99}', 200));
    final client = ApiClient(
        enableSession: false,
        cookieJar: CookieJar(),
        baseUrl: 'https://example.test',
        adapter: adapter);
    addTearDown(client.close);
    final result = await client.request<Map<String, dynamic>>(
        ApiEndpoints.bookings,
        method: 'POST',
        data: {'amount': Money.parse('99999999999999999.99')});
    expect(result.data!['id'], 42);
    expect(moneyFromJson(result.data!['totalAmount']).minorUnits.toString(),
        '9999999999999999999');
    expect(adapter.bodies.single, '{"amount":99999999999999999.99}');
  });
  test('malformed successful JSON becomes invalid response, not HTTP failure',
      () async {
    final client = ApiClient(
        enableSession: false,
        cookieJar: CookieJar(),
        baseUrl: 'https://example.test',
        adapter: FakeAdapter((_) async => response('{bad', 200)));
    addTearDown(client.close);
    await expectLater(
        client.request<Object?>(ApiEndpoints.publicEvents),
        throwsA(isA<NetworkException>().having(
            (e) => e.kind, 'kind', NetworkFailureKind.invalidResponse)));
  });
  test('plain registration response and empty 204 remain usable', () async {
    var count = 0;
    final client = ApiClient(
        enableSession: false,
        cookieJar: CookieJar(),
        baseUrl: 'https://example.test',
        adapter: FakeAdapter((_) async => ++count == 1
            ? response('Registration successful', 201,
                contentType: 'text/plain')
            : response('', 204)));
    addTearDown(client.close);
    expect(
        (await client.request<String>(ApiEndpoints.register, method: 'POST'))
            .data,
        'Registration successful');
    expect(
        (await client.request<Object?>(ApiEndpoints.logout, method: 'POST'))
            .statusCode,
        204);
  });
}

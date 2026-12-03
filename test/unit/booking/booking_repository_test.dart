import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/features/booking/data/booking_api_service.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import '../../support/booking_fixtures.dart';
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  BookingRepositoryImpl repository(FakeAdapter adapter) {
    final client = ApiClient(
        baseUrl: 'https://api.example.test',
        cookieJar: CookieJar(),
        adapter: adapter,
        enableSession: false);
    addTearDown(client.close);
    return BookingRepositoryImpl(BookingApiService(client));
  }

  test(
      'real Dio decoding uses booking GET, exact money, and accepts mixed zero window',
      () async {
    final map = bookingTicketMap()..['price'] = JsonNumber('90071992547409.25');
    final adapter = FakeAdapter((_) async => response(
        encodeLosslessJson([
          map,
          bookingTicketMap(id: 8)..['saleEndTime'] = '2026-11-01T00:00:00'
        ]),
        200));
    final items = await repository(adapter).getTicketTypes(42);
    expect(items.length, 2);
    expect(items.first.price.minorUnits, BigInt.parse('9007199254740925'));
    expect(items.first.availableAt(bookingNow), isTrue);
    expect(items.last.availableAt(bookingNow), isFalse);
    expect(adapter.requests.single.method, 'GET');
    expect(adapter.requests.single.uri.path,
        '/api/bookings/events/42/ticket-types');
  });
  for (final payload in [
    <String, dynamic>{},
    [bookingTicketMap(), bookingTicketMap()],
    [bookingTicketMap()..remove('bookable')],
    [bookingTicketMap()..['currency'] = 'UNKNOWN']
  ]) {
    test('malformed/duplicate/unknown booking payload fails closed: $payload',
        () async {
      final repo = repository(
          FakeAdapter((_) async => response(encodeLosslessJson(payload), 200)));
      await expectLater(repo.getTicketTypes(42), throwsFormatException);
    });
  }
  for (final status in [401, 403, 404, 409, 500]) {
    test('HTTP $status preserves typed failure, no booking mutation', () async {
      final adapter =
          FakeAdapter((_) async => response('{"message":"fixture"}', status));
      await expectLater(
          repository(adapter).getTicketTypes(42),
          throwsA(isA<ServerException>()
              .having((e) => e.status, 'status', status)));
      expect(adapter.requests.map((r) => r.method), ['GET']);
    });
  }
  test('timeout maps to recoverable network error', () async {
    final adapter = FakeAdapter((request) async => throw DioException(
        requestOptions: request, type: DioExceptionType.receiveTimeout));
    await expectLater(
        repository(adapter).getTicketTypes(42),
        throwsA(isA<NetworkException>()
            .having((e) => e.kind, 'kind', NetworkFailureKind.timeout)));
  });
  test('invalid ID never reaches transport', () async {
    final adapter = FakeAdapter((_) async => response('[]', 200));
    await expectLater(
        repository(adapter).getTicketTypes(0), throwsFormatException);
    expect(adapter.requests, isEmpty);
  });
}

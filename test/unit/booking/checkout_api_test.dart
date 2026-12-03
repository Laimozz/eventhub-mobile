import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/utils/money.dart';
import 'package:eventhub_mobile/features/booking/domain/models/ticket_selection_item.dart';
import 'package:eventhub_mobile/features/booking/data/booking_api_service.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import '../../support/checkout_fixtures.dart';
import '../core/auth_interceptor_test.dart' show makeClient, rotated;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  BookingDraft draft() => BookingDraft(
      ownerId: 1,
      eventId: 42,
      items: [const TicketSelectionItem(7, 1)],
      estimatedTotal: Money.parse('120000'));
  test(
      'POST sends only IDs/quantities, CSRF and no price/idempotency header; parses201',
      () async {
    final adapter = FakeAdapter((_) async => response(
        encodeLosslessJson(bookingDetailMap(total: '130000.25')), 201));
    final repo = BookingRepositoryImpl(BookingApiService(makeClient(adapter)));
    final b = await repo.createBooking(draft());
    expect(adapter.requests.single.method, 'POST');
    expect(adapter.requests.single.uri.path, '/api/bookings');
    expect(jsonDecode(adapter.bodies.single), {
      'eventId': 42,
      'items': [
        {'ticketTypeId': 7, 'quantity': 1}
      ]
    });
    expect(adapter.requests.single.headers['X-CSRF-Protection'], '1');
    expect(
        adapter.requests.single.headers.keys
            .any((k) => k.toLowerCase().contains('idempotency')),
        isFalse);
    expect(b.total.minorUnits, BigInt.from(13000025));
  });
  test('booking401 is never automatically refreshed/replayed', () async {
    final adapter = FakeAdapter((_) async => response('{}', 401));
    final refresh = FakeAdapter((_) async => rotated());
    final repo = BookingRepositoryImpl(
        BookingApiService(makeClient(adapter, refresh: refresh)));
    await expectLater(repo.createBooking(draft()),
        throwsA(isA<ServerException>().having((e) => e.status, 'status', 401)));
    expect(adapter.requests.length, 1);
    expect(refresh.requests, isEmpty);
  });
  test('booking timeout has exactly one request', () async {
    final adapter = FakeAdapter((o) async => throw DioException(
        requestOptions: o, type: DioExceptionType.receiveTimeout));
    final repo = BookingRepositoryImpl(BookingApiService(makeClient(adapter)));
    await expectLater(
        repo.createBooking(draft()), throwsA(isA<NetworkException>()));
    expect(adapter.requests.length, 1);
  });
  test('detail ID mismatch is rejected; history uses actual items envelope',
      () async {
    final adapter = FakeAdapter((o) async => response(
        encodeLosslessJson(o.uri.path.endsWith('/74')
            ? bookingDetailMap()
            : {
                'items': [bookingDetailMap()],
                'page': 0,
                'size': 20,
                'totalElements': 1,
                'totalPages': 1
              }),
        200));
    final repo = BookingRepositoryImpl(BookingApiService(makeClient(adapter)));
    await expectLater(repo.getBooking(74), throwsFormatException);
    expect((await repo.getHistory()).items.single.id, 73);
    expect(adapter.requests.last.queryParameters, {'page': 0, 'size': 20});
  });
  test('invalid selection is rejected before POST', () async {
    final adapter = FakeAdapter((_) async => response('{}', 201));
    final repo = BookingRepositoryImpl(BookingApiService(makeClient(adapter)));
    await expectLater(
        repo.createBooking(BookingDraft(
            ownerId: 1,
            eventId: 42,
            items: [],
            estimatedTotal: Money.parse('0'))),
        throwsFormatException);
    expect(adapter.requests, isEmpty);
  });
}

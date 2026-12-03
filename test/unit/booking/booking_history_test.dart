import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/booking/data/booking_api_service.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import '../../support/checkout_fixtures.dart';
import '../core/network_error_test.dart' show FakeAdapter, response;

Map<String, dynamic> historyJson(
        {int page = 0, int pages = 1, List<Map<String, dynamic>>? items}) =>
    {
      'items': items ?? [bookingDetailMap()],
      'page': page,
      'size': 20,
      'totalElements': pages,
      'totalPages': pages,
    };
void main() {
  BookingRepositoryImpl repository(FakeAdapter adapter) {
    final client = ApiClient(
        baseUrl: 'https://api.test',
        cookieJar: CookieJar(),
        adapter: adapter,
        enableSession: false);
    addTearDown(client.close);
    return BookingRepositoryImpl(BookingApiService(client));
  }

  test('GET history uses verified pagination and exact decimal amount',
      () async {
    final adapter = FakeAdapter((_) async => response(
        encodeLosslessJson(historyJson(
            page: 1,
            pages: 2,
            items: [bookingDetailMap(total: '90071992547409.25')])),
        200));
    final page = await repository(adapter).getHistory(page: 1);
    expect(
        page.items.single.total.minorUnits, BigInt.parse('9007199254740925'));
    expect(page.size, 20);
    expect(page.totalElements, 2);
    expect(page.hasNext, isFalse);
    expect(adapter.requests.single.uri.path, '/api/bookings');
    expect(adapter.requests.single.queryParameters, {'page': 1, 'size': 20});
    expect(adapter.requests.single.method, 'GET');
  });
  test('detail retains event, issued historical tickets and payment metadata',
      () {
    final json = bookingDetailMap(status: 'PAID', total: '125000.25');
    (json['items'] as List).first['tickets'] = [
      {
        'id': 1,
        'ticketCode': 'EH-fixture',
        'status': 'USED',
        'checkedInAt': '2026-11-26T00:00:00'
      }
    ];
    json['payments'] = [
      {
        'id': 2,
        'transactionId': 'tx-fixture',
        'gatewayTransactionId': null,
        'paymentMethod': 'VNPAY',
        'amount': JsonNumber('125000.25'),
        'status': 'SUCCESS',
        'responseCode': '00',
        'createdAt': '2026-11-26T00:00:00',
        'paidAt': null,
        'refund': null
      }
    ];
    final b = BookingDetail.fromJson(json);
    expect(b.event.address, 'QA');
    expect(b.event.startTime!.isUtc, isTrue);
    expect(b.items.single.tickets.single.code, 'EH-fixture');
    expect(b.payments.single.amount!.minorUnits, BigInt.from(12500025));
    expect(b.payments.single.paidAt, isNull);
    expect(b.payments.single.gatewayTransactionId, isNull);
  });
  for (final (raw, expected) in [
    ('PENDING', BookingStatus.pending),
    ('PAID', BookingStatus.paid),
    ('EXPIRED', BookingStatus.expired),
    ('PAYMENT_CONFIRMING', BookingStatus.confirming),
    ('PAYMENT_REVIEW', BookingStatus.review),
    ('CANCELLED', BookingStatus.cancelled),
    ('NEW_STATUS', BookingStatus.unknown)
  ]) {
    test(
        'authoritative $raw status preserved',
        () => expect(
            BookingDetail.fromJson(bookingDetailMap(status: raw)).status,
            expected));
  }
  for (final field in [
    'size',
    'totalElements',
    'items',
    'page',
    'totalPages'
  ]) {
    test(
        'missing $field fails rather than invents metadata',
        () => expect(
            () => BookingHistoryPage.fromJson(historyJson()..remove(field)),
            throwsFormatException));
  }
  test(
      'duplicate booking IDs rejected',
      () => expect(
          () => BookingHistoryPage.fromJson(
              historyJson(items: [bookingDetailMap(), bookingDetailMap()])),
          throwsFormatException));
  for (final status in [401, 403, 404, 500]) {
    test('HTTP $status retains typed failure and uses no POST', () async {
      final adapter = FakeAdapter((_) async => response('{}', status));
      await expectLater(
          repository(adapter).getBooking(73),
          throwsA(isA<ServerException>()
              .having((e) => e.status, 'status', status)));
      expect(adapter.requests.map((r) => r.method), ['GET']);
    });
  }
  test('invalid IDs/page never reach transport, mismatched detail rejected',
      () async {
    final adapter = FakeAdapter((_) async =>
        response(encodeLosslessJson(bookingDetailMap(id: 74)), 200));
    final repo = repository(adapter);
    await expectLater(repo.getHistory(page: -1), throwsFormatException);
    await expectLater(repo.getBooking(0), throwsFormatException);
    expect(adapter.requests, isEmpty);
    await expectLater(repo.getBooking(73), throwsFormatException);
  });
}

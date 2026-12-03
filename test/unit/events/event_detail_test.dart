import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/utils/currency_formatter.dart';
import 'package:eventhub_mobile/core/utils/date_time_formatter.dart';
import 'package:eventhub_mobile/features/events/data/event_api_service.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_detail.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/event_detail_controller.dart';
import '../../support/detail_fixtures.dart';
import '../core/auth_interceptor_test.dart' show makeClient;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  test('F-01 normal sale window parses and remains available', () {
    final ticket = PublicTicketType.fromJson(
        (detailMap()['ticketTypes'] as List).single as Map<String, dynamic>);
    expect(ticket.saleStartTime.isBefore(ticket.saleEndTime), isTrue);
    expect(ticket.availableAt(detailNow), isTrue);
  });
  test('F-01 equal sale times parse but never authorize availability', () {
    final json = (mixedWindowDetailMap()['ticketTypes'] as List).last
        as Map<String, dynamic>;
    // Even a stale ON_SALE response cannot open an empty interval.
    for (final status in ['SALES_ENDED', 'ON_SALE', 'UNKNOWN']) {
      final ticket =
          PublicTicketType.fromJson({...json, 'salesStatus': status});
      expect(ticket.saleStartTime, ticket.saleEndTime);
      for (final now in [
        detailNow.subtract(const Duration(microseconds: 1)),
        detailNow,
        detailNow.add(const Duration(microseconds: 1))
      ]) {
        expect(ticket.availableAt(now), isFalse);
      }
    }
  });
  test('F-01 reversed sale times still reject the entire detail', () {
    final data = mixedWindowDetailMap();
    ((data['ticketTypes'] as List).last
        as Map<String, dynamic>)['saleEndTime'] = '2026-11-24T23:59:59';
    expect(() => EventDetail.fromJson(data), throwsFormatException);
  });
  test('F-01 repository retains both tickets and normal selection eligibility',
      () async {
    final adapter = FakeAdapter(
        (r) async => response(encodeLosslessJson(mixedWindowDetailMap()), 200));
    final repo = EventRepositoryImpl(EventApiService(makeClient(adapter)));
    final detail = await repo.getEventDetail(42);
    expect(adapter.requests.single.path, '/api/public/events/42');
    expect(detail.summary.id, 42);
    expect(detail.ticketTypes.map((t) => t.id), [7, 8]);
    expect(detail.ticketTypes.first.availableAt(detailNow), isTrue);
    expect(detail.ticketTypes.last.availableAt(detailNow), isFalse);
    expect(detail.canSelectAt(detailNow), isTrue);
  });
  test('F-01 unknown ticket sales status stays fail-closed in an open window',
      () {
    final data = detailMap();
    ((data['ticketTypes'] as List).single
        as Map<String, dynamic>)['salesStatus'] = 'UNKNOWN';
    final detail = EventDetail.fromJson(data);
    expect(detail.ticketTypes.single.availableAt(detailNow), isFalse);
    expect(detail.canSelectAt(detailNow), isFalse);
  });
  test('detail endpoint and exact public DTO money/time parse', () async {
    final adapter = FakeAdapter(
        (r) async => response(encodeLosslessJson(detailMap()), 200));
    final repo = EventRepositoryImpl(EventApiService(makeClient(adapter)));
    final detail = await repo.getEventDetail(42);
    expect(adapter.requests.single.path, '/api/public/events/42');
    expect(adapter.requests.single.method, 'GET');
    expect(detail.canSelectAt(detailNow), isTrue);
    expect(formatVnd(detail.ticketTypes.single.price), '150.000,25 đ');
    expect(formatGmt7(detail.summary.startTime), '02/12/2026 01:30');
    expect(detail.suggestedEvents.single.id, 43);
  });
  test('nullable metadata and no tickets are explicit, never bookable', () {
    final detail = EventDetail.fromJson({
      ...detailMap(),
      'venue': null,
      'organizerName': null,
      'description': null,
      'startingPrice': null,
      'ticketTypes': [],
      'suggestedEvents': []
    });
    expect(detail.address, isNull);
    expect(detail.organizerName, isNull);
    expect(detail.summary.startingPrice, isNull);
    expect(detail.canSelectAt(detailNow), isFalse);
  });
  test('malformed and incomplete detail or ticket data fail closed', () {
    for (final patch in <Map<String, dynamic>>[
      {'id': null},
      {'startTime': '2026-12-01'},
      {'ticketTypes': null},
      {'suggestedEvents': {}},
      {'venue': 'wrong'},
      {
        'ticketTypes': [
          {'id': 7}
        ]
      },
      {'organizerName': 17},
    ]) {
      expect(() => EventDetail.fromJson({...detailMap(), ...patch}),
          throwsFormatException);
    }
  });
  test(
      'availability requires APPROVED, ON_SALE, remaining quantity and sale/event windows',
      () {
    for (final patch in <Map<String, dynamic>>[
      {'status': 'ONGOING'},
      {'status': 'COMPLETED'},
      {'salesStatus': 'SOLD_OUT'},
      {'salesStatus': 'NOT_ON_SALE'},
      {'salesStatus': 'SALES_ENDED'},
      {'salesStatus': 'UNKNOWN'},
    ]) {
      expect(
          EventDetail.fromJson({...detailMap(), ...patch})
              .canSelectAt(detailNow),
          isFalse);
    }
    final ticket =
        (detailMap()['ticketTypes'] as List).single as Map<String, dynamic>;
    for (final patch in <Map<String, dynamic>>[
      {'remainingQuantity': 0},
      {'salesStatus': 'NOT_ON_SALE'},
      {'saleStartTime': '2026-11-26T00:00:00'},
      {'saleEndTime': '2026-11-24T00:00:00'}
    ]) {
      expect(
          EventDetail.fromJson({
            ...detailMap(),
            'ticketTypes': [
              {...ticket, ...patch}
            ]
          }).canSelectAt(detailNow),
          isFalse);
    }
    final e = EventDetail.fromJson(detailMap());
    expect(e.canSelectAt(e.summary.startTime), isFalse);
    expect(e.bookingLabelAt(e.summary.endTime), 'Sự kiện đã kết thúc');
  });
  test(
      'invalid IDs are rejected before HTTP and overflow/noninteger routes rejected',
      () async {
    final adapter = FakeAdapter((r) async => response('{}', 200));
    final repo = EventRepositoryImpl(EventApiService(makeClient(adapter)));
    for (final value in ['0', '-1', '1.5', 'abc', '2147483648', '01']) {
      expect(parseEventId(value), isNull);
    }
    await expectLater(repo.getEventDetail(0), throwsFormatException);
    expect(adapter.requests, isEmpty);
  });
  for (final status in [404, 500]) {
    test('HTTP$status remains typed, no retry or invented business status',
        () async {
      final adapter = FakeAdapter(
          (r) async => response('{"code":"REQUEST_ERROR"}', status));
      final repo = EventRepositoryImpl(EventApiService(makeClient(adapter)));
      await expectLater(
          repo.getEventDetail(42),
          throwsA(isA<ServerException>()
              .having((e) => e.status, 'status', status)));
      expect(adapter.requests.length, 1);
    });
  }
  test('timeout maps transport error; mismatched ID response rejected',
      () async {
    final adapter = FakeAdapter((r) async => throw DioException(
        requestOptions: r, type: DioExceptionType.receiveTimeout));
    await expectLater(
        EventRepositoryImpl(EventApiService(makeClient(adapter)))
            .getEventDetail(42),
        throwsA(isA<NetworkException>()));
    final wrong = FakeAdapter(
        (r) async => response(encodeLosslessJson(detailMap(id: 43)), 200));
    await expectLater(
        EventRepositoryImpl(EventApiService(makeClient(wrong)))
            .getEventDetail(42),
        throwsFormatException);
  });
}

import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/utils/date_time_formatter.dart';
import 'package:eventhub_mobile/features/staff/data/staff_api_service.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_event_detail.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_ticket_stats.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/staff_fixtures.dart';
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  test(
      'detail DTO independent from assignment-list DTO; UTC and nullable metadata',
      () {
    final e = StaffEventDetail.fromJson(staffDetailJson());
    expect(e.eventId, 42);
    expect(e.venueCapacity, 100);
    expect(e.imageZoneUrl, isNull);
    expect(e.eventName, 'QA Staff Event 42');
    expect(formatGmt7(e.startTime), contains('17:00'));
    expect(e.startTime.isUtc, isTrue);
    final optional = staffDetailJson();
    for (final key in [
      'description',
      'venueCity',
      'venueAddress',
      'organizerName',
      'venueCapacity',
      'eventStatus',
      'staffStatus'
    ]) {
      optional[key] = null;
    }
    expect(StaffEventDetail.fromJson(optional).venueCapacity, isNull);
  });
  test('authoritative rate is percentage and remaining is not total minus used',
      () {
    final s = StaffTicketStats.fromJson(staffStatsJson());
    expect(s.progress, .742);
    expect(s.checkInRate, 74.2);
    expect(s.remainingTickets, 250);
    final zero = StaffTicketStats.fromJson({
      'totalTickets': 0,
      'checkedInTickets': 0,
      'remainingTickets': 0,
      'checkInRate': 0
    });
    expect(zero.progress, 0);
  });
  for (final field in [
    'totalTickets',
    'checkedInTickets',
    'remainingTickets',
    'checkInRate'
  ]) {
    test(
        'stats rejects missing $field rather than inventing zero',
        () => expect(
            () => StaffTicketStats.fromJson({...staffStatsJson(), field: null}),
            throwsFormatException));
  }
  for (final rate in [-1, 101, double.nan, double.infinity, '74.2']) {
    test(
        'reject invalid rate $rate',
        () => expect(
            () => StaffTicketStats.fromJson(
                {...staffStatsJson(), 'checkInRate': rate}),
            throwsFormatException));
  }
  test('shared transport uses only the two expected GETs', () async {
    final adapter = FakeAdapter((o) async => response(
        jsonEncode(
            o.path.endsWith('/stats') ? staffStatsJson() : staffDetailJson()),
        200));
    final client = ApiClient(
        baseUrl: 'http://localhost:8080',
        cookieJar: CookieJar(),
        adapter: adapter,
        enableSession: false);
    addTearDown(client.close);
    final repo = StaffRepositoryImpl(StaffApiService(client));
    expect((await repo.eventDetail(42)).eventId, 42);
    expect((await repo.ticketStats(42)).remainingTickets, 250);
    expect(adapter.requests.map((o) => '${o.method} ${o.path}'),
        ['GET /api/staff/events/42', 'GET /api/staff/events/42/stats']);
  });
  for (final id in [0, -1, 2147483648]) {
    test('invalid Integer ID $id never reaches transport', () async {
      final adapter = FakeAdapter((_) async => response('{}', 200));
      final c = ApiClient(
          baseUrl: 'http://localhost:8080',
          cookieJar: CookieJar(),
          adapter: adapter,
          enableSession: false);
      addTearDown(c.close);
      final repo = StaffRepositoryImpl(StaffApiService(c));
      await expectLater(repo.eventDetail(id), throwsFormatException);
      await expectLater(repo.ticketStats(id), throwsFormatException);
      expect(adapter.requests, isEmpty);
    });
  }
  test('mismatched event rejected', () async {
    final c = ApiClient(
        baseUrl: 'http://localhost:8080',
        cookieJar: CookieJar(),
        adapter: FakeAdapter(
            (_) async => response(jsonEncode(staffDetailJson(id: 43)), 200)),
        enableSession: false);
    addTearDown(c.close);
    await expectLater(StaffRepositoryImpl(StaffApiService(c)).eventDetail(42),
        throwsFormatException);
  });
  for (final status in [401, 403, 404, 500]) {
    test('detail and stats preserve HTTP$status', () async {
      final c = ApiClient(
          baseUrl: 'http://localhost:8080',
          cookieJar: CookieJar(),
          adapter: FakeAdapter((_) async => response('{}', status)),
          enableSession: false);
      addTearDown(c.close);
      final repo = StaffRepositoryImpl(StaffApiService(c));
      final error = throwsA(
          isA<ServerException>().having((e) => e.status, 'HTTP', status));
      await expectLater(repo.eventDetail(42), error);
      await expectLater(repo.ticketStats(42), error);
    });
  }
}

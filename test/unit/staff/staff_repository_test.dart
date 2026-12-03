import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/staff/data/staff_api_service.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_assigned_event.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/staff_fixtures.dart';
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  test('exact DTO IDs, UTC time, optional metadata and derived counts', () {
    final e = StaffAssignedEvent.fromJson(staffJson());
    expect(e.assignmentId, 99);
    expect(e.eventId, 42);
    expect(e.startTime.isUtc, isTrue);
    expect(e.startTime.hour, 10);
    expect(e.activeAssignment, isTrue);
    expect(e.percentage, '30.0%');
    expect(e.thumbnailImageUrl, isNull);
    expect(
        StaffAssignedEvent.fromJson(
            {...staffJson(), 'totalTickets': 0, 'checkedInTickets': 0}).ratio,
        0);
    final inconsistent =
        StaffAssignedEvent.fromJson({...staffJson(), 'checkedInTickets': 11});
    expect(inconsistent.countsConsistent, isFalse);
    expect(inconsistent.ratio, 1);
    expect(inconsistent.percentage, 'Chưa xác định');
    expect(
        StaffAssignedEvent.fromJson(staffJson(status: 'INACTIVE'))
            .activeAssignment,
        isFalse);
  });
  for (final field in [
    'assignmentId',
    'eventId',
    'eventName',
    'startTime',
    'endTime',
    'assignedAt',
    'totalTickets',
    'checkedInTickets'
  ]) {
    test(
        'reject malformed $field',
        () => expect(
            () => StaffAssignedEvent.fromJson({...staffJson(), field: null}),
            throwsFormatException));
  }
  test('date precedence, exact status and invalid dates', () {
    expect(const StaffEventFilter().query, isEmpty);
    expect(const StaffEventFilter(status: StaffEventStatusFilter.ongoing).query,
        {'status': 'ONGOING'});
    expect(
        const StaffEventFilter(
                date: '2026-11-27', status: StaffEventStatusFilter.ongoing)
            .query,
        {'date': '2026-11-27'});
    for (final date in [
      '2026-02-30',
      '2026-1-1',
      '2026-11-27T00:00:00',
      'bad'
    ]) {
      expect(() => StaffEventFilter(date: date).query, throwsFormatException);
    }
  });
  for (final body in [
    <Object>[],
    [staffJson()]
  ]) {
    test('shared ApiClient GET parses ${body.length} assignments', () async {
      final adapter = FakeAdapter((_) async => response(jsonEncode(body), 200));
      final client = ApiClient(
          baseUrl: 'http://localhost:8080',
          adapter: adapter,
          cookieJar: CookieJar(),
          enableSession: false);
      addTearDown(client.close);
      final repo = StaffRepositoryImpl(StaffApiService(client));
      final result = await repo.assignedEvents(
          filter:
              const StaffEventFilter(status: StaffEventStatusFilter.approved));
      expect(result.length, body.length);
      expect(adapter.requests.single.method, 'GET');
      expect(adapter.requests.single.path, '/api/staff/events');
      expect(adapter.requests.single.queryParameters, {'status': 'APPROVED'});
    });
  }
  for (final code in [401, 403, 500]) {
    test('preserves HTTP $code failure without list fabrication', () async {
      final adapter = FakeAdapter((_) async => response('{}', code));
      final client = ApiClient(
          baseUrl: 'http://localhost:8080',
          adapter: adapter,
          cookieJar: CookieJar(),
          enableSession: false);
      addTearDown(client.close);
      await expectLater(
          StaffRepositoryImpl(StaffApiService(client)).assignedEvents(),
          throwsA(anything));
      expect(adapter.requests.length, 1);
    });
  }
  for (final body in [
    <String, Object>{},
    [staffJson(), staffJson()],
    [null]
  ]) {
    test('reject malformed or duplicate list $body', () async {
      final adapter = FakeAdapter((_) async => response(jsonEncode(body), 200));
      final client = ApiClient(
          baseUrl: 'http://localhost:8080',
          adapter: adapter,
          cookieJar: CookieJar(),
          enableSession: false);
      addTearDown(client.close);
      await expectLater(
          StaffRepositoryImpl(StaffApiService(client)).assignedEvents(),
          throwsFormatException);
    });
  }
}

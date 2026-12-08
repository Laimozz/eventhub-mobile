import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/utils/date_time_formatter.dart';
import 'package:eventhub_mobile/features/admin/events/domain/models/admin_event_review.dart';
import 'package:eventhub_mobile/features/admin/events/data/admin_events_api_service.dart';
import 'package:eventhub_mobile/features/admin/events/data/admin_events_repository_impl.dart';
import '../../../support/admin_event_fixtures.dart';
import '../../core/auth_interceptor_test.dart' show makeClient, seed;
import '../../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  test('pending page organizer metadata and complete separate detail DTO', () {
    final p = AdminPendingPage.fromJson(adminPageJson());
    expect(p.items.single.organizer.email, 'organizer@example.test');
    expect(p.totalElements, 1);
    expect(p.pageSize, 20);
    final d = AdminReviewDetail.fromJson(adminDetailJson());
    expect(d.organizer.id, d.organizerId);
    expect(d.version.toString(), '7');
    expect(d.venue.capacity, 300);
    expect(d.guests.single.role, 'Ca sĩ');
    expect(d.tickets.single.price.toDecimalString(), '123456789.25');
    expect(d.tickets.single.reserved, 0);
    expect(d.tickets.single.remaining, 100);
    expect(d.organizerCanEdit, isTrue);
    expect(d.organizerCanCancel, isTrue);
    expect(d.cancelReason, isNull);
    expect(d.canceledAt, isNull);
    expect(d.imageZone, isNull);
    expect(formatGmt7(d.start), '07/12/2026 00:30');
    expect(d.start.isUtc, isTrue);
    expect(d.end.difference(d.start), const Duration(hours: 2));
  });
  test('optional images/cancellation fields and exact Long maximum roundtrip',
      () {
    final j = adminDetailJson(version: JsonNumber('9223372036854775807'));
    final e = j['event'] as Map<String, dynamic>;
    e.addAll({
      'thumbnailImageUrl': 'https://images.test/t.png',
      'bannerImageUrl': 'https://images.test/b.png',
      'imageZoneUrl': 'https://images.test/z.png',
      'cancelReason': 'Lý do',
      'rejectReason': 'Cũ',
      'canceledAt': '2026-12-01T08:00:00+07:00'
    });
    final d = AdminReviewDetail.fromJson(j);
    expect(d.banner, endsWith('/b.png'));
    expect(d.rejectReason, 'Cũ');
    expect(d.canceledAt, DateTime.utc(2026, 12, 1, 1));
    expect(encodeLosslessJson({'version': d.version.wire}),
        '{"version":9223372036854775807}');
  });
  for (final bad in [
    null,
    -1,
    1.5,
    '7',
    JsonNumber('1.0'),
    JsonNumber('9223372036854775808')
  ]) {
    test('reject invalid version $bad',
        () => expect(() => ReviewVersion.parse(bad), throwsFormatException));
  }
  for (final key in ['event', 'organizer', 'version']) {
    test('missing required detail $key fails closed', () {
      final j = adminDetailJson()..remove(key);
      expect(() => AdminReviewDetail.fromJson(j), throwsFormatException);
    });
  }
  test('malformed nested list and wrong organizer rejected', () {
    final j = adminDetailJson();
    (j['event'] as Map)['ticketTypes'] = null;
    expect(() => AdminReviewDetail.fromJson(j), throwsFormatException);
    final other = adminDetailJson();
    (other['event'] as Map)['organizerId'] = 99;
    expect(() => AdminReviewDetail.fromJson(other), throwsFormatException);
  });
  test('reason trimmed blank 255/256 and UTF16 limits', () {
    expect(rejectionError(' \n '), isNotNull);
    expect(rejectionError('a' * 255), isNull);
    expect(rejectionError('a' * 256), isNotNull);
    expect(rejectionError('😀' * 128), isNotNull);
  });
  test('real client GET paths page params POST exact JSON CSRF cookies',
      () async {
    final adapter = FakeAdapter((r) async => response(
        encodeLosslessJson(r.method == 'POST'
            ? adminResultJson(
                reason: r.path.endsWith('reject') ? 'Lý do QA' : null)
            : r.path.endsWith('/pending')
                ? adminPageJson()
                : adminDetailJson()),
        200));
    final client = makeClient(adapter);
    await seed(client);
    final repo = AdminEventsRepositoryImpl(AdminEventsApiService(client));
    await repo.pending(0);
    final d = await repo.detail(42);
    await repo.decide(42, d.version);
    await repo.decide(42, d.version, reason: '  Lý do QA  ');
    expect(adapter.requests.map((r) => r.path), [
      '/api/admin/events/pending',
      '/api/admin/events/pending/42',
      '/api/admin/events/42/approve',
      '/api/admin/events/42/reject'
    ]);
    expect(adapter.requests.first.queryParameters, {'page': 0, 'pageSize': 20});
    for (final r in adapter.requests.skip(2)) {
      expect(r.headers['X-CSRF-Protection'], '1');
      expect(r.headers['cookie'].toString(), contains('access_token'));
    }
    expect(encodeLosslessJson(adapter.requests[2].data), '{"version":7}');
    expect(encodeLosslessJson(adapter.requests[3].data),
        '{"version":7,"reason":"Lý do QA"}');
  });
  for (final status in [400, 401, 403, 404, 409, 500]) {
    test('POST$status no auth refresh or replay and error preserved', () async {
      final adapter = FakeAdapter((_) async => response(
          jsonEncode({
            'status': status,
            'message': 'failure',
            'code': 'EVENT_VERSION_CONFLICT',
            'errors': {'reason': 'invalid'}
          }),
          status));
      final refresh = FakeAdapter((_) async => response('{}', 200));
      final repo = AdminEventsRepositoryImpl(
          AdminEventsApiService(makeClient(adapter, refresh: refresh)));
      await expectLater(
          repo.decide(42, ReviewVersion.parse(7)),
          throwsA(isA<ServerException>()
              .having((e) => e.status, 'status', status)));
      expect(adapter.requests.length, 1);
      expect(refresh.requests, isEmpty);
    });
  }
  test('timeout is not replayed through the actual interceptor', () async {
    final adapter = FakeAdapter((r) async => throw DioException(
        requestOptions: r, type: DioExceptionType.receiveTimeout));
    final repo =
        AdminEventsRepositoryImpl(AdminEventsApiService(makeClient(adapter)));
    await expectLater(repo.decide(42, ReviewVersion.parse(7)),
        throwsA(isA<NetworkException>()));
    expect(adapter.requests.length, 1);
  });
  test('mismatched result/status/version and page rejected', () async {
    final adapter = FakeAdapter((r) async => response(
        encodeLosslessJson(r.method == 'POST'
            ? adminResultJson(id: 43)
            : adminPageJson(page: 1)),
        200));
    final repo =
        AdminEventsRepositoryImpl(AdminEventsApiService(makeClient(adapter)));
    await expectLater(repo.pending(0), throwsFormatException);
    await expectLater(
        repo.decide(42, ReviewVersion.parse(7)), throwsFormatException);
  });
}

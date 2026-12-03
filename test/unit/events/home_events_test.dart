import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/utils/currency_formatter.dart';
import 'package:eventhub_mobile/core/utils/date_time_formatter.dart';
import 'package:eventhub_mobile/features/events/data/event_api_service.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_summary.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/home_events_controller.dart';
import '../../support/event_fixtures.dart';
import '../core/auth_interceptor_test.dart' show makeClient;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  test('summary preserves exact money, UTC and GMT+7 rollover', () {
    final e = EventSummary.fromJson(eventMap());
    expect(formatVnd(e.startingPrice!), '150.000,25 đ');
    expect(e.startTime.isUtc, isTrue);
    expect(formatGmt7(e.startTime), '02/12/2026 01:30');
    expect(e.id, 42);
    final large = EventSummary.fromJson(
        {...eventMap(), 'startingPrice': JsonNumber('99999999999999999.99')});
    expect(formatVnd(large.startingPrice!), '99.999.999.999.999.999,99 đ');
  });
  test(
      'null price stays unknown; free price stays zero; unknown sales fail closed',
      () {
    expect(
        EventSummary.fromJson({...eventMap(), 'startingPrice': null})
            .startingPrice,
        isNull);
    expect(
        formatVnd(EventSummary.fromJson({...eventMap(), 'startingPrice': 0})
            .startingPrice!),
        '0 đ');
    expect(
        EventSummary.fromJson({...eventMap(), 'salesStatus': 'FUTURE'})
            .salesStatus,
        EventSalesStatus.unavailable);
  });
  test('missing fields, binary money, date-only and nonpublic status rejected',
      () {
    for (final pair in [
      ('id', null),
      ('name', null),
      ('startTime', '2026-12-01'),
      ('startingPrice', 15.5),
      ('status', 'PENDING')
    ]) {
      expect(() => EventSummary.fromJson({...eventMap(), pair.$1: pair.$2}),
          throwsFormatException);
    }
    expect(
        () => PublicEventPage.fromJson({'items': []}), throwsFormatException);
  });
  test('repository uses cookie-enabled API, bounded page and exact DTO adapter',
      () async {
    final adapter = FakeAdapter((r) async => response(
        r.path.endsWith('/categories')
            ? '[{"id":1,"name":"Âm nhạc","description":null}]'
            : '{"content":[$eventJson],"page":0,"size":10,"totalElements":11,"totalPages":2}',
        200));
    final repo = EventRepositoryImpl(EventApiService(makeClient(adapter)));
    final page = await repo.getPublicEvents();
    expect(page.hasNext, isTrue);
    expect(page.items.single.startingPrice!.toDecimalString(), '150000.25');
    expect((await repo.getCategories()).single.id, 1);
    expect(adapter.requests.first.uri.path, '/api/public/events');
    expect(adapter.requests.first.queryParameters, {'page': 0, 'size': 10});
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });
  for (final status in [403, 500]) {
    test('HTTP$status propagates once, without automatic retry', () async {
      final adapter = FakeAdapter((r) async => response('{}', status));
      final repo = EventRepositoryImpl(EventApiService(makeClient(adapter)));
      await expectLater(
          repo.getPublicEvents(), throwsA(isA<ServerException>()));
      expect(adapter.requests.length, 1);
    });
  }
  test('timeout remains transport error and is not retried', () async {
    final adapter = FakeAdapter((r) async => throw DioException(
        requestOptions: r, type: DioExceptionType.receiveTimeout));
    final repo = EventRepositoryImpl(EventApiService(makeClient(adapter)));
    await expectLater(repo.getPublicEvents(), throwsA(isA<NetworkException>()));
    expect(adapter.requests.length, 1);
  });
  test(
      'initial load and refresh coalesce, explicit retry recovers from failure',
      () async {
    final repo = FixtureEventRepository();
    final gate = Completer<PublicEventPage>();
    repo.fetch = () => gate.future;
    final c = ProviderContainer(
        overrides: [eventRepositoryProvider.overrideWithValue(repo)]);
    addTearDown(c.dispose);
    final initial = c.read(homeEventsControllerProvider.future);
    final controller = c.read(homeEventsControllerProvider.notifier);
    final during = controller.refresh();
    expect(repo.eventCalls, 1);
    gate.complete(eventPage(empty: true));
    expect((await initial).events.items, isEmpty);
    await during;
    repo.fetch = () async => throw const FormatException('bad response');
    await controller.refresh();
    expect(c.read(homeEventsControllerProvider).hasError, isTrue);
    final next = Completer<PublicEventPage>();
    repo.fetch = () => next.future;
    final a = controller.refresh(), b = controller.refresh();
    expect(repo.eventCalls, 3);
    next.complete(eventPage());
    await Future.wait([a, b]);
    expect(
        c
            .read(homeEventsControllerProvider)
            .requireValue
            .events
            .items
            .single
            .id,
        42);
    expect(repo.categoryCalls, 3);
  });
}

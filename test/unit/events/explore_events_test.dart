import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/features/events/data/event_api_service.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_filter.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_summary.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/explore_events_controller.dart';
import '../../support/explore_fixtures.dart';
import '../core/auth_interceptor_test.dart' show makeClient;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  ProviderContainer container(ExploreRepository repo) {
    final c = ProviderContainer(
        overrides: [eventRepositoryProvider.overrideWithValue(repo)]);
    addTearDown(c.dispose);
    c.listen(exploreEventsControllerProvider, (_, __) {});
    return c;
  }

  test('supported combined query encodes exact Vietnam calendar boundaries',
      () async {
    final filter = EventFilter(
        search: ' concert ',
        categoryId: 7,
        city: 'TP. Hồ Chí Minh',
        fromDate: EventFilter.dayStart(DateTime(2026, 12, 1)),
        toDate: EventFilter.dayEnd(DateTime(2026, 12, 2)));
    final adapter = FakeAdapter((r) async => response(
        '{"content":[],"page":0,"size":10,"totalElements":0,"totalPages":0}',
        200));
    final repo = EventRepositoryImpl(EventApiService(makeClient(adapter)));
    await repo.getPublicEvents(filter: filter);
    expect(adapter.requests.single.queryParameters, {
      'page': 0,
      'size': 10,
      'search': 'concert',
      'categoryId': 7,
      'city': 'TP. Hồ Chí Minh',
      'fromDate': '2026-11-30T17:00:00.000',
      'toDate': '2026-12-02T16:59:59.999999'
    });
    expect(const EventFilter().toQuery(), isEmpty);
  });
  testWidgets(
      '400ms debounce, rapid input, stale initial and search responses rejected',
      (tester) async {
    final repo = ExploreRepository();
    final gates = <String, Completer<PublicEventPage>>{};
    repo.send =
        (p, f) => (gates[f.search] = Completer<PublicEventPage>()).future;
    final c = container(repo);
    c.read(exploreEventsControllerProvider);
    final notifier = c.read(exploreEventsControllerProvider.notifier);
    notifier.updateSearch(' a ');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 399));
    expect(repo.calls.length, 1);
    notifier.updateSearch('ab');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(repo.calls.map((e) => e.$2.search), ['', 'ab']);
    notifier.updateSearch('abc');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    gates['abc']!.complete(explorePage(0, ids: [3]));
    await tester.pump();
    gates['ab']!.complete(explorePage(0, ids: [2]));
    gates['']!.complete(explorePage(0, ids: [1]));
    await tester.pump();
    expect(
        c
            .read(exploreEventsControllerProvider)
            .requireValue
            .page
            .items
            .single
            .id,
        3);
  });
  test(
      'pagination deduplicates IDs, prevents duplicate loads and stops at last page',
      () async {
    final repo = ExploreRepository()..send = (p, f) async => explorePage(p);
    final c = container(repo);
    await c.read(exploreEventsControllerProvider.future);
    final n = c.read(exploreEventsControllerProvider.notifier);
    final gate = Completer<PublicEventPage>();
    repo.send = (p, f) => gate.future;
    final first = n.loadNextPage();
    await n.loadNextPage();
    expect(repo.calls.length, 2);
    gate.complete(explorePage(1, ids: [42, 43], pages: 2));
    await first;
    expect(
        c
            .read(exploreEventsControllerProvider)
            .requireValue
            .page
            .items
            .map((e) => e.id),
        [42, 43]);
    await n.loadNextPage();
    expect(repo.calls.length, 2);
  });
  test(
      'filter change rejects old next page; failure retry preserves existing items',
      () async {
    final repo = ExploreRepository()..send = (p, f) async => explorePage(p);
    final c = container(repo);
    await c.read(exploreEventsControllerProvider.future);
    final n = c.read(exploreEventsControllerProvider.notifier);
    final gate = Completer<PublicEventPage>();
    repo.send = (p, f) => gate.future;
    final old = n.loadNextPage();
    repo.send = (p, f) async => explorePage(p, ids: [70]);
    n.applyFilter(const EventFilter(city: 'Hà Nội', categoryId: 1));
    await c.read(exploreEventsControllerProvider.future);
    gate.complete(explorePage(1, ids: [99]));
    await old;
    expect(
        c
            .read(exploreEventsControllerProvider)
            .requireValue
            .page
            .items
            .single
            .id,
        70);
    expect(repo.calls.last.$1, 0);
    repo.send = (p, f) async => throw Exception('offline');
    await n.loadNextPage();
    expect(
        c.read(exploreEventsControllerProvider).requireValue.moreError, isTrue);
    expect(
        c
            .read(exploreEventsControllerProvider)
            .requireValue
            .page
            .items
            .single
            .id,
        70);
    repo.send = (p, f) async => explorePage(p, ids: [71], pages: 2);
    await n.loadNextPage();
    expect(
        c
            .read(exploreEventsControllerProvider)
            .requireValue
            .page
            .items
            .map((e) => e.id),
        [70, 71]);
    n.clear();
    await c.read(exploreEventsControllerProvider.future);
    expect(repo.calls.last.$1, 0);
    expect(repo.calls.last.$2.isEmpty, isTrue);
  });
  testWidgets('initial error retry and disposal cancel pending debounce',
      (tester) async {
    final repo = ExploreRepository()
      ..send = (p, f) async => throw Exception('offline');
    final c = container(repo);
    await expectLater(
        c.read(exploreEventsControllerProvider.future), throwsException);
    repo.send = (p, f) async => explorePage(p, ids: [], pages: 0);
    final n = c.read(exploreEventsControllerProvider.notifier);
    n.retry();
    expect((await c.read(exploreEventsControllerProvider.future)).page.items,
        isEmpty);
    n.updateSearch('pending');
    await tester.pump();
    c.dispose();
    await tester.pump(const Duration(milliseconds: 400));
    expect(repo.calls.length, 2);
  });
}

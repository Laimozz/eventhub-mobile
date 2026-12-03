import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/app/router/route_names.dart';
import 'package:eventhub_mobile/core/config/env_config.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_filter.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/explore_events_controller.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _Http extends HttpOverrides {}

void main() {
  testWidgets('live GET-only Explore filters, page contract and guest renderer',
      (tester) async {
    late ProviderContainer c;
    await tester.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
          expect(['http://127.0.0.1:8080', 'http://localhost:8080'],
              contains(EnvConfig.apiBaseUrl));
          final client = ApiClient(
              baseUrl: EnvConfig.apiBaseUrl,
              secureStorage: MemorySecureBackend());
          addTearDown(client.close);
          c = ProviderContainer(
              overrides: [apiClientProvider.overrideWithValue(client)]);
          addTearDown(c.dispose);
          final repo = c.read(eventRepositoryProvider);
          final categories = await repo.getCategories();
          for (final filter in [
            const EventFilter(search: 'Concert'),
            const EventFilter(categoryId: 1),
            const EventFilter(city: 'Hà Nội'),
            EventFilter(
                fromDate: EventFilter.dayStart(DateTime(2026, 12, 1)),
                toDate: EventFilter.dayEnd(DateTime(2026, 12, 31)))
          ]) {
            final page = await repo.getPublicEvents(filter: filter);
            expect(page.page, 0);
            expect(page.size, 10);
          }
          final next = await repo.getPublicEvents(page: 1);
          expect(next.page, 1);
          await c.read(exploreEventsControllerProvider.future);
          c.read(exploreEventsControllerProvider.notifier).applyFilter(
              EventFilter(
                  search: 'Concert',
                  categoryId: 1,
                  city: 'Hà Nội',
                  fromDate: EventFilter.dayStart(DateTime(2026, 12, 1)),
                  toDate: EventFilter.dayEnd(DateTime(2026, 12, 31))));
          final result = await c.read(exploreEventsControllerProvider.future);
          debugPrint(
              'Live Explore: categories=${categories.length}, filtered events=${result.page.items.length}; parameters accepted. Empty data does not prove matching/exclusion across populated pages.');
          // Warm the same real categories provider before rendering in fake clock.
          await c.read(categoriesProvider.future);
          c.read(appRouterProvider).goNamed(AppRoute.explore.name);
        }, _Http()));
    await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await tester.pumpAndSettle();
    expect(find.text('Khám phá sự kiện'), findsOneWidget);
    if (c
        .read(exploreEventsControllerProvider)
        .requireValue
        .page
        .items
        .isEmpty) {
      expect(find.text('Không tìm thấy sự kiện phù hợp với bộ lọc'),
          findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  }, skip: !const bool.fromEnvironment('RUN_BACKEND_EXPLORE'));
}

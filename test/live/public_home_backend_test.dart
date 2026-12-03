import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/core/config/env_config.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/home_events_controller.dart';
import 'package:eventhub_mobile/features/events/presentation/widgets/event_card.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _RealHttp extends HttpOverrides {}

void main() {
  testWidgets(
      'live guest Home uses real repository, controller and GET-only backend',
      (tester) async {
    late ProviderContainer container;
    final requests = <String>[];
    final data = (await tester
        .runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
              expect(['http://127.0.0.1:8080', 'http://localhost:8080'],
                  contains(EnvConfig.apiBaseUrl));
              final client = ApiClient(
                  baseUrl: EnvConfig.apiBaseUrl,
                  secureStorage: MemorySecureBackend());
              addTearDown(client.close);
              client.dio.interceptors
                  .add(InterceptorsWrapper(onRequest: (options, handler) {
                expect(options.method, 'GET');
                requests.add(options.path);
                handler.next(options);
              }));
              container = ProviderContainer(
                  overrides: [apiClientProvider.overrideWithValue(client)]);
              addTearDown(container.dispose);
              return container.read(homeEventsControllerProvider.future);
            }, _RealHttp())))!;
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const EventHubApp()));
    await tester.pumpAndSettle();
    expect(find.text('EventHub Mobile'), findsOneWidget);
    if (data.events.items.isEmpty) {
      expect(find.text('Chưa có sự kiện nào sắp diễn ra'), findsOneWidget);
    } else {
      expect(find.byType(EventCard), findsWidgets);
    }
    expect(requests.toSet(), {'/api/public/events', '/api/categories'});
    expect(requests.length, 2);
    expect(tester.takeException(), isNull);
    // Re-render the real result after an explicit second bounded GET snapshot.
    await tester.runAsync(() => HttpOverrides.runWithHttpOverrides(
        () => container.read(homeEventsControllerProvider.notifier).refresh(),
        _RealHttp()));
    await tester.pumpAndSettle();
    expect(container.read(homeEventsControllerProvider).hasValue, isTrue);
    expect(requests.length, 4);
    debugPrint(
        'Live public Home: events=${data.events.items.length}, categories=${data.categories.length}; GET-only, refresh PASS. Host Flutter renderer; not a native-device test.');
  }, skip: !const bool.fromEnvironment('RUN_BACKEND_HOME'));
}

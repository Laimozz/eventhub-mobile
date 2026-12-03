import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/config/env_config.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/event_detail_controller.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _Http extends HttpOverrides {}

void main() {
  testWidgets('live public detail or404 through repository and Flutter screen',
      (tester) async {
    late ProviderContainer c;
    late int id;
    var unavailable = false;
    final methods = <String>[];
    await tester.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
          expect(['http://127.0.0.1:8080', 'http://localhost:8080'],
              contains(EnvConfig.apiBaseUrl));
          final client = ApiClient(
              baseUrl: EnvConfig.apiBaseUrl,
              secureStorage: MemorySecureBackend());
          addTearDown(client.close);
          client.dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
            methods.add(o.method);
            h.next(o);
          }));
          c = ProviderContainer(
              overrides: [apiClientProvider.overrideWithValue(client)]);
          addTearDown(c.dispose);
          final page = await c.read(eventRepositoryProvider).getPublicEvents();
          id = page.items.isEmpty ? 1 : page.items.first.id;
          final subscription =
              c.listen(eventDetailControllerProvider(id), (_, __) {});
          addTearDown(subscription.close);
          try {
            await c.read(eventDetailControllerProvider(id).future);
          } on ServerException catch (e) {
            expect(e.status, 404);
            unavailable = true;
          }
          c.read(appRouterProvider).go('/customer/events/$id');
          debugPrint(
              'Live event detail id=$id: ${unavailable ? 'HTTP404; no public list event available' : 'HTTP200'}. GET-only; native device not tested.');
        }, _Http()));
    await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await tester.pumpAndSettle();
    if (unavailable) {
      expect(find.text('Sự kiện không tồn tại hoặc không còn công khai'),
          findsOneWidget);
    }
    expect(methods.every((m) => m == 'GET'), isTrue);
    expect(methods.length, 2);
    expect(tester.takeException(), isNull);
  }, skip: !const bool.fromEnvironment('RUN_BACKEND_DETAIL'));
}

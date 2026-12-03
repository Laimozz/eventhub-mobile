import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/tickets/presentation/controllers/my_tickets_controller.dart';
import 'package:eventhub_mobile/features/tickets/presentation/widgets/ticket_card_widget.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _Sockets extends HttpOverrides {}

void main() {
  testWidgets('QA CUSTOMER real tickets GET through repository/provider/screen',
      (tester) async {
    final password = Platform.environment['EVENTHUB_TEST_PASSWORD'] ?? '';
    final email = Platform.environment['EVENTHUB_TEST_EMAIL'] ?? '';
    expect(password.isNotEmpty && email.isNotEmpty, isTrue);
    late ApiClient client;
    late ProviderContainer c;
    late MyTicketsState result;
    final requests = <String>[];
    await tester.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
          client = ApiClient(
              baseUrl: 'http://127.0.0.1:8080',
              secureStorage: MemorySecureBackend());
          addTearDown(client.close);
          client.dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
            requests.add('${o.method} ${o.uri.path}');
            if (o.method == 'GET' ||
                (o.method == 'POST' && o.uri.path == '/api/auth/login')) {
              h.next(o);
            } else {
              h.reject(DioException(
                  requestOptions: o,
                  error: StateError('QA tickets test forbids mutations')));
            }
          }));
          c = ProviderContainer(
              overrides: [apiClientProvider.overrideWithValue(client)]);
          addTearDown(c.dispose);
          expect(
              await c
                  .read(authControllerProvider.notifier)
                  .login(email: email, password: password),
              isTrue);
          c.read(appRouterProvider).go('/customer/my-tickets');
          await tester.pumpWidget(UncontrolledProviderScope(
              container: c, child: const EventHubApp()));
          result = await c
              .read(myTicketsControllerProvider(null).future)
              .timeout(const Duration(seconds: 20));
        }, _Sockets()));
    await tester.pumpAndSettle();
    expect(result.ownerId, isNotNull);
    expect(result.page.page, 0);
    expect(result.page.size, 20);
    if (result.page.items.isEmpty) {
      expect(find.text('Chưa có vé trong mục này'), findsOneWidget);
    } else {
      expect(find.byType(TicketCardWidget),
          findsNWidgets(result.page.items.length));
    }
    expect(requests.where((r) => r == 'GET /api/tickets'), isNotEmpty);
    expect(
        requests.where((r) => r.startsWith('POST ')), ['POST /api/auth/login']);
    // Only counts/status; never ticket codes, QR tokens, passwords or cookies.
    debugPrint(
        'QA tickets HTTP200; page=${result.page.page}; total=${result.page.totalElements}; rendered=${result.page.items.length}');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }, skip: Platform.environment['EVENTHUB_RUN_TICKETS_QA'] != 'true');
}

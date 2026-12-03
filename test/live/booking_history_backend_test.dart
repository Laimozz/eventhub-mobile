import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/utils/currency_formatter.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/booking_history_controller.dart';
import 'package:eventhub_mobile/features/booking/presentation/widgets/booking_history_card.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _Sockets extends HttpOverrides {}

void main() {
  testWidgets(
      'QA real booking list/detail through repository/provider/screens, GET only',
      (tester) async {
    late ApiClient client;
    late ProviderContainer c;
    late BookingHistoryState history;
    late BookingDetail detail;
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
                  error: StateError('Read-only QA forbids mutations')));
            }
          }));
          c = ProviderContainer(
              overrides: [apiClientProvider.overrideWithValue(client)]);
          addTearDown(c.dispose);
          expect(
              await c.read(authControllerProvider.notifier).login(
                  email: Platform.environment['EVENTHUB_TEST_EMAIL'] ?? '',
                  password:
                      Platform.environment['EVENTHUB_TEST_PASSWORD'] ?? ''),
              isTrue);
          c.read(appRouterProvider).go('/customer/bookings');
          await tester.pumpWidget(UncontrolledProviderScope(
              container: c, child: const EventHubApp()));
          history = await c
              .read(bookingHistoryControllerProvider.future)
              .timeout(const Duration(seconds: 20));
          expect(history.items, isNotEmpty,
              reason:
                  'Representative owned booking required for detail verification');
          final next =
              await c.read(bookingRepositoryProvider).getHistory(page: 1);
          expect(next.page, 1);
          expect(next.size, 20);
        }, _Sockets()));
    await tester.pumpAndSettle();
    expect(
        find.byType(BookingHistoryCard), findsNWidgets(history.items.length));
    final id = history.items.first.id;
    await tester.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
          c.read(appRouterProvider).go('/customer/bookings/$id');
          await tester.pump();
          detail = await c
              .read(bookingDetailProvider(id).future)
              .timeout(const Duration(seconds: 20));
        }, _Sockets()));
    await tester.pumpAndSettle();
    expect(detail.id, id);
    expect(find.text('Đơn #$id'), findsOneWidget);
    expect(find.textContaining(formatVnd(detail.total)), findsWidgets);
    expect(
        requests.where((r) => r.startsWith('POST ')), ['POST /api/auth/login']);
    expect(requests, contains('GET /api/bookings/$id'));
    debugPrint(
        'QA booking history/detail HTTP200; total=${history.totalElements}; bookingId=$id; status=${detail.status.name}; amount=${formatVnd(detail.total)}; issued=${detail.items.fold(0, (n, i) => n + i.tickets.length)}');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }, skip: Platform.environment['EVENTHUB_RUN_BOOKING_HISTORY_QA'] != 'true');
}

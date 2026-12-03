import 'package:eventhub_mobile/features/staff/presentation/controllers/manual_lookup_controller.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_ticket_item.dart';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/staff_event_detail_controller.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/staff_events_controller.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _Sockets extends HttpOverrides {}

void main() {
  testWidgets(
      'TASK020 real repository/provider/manual UI GET only, STAFF14 event2',
      (t) async {
    late ApiClient client;
    late ProviderContainer c;
    final requests = <String>[];
    var authenticatedGet = false;
    var httpOnly = false;
    await t.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
          client = ApiClient(
              baseUrl: 'http://127.0.0.1:8080',
              secureStorage: MemorySecureBackend());
          addTearDown(client.close);
          client.dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
            requests.add('${o.method} ${o.uri.path}');
            if (o.method == 'GET' ||
                o.method == 'POST' && o.uri.path == '/api/auth/login') {
              if (o.method == 'GET' &&
                  o.headers['cookie']?.toString().contains('access_token=') ==
                      true) {
                authenticatedGet = true;
              }
              h.next(o);
            } else {
              h.reject(DioException(
                  requestOptions: o,
                  error: StateError('QA forbids mutations')));
            }
          }, onResponse: (r, h) {
            if (r.requestOptions.uri.path == '/api/auth/login') {
              httpOnly = (r.headers['set-cookie'] ?? []).any((v) =>
                  v.contains('access_token=') &&
                  v.toLowerCase().contains('httponly'));
            }
            h.next(r);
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
          final auth = c.read(authControllerProvider);
          expect(auth.user!.id, 14);
          expect(auth.user!.role, UserRole.staff);
          final subscription =
              c.listen(staffEventsControllerProvider, (_, __) {});
          addTearDown(subscription.close);
          final list = await c.read(staffEventsControllerProvider.future);
          expect(list.any((e) => e.eventId == 2), isTrue);
          final stats = await c.read(staffRepositoryProvider).ticketStats(2);
          expect([
            stats.totalTickets,
            stats.checkedInTickets,
            stats.remainingTickets
          ], [
            1,
            1,
            0
          ]);
          expect(stats.checkInRate, 100);
          final tickets = await client.request<Map<String, dynamic>>(
              '/api/staff/events/2/tickets',
              queryParameters: {'page': 0, 'size': 20});
          expect(tickets.statusCode, 200);
          final ticket = (tickets.data!['items'] as List)
              .cast<Map<String, dynamic>>()
              .singleWhere((v) => v['ticketId'] == 1);
          expect(ticket['status'], 'USED');
          expect(ticket['checkedInAt'], isA<String>());
          c.read(appRouterProvider).go('/staff/events/2/lookup');
          await t.pumpWidget(UncontrolledProviderScope(
              container: c, child: const EventHubApp()));
          final detail =
              await c.read(staffEventDetailControllerProvider(2).future);
          expect(detail!.event.eventId, 2);
          expect(detail.event.staffStatus, 'ACTIVE');
          expect(detail.stats.checkedInTickets, 1);
          final data = await c.read(manualLookupControllerProvider(2).future);
          final actual = data!.page.items.singleWhere((t) => t.ticketId == 1);
          expect(actual.status, 'USED');
          expect(actual.canConfirm, isFalse);
          expect(data.customers.any((v) => v.id == actual.customerId), isTrue);
          expect(data.types.any((v) => v.id == actual.ticketTypeId), isTrue);
          final filtered = await c.read(staffRepositoryProvider).tickets(
              2,
              StaffTicketFilter(
                  customerId: actual.customerId,
                  ticketTypeId: actual.ticketTypeId,
                  status: 'USED'));
          expect(filtered.items.any((v) => v.ticketId == 1), isTrue);
        }, _Sockets()));
    await t.pumpAndSettle();
    expect(find.text('USED'), findsOneWidget);
    expect(find.text('Check-in bằng mã đầy đủ'), findsOneWidget);
    expect(authenticatedGet, isTrue);
    expect(httpOnly, isTrue);
    expect(
        requests.where((r) => r.startsWith('POST')), ['POST /api/auth/login']);
    debugPrint(
        'TASK020 live STAFF14 GET200 tickets/customers/types and filters; repository/provider/manual UI USED ticket1; HttpOnly cookie reuse; no check-in POST. F03 not certified.');
    await t.pumpWidget(const SizedBox());
    await t.pump();
  }, skip: Platform.environment['EVENTHUB_RUN_STAFF_MANUAL_QA'] != 'true');
}

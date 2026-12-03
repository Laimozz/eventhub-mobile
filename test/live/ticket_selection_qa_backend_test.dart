import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/config/env_config.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/utils/currency_formatter.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/ticket_selection_controller.dart';
import 'package:eventhub_mobile/features/booking/presentation/widgets/ticket_type_item_card.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/event_detail_controller.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _RealSockets extends HttpOverrides {}

// Existing approved QA account only; no registration, booking or payment writes.
// Credentials come from process environment, never dart-defines or fixture files.
void main() {
  testWidgets('live QA tickets exact money, stock bounds and checkout draft',
      (tester) async {
    expect(['http://127.0.0.1:8080', 'http://localhost:8080'],
        contains(EnvConfig.apiBaseUrl));
    final password = Platform.environment['EVENTHUB_TEST_PASSWORD'] ?? '';
    expect(password.isNotEmpty, isTrue,
        reason: 'Provide QA CUSTOMER password through process environment');
    late ApiClient client;
    late ProviderContainer c;
    var disposed = false;
    final requests = <String>[];
    var loginHttpOnly = false;
    var booking200 = 0;
    Future<T?> real<T>(Future<T> Function() action) => tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(action, _RealSockets()));
    await real(() async {
      client = ApiClient(
          baseUrl: EnvConfig.apiBaseUrl, secureStorage: MemorySecureBackend());
      addTearDown(client.close);
      client.dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
        requests.add('${o.method} ${o.path}');
        if (o.method != 'GET' &&
            !(o.method == 'POST' && o.path == '/api/auth/login')) {
          h.reject(DioException(
              requestOptions: o,
              error: StateError('QA verification forbids this mutation')));
          return;
        }
        h.next(o);
      }, onResponse: (r, h) {
        if (r.requestOptions.path == '/api/auth/login') {
          loginHttpOnly = ['access_token=', 'refresh_token='].every((name) =>
              (r.headers['set-cookie'] ?? []).any((v) =>
                  v.startsWith(name) && v.toLowerCase().contains('httponly')));
        }
        if (r.requestOptions.path == '/api/bookings/events/1/ticket-types' &&
            r.statusCode == 200) {
          booking200++;
        }
        h.next(r);
      }));
      c = ProviderContainer(
          overrides: [apiClientProvider.overrideWithValue(client)]);
      addTearDown(() {
        if (!disposed) c.dispose();
      });
      expect(
          await c.read(authControllerProvider.notifier).login(
              email: 'task011.qa.customer@example.test', password: password),
          isTrue);
      expect(c.read(authControllerProvider).user?.role, UserRole.customer);
      expect(loginHttpOnly, isTrue);
      final public =
          await client.request<Map<String, dynamic>>('/api/public/events/1');
      expect(public.statusCode, 200);
      expect(public.data?['status'], 'APPROVED');
      final tickets = await c.read(bookingRepositoryProvider).getTicketTypes(1);
      expect(tickets.map((t) => t.id).toList(), [1, 2]);
      expect(tickets[0].price.minorUnits, BigInt.from(12500025));
      expect(tickets[0].remainingQuantity, 10);
      expect(tickets[0].bookable, isTrue);
      expect(tickets[0].availableAt(DateTime.now().toUtc()), isTrue);
      expect(tickets[1].price.minorUnits, BigInt.from(5000000));
      expect(tickets[1].remainingQuantity, 1);
      expect(tickets[1].bookable, isFalse);
      expect(tickets[1].saleStartTime, tickets[1].saleEndTime);
      expect(tickets[1].availableAt(DateTime.now().toUtc()), isFalse);
      await c.read(ticketSelectionControllerProvider.notifier).openEvent(1);
      await c.read(eventDetailControllerProvider(1).future);
      c.read(appRouterProvider).go('/customer/events/1/select-tickets');
      await tester.pumpWidget(
          UncontrolledProviderScope(container: c, child: const EventHubApp()));
    });
    await tester.pumpAndSettle();
    final continueFinder = find.widgetWithText(AppButton, 'Tiếp tục');
    expect(tester.widget<AppButton>(continueFinder).onPressed, isNull);
    final tickets = c.read(ticketSelectionControllerProvider).tickets;
    final disabled = find
        .byWidgetPredicate((w) => w is TicketTypeItemCard && w.ticket.id == 2);
    await tester.scrollUntilVisible(disabled, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text(tickets[1].name), findsOneWidget);
    expect(tester.widget<TicketTypeItemCard>(disabled).onIncrease, isNull);
    final increase = find.byTooltip('Tăng ${tickets[0].name}');
    await tester.scrollUntilVisible(increase, -200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      await tester.tap(increase);
      await tester.pump();
    }
    var state = c.read(ticketSelectionControllerProvider);
    expect(state.quantities, {1: 10});
    expect(state.total.minorUnits, BigInt.from(125000250));
    expect(find.text('Tạm tính (10 vé): ${formatVnd(state.total)}'),
        findsOneWidget);
    final available = find
        .byWidgetPredicate((w) => w is TicketTypeItemCard && w.ticket.id == 1);
    expect(tester.widget<TicketTypeItemCard>(available).onIncrease, isNull);
    await tester.tap(increase);
    await tester.pump();
    expect(c.read(ticketSelectionControllerProvider).count, 10);
    await tester.tap(find.byTooltip('Giảm ${tickets[0].name}'));
    await tester.pump();
    state = c.read(ticketSelectionControllerProvider);
    expect(state.count, 9);
    expect(state.total.minorUnits, BigInt.from(112500225));
    expect(find.text('Tạm tính (9 vé): ${formatVnd(state.total)}'),
        findsOneWidget);
    final before = booking200;
    // Execute the rendered CTA callback in the real-I/O zone. Quantity/back
    // gestures above/below use tester.tap; no controller substitution is used.
    await real(() async {
      final ready = Completer<void>();
      final sub = c.listen(ticketSelectionControllerProvider, (_, next) {
        if (next.draft != null && !ready.isCompleted) ready.complete();
      });
      try {
        tester.widget<AppButton>(continueFinder).onPressed!();
        await ready.future.timeout(const Duration(seconds: 20));
      } finally {
        sub.close();
      }
    });
    await tester.pumpAndSettle();
    expect(booking200, before + 1);
    expect(find.text('Xác nhận đặt vé'), findsOneWidget);
    final draft = c.read(ticketSelectionControllerProvider).draft!;
    expect(draft.eventId, 1);
    expect(draft.ownerId, c.read(authControllerProvider).user!.id);
    expect(draft.items.single.ticketTypeId, 1);
    expect(draft.items.single.quantity, 9);
    expect(draft.estimatedTotal.minorUnits, BigInt.from(112500225));
    expect(
        c
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        '/customer/checkout/draft/1');
    await tester.tap(find.text('Quay lại chọn vé'));
    await tester.pumpAndSettle();
    expect(c.read(ticketSelectionControllerProvider).quantities, {1: 9});
    await real(() async {
      final after = await c.read(bookingRepositoryProvider).getTicketTypes(1);
      expect(after.map((t) => t.remainingQuantity).toList(), [10, 1]);
      expect(after.map((t) => t.bookable).toList(), [true, false]);
    });
    expect(requests.where((r) => r.startsWith('POST ')).toList(),
        ['POST /api/auth/login']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    disposed = true;
    debugPrint(
        'TASK011 QA PASS: live HTTP200, exact prices/stock, zero-window disabled, UI quantity10 cap, quantity9 draft/back, inventory unchanged; only POST was login. Host renderer, not native device.');
  },
      skip: !const bool.fromEnvironment('RUN_BACKEND_TICKET_SELECTION_QA'),
      timeout: const Timeout(Duration(seconds: 90)));
}

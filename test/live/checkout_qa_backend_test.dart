import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/config/env_config.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/checkout_controller.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/ticket_selection_controller.dart';
import 'package:eventhub_mobile/features/booking/presentation/widgets/countdown_timer_widget.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/event_detail_controller.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _RealSockets extends HttpOverrides {}

// ONE explicitly authorized mutation, disabled in ordinary test runs. A durable
// attempt marker is written before transport and NEVER removed by this test.
// A failed/uncertain run must be reconciled read-only, not rerun to create again.
void main() {
  testWidgets('one authorized QA booking through real Flutter checkout',
      (tester) async {
    expect(EnvConfig.apiBaseUrl, 'http://127.0.0.1:8080');
    expect(Platform.environment['EVENTHUB_AUTHORIZE_ONE_QA_BOOKING'],
        'eventhub_fresh_test:event1:ticket1:quantity1');
    final password = Platform.environment['EVENTHUB_TEST_PASSWORD'] ?? '';
    expect(password.isNotEmpty, isTrue);
    final marker = File(
        '${Directory.systemTemp.path}/eventhub-task012-one-booking-attempt.json');
    expect(marker.existsSync(), isFalse,
        reason:
            'Prior attempt exists: reconcile read-only; do not repeat POST');
    late ApiClient client;
    late ProviderContainer c;
    var disposed = false;
    var attempts = 0;
    var createStatus = 0;
    var httpOnly = false;
    var hasAuthCookie = false;
    final requests = <String>[];
    final evidence = <String, Object?>{};
    Future<T?> real<T>(Future<T> Function() action) => tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(action, _RealSockets()));
    Future<void> waitCheckout() async {
      if (!c.read(checkoutControllerProvider).loading) return;
      final done = Completer<void>();
      final sub = c.listen(checkoutControllerProvider, (_, next) {
        if (!next.loading && !done.isCompleted) done.complete();
      });
      try {
        await done.future.timeout(const Duration(seconds: 20));
      } finally {
        sub.close();
      }
    }

    await real(() async {
      client = ApiClient(
          baseUrl: EnvConfig.apiBaseUrl, secureStorage: MemorySecureBackend());
      addTearDown(client.close);
      client.dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
        requests.add('${o.method} ${o.path}');
        if (o.method == 'GET' ||
            (o.method == 'POST' && o.path == '/api/auth/login')) {
          h.next(o);
          return;
        }
        if (o.method == 'POST' &&
            o.path == '/api/bookings' &&
            attempts == 0 &&
            !marker.existsSync() &&
            jsonEncode(o.data) ==
                jsonEncode({
                  'eventId': 1,
                  'items': [
                    {'ticketTypeId': 1, 'quantity': 1}
                  ]
                }) &&
            o.headers['X-CSRF-Protection'] == '1' &&
            (o.headers['cookie']?.toString() ?? '').contains('access_token=')) {
          hasAuthCookie = true;
          // Persist before sending. Never store request headers or credentials.
          marker.writeAsStringSync(
              jsonEncode({
                'attemptedAtUtc': DateTime.now().toUtc().toIso8601String(),
                'eventId': 1,
                'ticketTypeId': 1,
                'quantity': 1,
                'outcome': 'UNKNOWN_UNTIL_RECONCILED'
              }),
              flush: true);
          attempts++;
          h.next(o);
          return;
        }
        h.reject(DioException(
            requestOptions: o,
            error:
                StateError('Mutation outside single-booking authorization')));
      }, onResponse: (r, h) {
        if (r.requestOptions.path == '/api/auth/login') {
          httpOnly = ['access_token=', 'refresh_token='].every((name) =>
              (r.headers['set-cookie'] ?? []).any((v) =>
                  v.startsWith(name) && v.toLowerCase().contains('httponly')));
        }
        if (r.requestOptions.method == 'POST' &&
            r.requestOptions.path == '/api/bookings') {
          createStatus = r.statusCode ?? 0;
          final data = r.data as Map<String, dynamic>;
          // Whitelisted nonsecret response evidence survives later UI failures.
          evidence.addAll({
            'httpStatus': createStatus,
            'bookingId': data['id'],
            'status': data['status'],
            'currency': data['currency'],
            'totalAmount': moneyFromJson(data['totalAmount']).toDecimalString(),
            'createdAt': data['createdAt'],
            'expiredAt': data['expiredAt'],
            'paymentConfirmationDeadline': data['paymentConfirmationDeadline'],
            'paymentCount': (data['payments'] as List).length,
          });
          File('${marker.path}.response.json')
              .writeAsStringSync(jsonEncode(evidence), flush: true);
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
      expect(httpOnly, isTrue);
      final public =
          await client.request<Map<String, dynamic>>('/api/public/events/1');
      expect(public.statusCode, 200);
      expect(public.data?['status'], 'APPROVED');
      final repo = c.read(bookingRepositoryProvider);
      expect((await repo.getHistory()).items, isEmpty);
      final tickets = await repo.getTicketTypes(1);
      expect(tickets.map((t) => t.id).toList(), [1, 2]);
      expect(tickets[0].price.minorUnits, BigInt.from(12500025));
      expect(tickets[0].remainingQuantity, 10);
      expect(tickets[0].availableAt(DateTime.now().toUtc()), isTrue);
      expect(tickets[1].remainingQuantity, 1);
      expect(tickets[1].bookable, isFalse);
      expect(tickets[1].saleStartTime, tickets[1].saleEndTime);
      await c.read(ticketSelectionControllerProvider.notifier).openEvent(1);
      await c.read(eventDetailControllerProvider(1).future);
      c.read(appRouterProvider).go('/customer/events/1/select-tickets');
      await tester.pumpWidget(
          UncontrolledProviderScope(container: c, child: const EventHubApp()));
    });
    await tester.pumpAndSettle();
    final ticket = c.read(ticketSelectionControllerProvider).tickets.first;
    await tester.tap(find.byTooltip('Tăng ${ticket.name}'));
    await tester.pump();
    expect(c.read(ticketSelectionControllerProvider).quantities, {1: 1});
    await real(() async {
      final ready = Completer<void>();
      final sub = c.listen(ticketSelectionControllerProvider, (_, next) {
        if (next.draft != null && !ready.isCompleted) ready.complete();
      });
      try {
        tester
            .widget<AppButton>(find.widgetWithText(AppButton, 'Tiếp tục'))
            .onPressed!();
        await ready.future.timeout(const Duration(seconds: 20));
      } finally {
        sub.close();
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('Xác nhận đặt vé'), findsOneWidget);
    expect(attempts, 0);
    expect(marker.existsSync(), isFalse);
    await real(() async {
      expect((await c.read(bookingRepositoryProvider).getHistory()).items,
          isEmpty);
      final done = Completer<void>();
      final sub = c.listen(checkoutControllerProvider, (_, next) {
        if (!next.submitting &&
            next.phase != CheckoutPhase.idle &&
            !done.isCompleted) {
          done.complete();
        }
      });
      try {
        final confirm = tester
            .widget<AppButton>(
                find.widgetWithText(AppButton, 'Xác nhận tạo đơn'))
            .onPressed!;
        confirm();
        // Same rendered callback twice: production controller must suppress it.
        confirm();
        await done.future.timeout(const Duration(seconds: 25));
      } finally {
        sub.close();
      }
      expect(attempts, 1);
      expect(createStatus, 201);
      expect(hasAuthCookie, isTrue);
      expect(c.read(checkoutControllerProvider).phase, CheckoutPhase.created);
      // Route change opens authoritative GET; keep it in the real-I/O zone.
      await tester.pump();
      await tester.pump();
      await waitCheckout();
    });
    await tester.pumpAndSettle();
    final b = c.read(checkoutControllerProvider).booking!;
    expect(b.id, evidence['bookingId']);
    expect(b.status, BookingStatus.pending);
    expect(b.eventId, 1);
    expect(b.total.minorUnits, BigInt.from(12500025));
    expect(b.items.single.ticketTypeId, 1);
    expect(b.items.single.quantity, 1);
    expect(b.items.single.unitPrice.minorUnits, BigInt.from(12500025));
    expect(b.items.single.subtotal, b.total);
    expect(b.confirmationDeadline, isNull);
    expect(b.expiredAt.isAfter(DateTime.now().toUtc()), isTrue);
    expect(b.expiredAt.difference(b.createdAt).inSeconds,
        inInclusiveRange(298, 300));
    expect(evidence['currency'], 'VND');
    expect(evidence['paymentCount'], 0);
    expect(c.read(ticketSelectionControllerProvider).draft, isNull);
    final router = c.read(appRouterProvider);
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/customer/checkout/${b.id}');
    await tester.scrollUntilVisible(find.byType(CountdownTimerWidget), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    final countdown =
        tester.widget<CountdownTimerWidget>(find.byType(CountdownTimerWidget));
    expect(countdown.deadline, b.expiredAt);
    expect(countdown.reached, isFalse);
    expect(countdown.deadline.difference(countdown.now).inSeconds,
        inInclusiveRange(1, 300));
    await real(() async {
      final repo = c.read(bookingRepositoryProvider);
      expect((await repo.getHistory()).items.map((b) => b.id).toList(), [b.id]);
      final after = await repo.getTicketTypes(1);
      expect(after.map((t) => t.remainingQuantity).toList(), [9, 1]);
    });
    final payment = find.widgetWithText(AppButton, 'Tiếp tục với VNPAY');
    await tester.scrollUntilVisible(payment, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(payment);
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/customer/payment/vnpay-webview');
    expect(find.textContaining('Đơn hàng #${b.id} — Chưa xác minh thanh toán.'),
        findsOneWidget);
    expect(requests.where((r) => r.startsWith('POST ')).toList(),
        ['POST /api/auth/login', 'POST /api/bookings']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    disposed = true;
    debugPrint(
        'TASK012 LIVE PASS ${jsonEncode(evidence)}; one POST, UI confirmation/double-submit guard, real cookie/CSRF/repository/controller, stock9/1, payment placeholder only. Host renderer, not native device.');
  },
      skip: !const bool.fromEnvironment('RUN_ONE_QA_BOOKING'),
      timeout: const Timeout(Duration(seconds: 120)));
}

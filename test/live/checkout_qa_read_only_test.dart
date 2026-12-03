import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/checkout_controller.dart';
import 'package:eventhub_mobile/features/booking/presentation/widgets/countdown_timer_widget.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _RealSockets extends HttpOverrides {}

void main() {
  testWidgets('existing QA booking read-only checkout and navigation',
      (tester) async {
    final password = Platform.environment['EVENTHUB_TEST_PASSWORD'] ?? '';
    expect(password.isNotEmpty, isTrue);
    late ApiClient client;
    late ProviderContainer c;
    var disposed = false;
    final requests = <String>[];
    Future<T?> real<T>(Future<T> Function() f) => tester
        .runAsync(() => HttpOverrides.runWithHttpOverrides(f, _RealSockets()));
    await real(() async {
      client = ApiClient(
          baseUrl: 'http://127.0.0.1:8080',
          secureStorage: MemorySecureBackend());
      addTearDown(client.close);
      client.dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
        requests.add('${o.method} ${o.path}');
        if (o.method == 'GET' ||
            (o.method == 'POST' && o.path == '/api/auth/login')) {
          h.next(o);
        } else {
          h.reject(DioException(
              requestOptions: o,
              error: StateError('Read-only reconciliation forbids mutation')));
        }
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
      c.read(appRouterProvider).go('/customer/checkout/1');
      await tester.pumpWidget(
          UncontrolledProviderScope(container: c, child: const EventHubApp()));
      await tester.pump();
      final done = Completer<void>();
      final sub = c.listen(checkoutControllerProvider, (_, next) {
        if (!next.loading && !done.isCompleted) done.complete();
      });
      try {
        if (c.read(checkoutControllerProvider).loading) {
          await done.future.timeout(const Duration(seconds: 20));
        }
      } finally {
        sub.close();
      }
    });
    await tester.pumpAndSettle();
    final state = c.read(checkoutControllerProvider);
    expect(state.error, isNull);
    final b = state.booking!;
    expect(b.id, 1);
    expect(b.eventId, 1);
    expect(b.total.minorUnits, BigInt.from(12500025));
    expect(b.items.single.ticketTypeId, 1);
    expect(b.items.single.quantity, 1);
    expect(b.items.single.unitPrice.minorUnits, BigInt.from(12500025));
    expect(b.items.single.subtotal, b.total);
    expect(b.confirmationDeadline, isNull);
    expect(b.expiredAt.difference(b.createdAt).inSeconds,
        inInclusiveRange(298, 300));
    expect(find.text('Đơn hàng #1'), findsOneWidget);
    final payment = find.widgetWithText(AppButton, 'Tiếp tục với VNPAY');
    if (b.status == BookingStatus.pending) {
      await tester.scrollUntilVisible(find.byType(CountdownTimerWidget), 200,
          scrollable: find.byType(Scrollable).first);
      final timer = tester
          .widget<CountdownTimerWidget>(find.byType(CountdownTimerWidget));
      expect(timer.deadline, b.expiredAt);
      expect(timer.reached, isFalse);
      await tester.scrollUntilVisible(payment, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(payment);
      await tester.pumpAndSettle();
      expect(
          c
              .read(appRouterProvider)
              .routerDelegate
              .currentConfiguration
              .last
              .matchedLocation,
          '/customer/payment/vnpay-webview');
      expect(find.textContaining('Đơn hàng #1 — Chưa xác minh thanh toán.'),
          findsOneWidget);
      debugPrint(
          'LIVE PENDING countdown and payment placeholder navigation PASS, bookingId=1');
    } else {
      expect(b.status, BookingStatus.expired);
      expect(find.text('Máy chủ xác nhận đơn hết hạn'), findsOneWidget);
      expect(payment, findsNothing);
      debugPrint(
          'LIVE server EXPIRED rendering PASS; pending navigation NOT exercised in this read-only run');
    }
    await real(() async {
      final repo = c.read(bookingRepositoryProvider);
      expect((await repo.getHistory()).items.map((b) => b.id).toList(), [1]);
      expect(
          (await repo.getTicketTypes(1))
              .map((t) => t.remainingQuantity)
              .toList(),
          [9, 1]);
    });
    expect(requests.where((r) => r.startsWith('POST ')).toList(),
        ['POST /api/auth/login']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    disposed = true;
    debugPrint(
        'TASK012 READ-ONLY PASS: actual API/repository/controller/screen, exact total/items, existing booking1 only, inventory9/1, no booking/payment POST. Host renderer only.');
  },
      skip: !const bool.fromEnvironment('RUN_QA_BOOKING_READ_ONLY'),
      timeout: const Timeout(Duration(seconds: 60)));
}

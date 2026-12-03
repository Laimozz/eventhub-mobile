import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/ticket_selection_controller.dart';
import 'package:eventhub_mobile/features/payment/data/payment_attempt_store.dart';
import 'package:eventhub_mobile/features/payment/domain/models/payment_attempt.dart';
import 'package:eventhub_mobile/features/payment/presentation/controllers/vnpay_payment_controller.dart';
import 'package:eventhub_mobile/features/payment/presentation/screens/vnpay_webview_screen.dart';
import '../../support/booking_fixtures.dart';
import '../../support/checkout_fixtures.dart';
import '../../support/payment_fixtures.dart';
import '../../support/event_fixtures.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import '../../unit/router/app_router_test.dart' show TestAuth;
import '../../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

void main() {
  late FixtureBookingRepository bookings;
  late FixturePaymentRepository payments;
  late PaymentAttemptStore store;
  PaymentWebViewRequest? web;
  setUp(() {
    bookings = FixtureBookingRepository()
      ..detail = (_) async => bookingDetail();
    payments = FixturePaymentRepository();
    store = PaymentAttemptStore(
        MemorySecureBackend(), 'http://localhost:8080', 'test');
    web = null;
  });
  Future<ProviderContainer> mount(WidgetTester tester,
      {bool supported = true}) async {
    store = PaymentAttemptStore(
        MemorySecureBackend(), 'http://localhost:8080', 'test');
    await tester.pumpWidget(ProviderScope(overrides: [
      bookingRepositoryProvider.overrideWithValue(bookings),
      eventRepositoryProvider.overrideWithValue(FixtureEventRepository()),
      paymentRepositoryProvider.overrideWithValue(payments),
      paymentAttemptStoreProvider.overrideWithValue(store),
      paymentWebViewSupportedProvider.overrideWithValue(supported),
      bookingClockProvider.overrideWithValue(() => bookingNow),
      authControllerProvider.overrideWith(() => TestAuth(
          const AuthState.authenticated(User(id: 1, role: UserRole.customer)))),
      paymentWebViewBuilderProvider.overrideWithValue((request) {
        web = request;
        return const Text('Mock native WebView');
      }),
    ], child: const EventHubApp()));
    final c =
        ProviderScope.containerOf(tester.element(find.byType(EventHubApp)));
    c
        .read(appRouterProvider)
        .go('/customer/payment/vnpay-webview?bookingId=73');
    await tester.pumpAndSettle();
    return c;
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  Future<void> start(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(AppButton, 'Mở cổng VNPAY'));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'entry preflight, explicit launch, progress, return remains unverified',
      (tester) async {
    final c = await mount(tester);
    expect(payments.calls, 0);
    expect(bookings.detailCalls, 1);
    await start(tester);
    expect(payments.calls, 1);
    expect(bookings.detailCalls, 2);
    expect(find.text('Mock native WebView'), findsOneWidget);
    expect(web!.url, contains('https://sandbox.vnpayment.vn/'));
    web!.progress(50);
    await tester.pump();
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator))
            .value,
        .5);
    web!.progress(100);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(
        web!.navigate(
            'http://localhost:5173/customer/payment-result?vnp_TxnRef=qa-txn&x=a+b%2Bc'),
        isFalse);
    await tester.pumpAndSettle();
    expect(find.text('Mock native WebView'), findsNothing);
    expect(c.read(vnpayPaymentControllerProvider).handoff?.rawQuery,
        'vnp_TxnRef=qa-txn&x=a+b%2Bc');
    // TASK-014 rejects this unsigned fixture; a redirect still cannot grant PAID.
    expect(find.textContaining('Chưa xác minh được phản hồi'), findsWidgets);
    expect(find.text('Đặt vé thành công!'), findsNothing);
    expect(payments.calls, 1);
    await finish(tester);
  });
  testWidgets('double taps while initiation pending do not duplicate',
      (tester) async {
    final gate = Completer<PaymentAttempt>();
    payments.respond = (_) => gate.future;
    await mount(tester);
    final button = tester
        .widget<AppButton>(find.widgetWithText(AppButton, 'Mở cổng VNPAY'));
    button.onPressed!();
    button.onPressed!();
    await tester.pump();
    expect(payments.calls, 1);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    gate.complete(PaymentAttempt.fromJson(paymentJson()));
    await tester.pumpAndSettle();
    expect(payments.calls, 1);
    await finish(tester);
  });
  testWidgets('WebView failure offers GET recheck, not another payment',
      (tester) async {
    await mount(tester);
    await start(tester);
    web!.failed();
    await tester.pumpAndSettle();
    expect(find.text('Mock native WebView'), findsNothing);
    expect(find.textContaining('Không thể tải trang'), findsOneWidget);
    await tester.tap(find.widgetWithText(AppButton, 'Kiểm tra đơn hiện có'));
    await tester.pumpAndSettle();
    expect(payments.calls, 1);
    expect(find.widgetWithText(AppButton, 'Mở cổng VNPAY'), findsNothing);
    await finish(tester);
  });
  testWidgets('Android back prompts; close preserves booking and journal',
      (tester) async {
    final c = await mount(tester);
    await start(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Đóng cửa sổ thanh toán?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Đóng cửa sổ'));
    await tester.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/customer/checkout/73');
    expect((await store.read())?['bookingId'], 73);
    expect(payments.calls, 1);
    await finish(tester);
  });
  testWidgets(
      'background/resume destroys WebView and rechecks without initiation',
      (tester) async {
    final c = await mount(tester);
    await start(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    // Paused apps do not render frames; assert state now and the view on resume.
    expect(
        c.read(vnpayPaymentControllerProvider).phase, PaymentPhase.interrupted);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Mock native WebView'), findsNothing);
    expect(
        c.read(vnpayPaymentControllerProvider).phase, PaymentPhase.interrupted);
    expect(payments.calls, 1);
    await finish(tester);
  });
  testWidgets('logout removes WebView, raw return and persisted metadata',
      (tester) async {
    final c = await mount(tester);
    await start(tester);
    c.read(sessionInvalidatedEventProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(find.text('Mock native WebView'), findsNothing);
    expect(c.read(vnpayPaymentControllerProvider).bookingId, isNull);
    expect(await store.read(), isNull);
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/login');
    await finish(tester);
  });
  testWidgets('unsupported platform cannot initiate payment', (tester) async {
    await mount(tester, supported: false);
    expect(
        tester
            .widget<AppButton>(find.widgetWithText(AppButton, 'Mở cổng VNPAY'))
            .onPressed,
        isNull);
    expect(payments.calls, 0);
    await finish(tester);
  });
}

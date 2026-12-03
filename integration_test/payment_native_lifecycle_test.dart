import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/storage/cookie_storage.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/ticket_selection_controller.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/payment/data/payment_attempt_store.dart';
import 'package:eventhub_mobile/features/payment/domain/models/payment_attempt.dart';
import 'package:eventhub_mobile/features/payment/presentation/controllers/vnpay_payment_controller.dart';
import 'package:eventhub_mobile/features/payment/presentation/controllers/payment_polling_controller.dart';
import 'package:eventhub_mobile/features/payment/data/payment_result_repository.dart';
import 'package:eventhub_mobile/features/payment/presentation/screens/vnpay_webview_screen.dart';
import '../test/support/booking_fixtures.dart';
import '../test/support/checkout_fixtures.dart';
import '../test/support/event_fixtures.dart';
import '../test/support/payment_fixtures.dart';
import '../test/support/payment_result_fixtures.dart';
import '../test/unit/router/app_router_test.dart' show TestAuth;

// Real Android WebView and secure storage, real payment screen/controller/router.
// Auth identity, clock, repositories and page content are fixtures.
// No backend/gateway calls. The production adapter is also exercised separately.
// OS lifecycle test: after TASK013_QA_WAIT_ANDROID_HOME, send adb KEYCODE_HOME;
// after TASK013_QA_BACKGROUND_CONFIRMED, adb am start -W -n
// com.eventhub.eventhub_mobile/.MainActivity. Coordinate by markers, not delays.
class _PageProbe {
  final loaded = Completer<void>();
  final failed = Completer<void>();
  final disposed = Completer<void>();
  final progress = <int>[];
  late WebViewController web;
  bool errorProbe = false;
}

class _LocalNativePage extends StatefulWidget {
  const _LocalNativePage(this.request, this.probe);
  final PaymentWebViewRequest request;
  final _PageProbe probe;
  @override
  State<_LocalNativePage> createState() => _LocalNativePageState();
}

class _LocalNativePageState extends State<_LocalNativePage> {
  WebViewController? web;
  @override
  void initState() {
    super.initState();
    unawaited(initialize());
  }

  Future<void> initialize() async {
    final controller = WebViewController();
    widget.probe.web = controller;
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(NavigationDelegate(
      onProgress: (value) {
        if (!mounted) return;
        widget.probe.progress.add(value);
        widget.request.progress(value);
      },
      onPageFinished: (_) {
        if (mounted && !widget.probe.loaded.isCompleted) {
          widget.probe.loaded.complete();
        }
      },
      onNavigationRequest: (request) {
        if (!mounted) return NavigationDecision.prevent;
        // Fixture-only local page and deliberately unreachable loopback error.
        // Production allowlist is unchanged; never admit any other URL here.
        if (request.url.startsWith('data:') ||
            request.url == 'about:blank' ||
            (widget.probe.errorProbe &&
                request.url == 'https://127.0.0.1:1/qa-error')) {
          return NavigationDecision.navigate;
        }
        return widget.request.navigate(request.url)
            ? NavigationDecision.navigate
            : NavigationDecision.prevent;
      },
      onWebResourceError: (error) {
        if (!mounted || error.isForMainFrame == false) return;
        widget.request.failed();
        if (!widget.probe.failed.isCompleted) widget.probe.failed.complete();
      },
    ));
    if (!mounted) return;
    setState(() => web = controller);
    await controller.loadHtmlString(
        '<html><body><h1>EventHub LOCAL QA ONLY</h1><a id="return" href="http://localhost:5173/customer/payment-result?vnp_TxnRef=qa-txn&amp;x=a+b%2Bc&amp;x=2">Return fixture</a></body></html>');
  }

  @override
  void dispose() {
    if (!widget.probe.disposed.isCompleted) widget.probe.disposed.complete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      web == null ? const SizedBox() : WebViewWidget(controller: web!);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late PaymentAttemptStore store;
  late FixturePaymentRepository payments;
  late FixtureResultRepository results;
  late _PageProbe probe;
  Future<ProviderContainer> mount(WidgetTester tester) async {
    store = PaymentAttemptStore(const PlatformCookieBackend(),
        'https://native-qa.invalid', 'task013-native-fixture');
    await store.clear(); // Only this disposable fixture's journal namespace.
    payments = FixturePaymentRepository();
    results = FixtureResultRepository();
    probe = _PageProbe();
    await tester.pumpWidget(ProviderScope(overrides: [
      bookingRepositoryProvider.overrideWithValue(
          FixtureBookingRepository()..detail = (_) async => bookingDetail()),
      eventRepositoryProvider.overrideWithValue(FixtureEventRepository()),
      bookingClockProvider.overrideWithValue(() => bookingNow),
      paymentRepositoryProvider.overrideWithValue(payments),
      paymentResultRepositoryProvider.overrideWithValue(results),
      paymentAttemptStoreProvider.overrideWithValue(store),
      authControllerProvider.overrideWith(() => TestAuth(
          const AuthState.authenticated(User(id: 1, role: UserRole.customer)))),
      paymentWebViewBuilderProvider
          .overrideWithValue((request) => _LocalNativePage(request, probe)),
    ], child: const EventHubApp()));
    final c =
        ProviderScope.containerOf(tester.element(find.byType(EventHubApp)));
    c
        .read(appRouterProvider)
        .go('/customer/payment/vnpay-webview?bookingId=73');
    await tester.pumpAndSettle();
    expect(payments.calls, 0);
    await tester.tap(find.widgetWithText(AppButton, 'Mở cổng VNPAY'));
    await tester.pumpAndSettle();
    await probe.loaded.future.timeout(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.byType(WebViewWidget), findsOneWidget);
    expect(payments.calls, 1);
    expect(probe.progress, contains(100));
    expect(c.read(vnpayPaymentControllerProvider).progress, 100);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect((await store.read())?['paymentId'], 9);
    return c;
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await store.clear();
  }

  testWidgets(
      'production native adapter loads local HTML and intercepts return',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final returned = Completer<String>();
    final loaded = Completer<void>();
    final failures = <bool>[];
    final policy = PaymentNavigationPolicy();
    final localUrl = Uri.dataFromString(
      '<html><body onload="window.location.href=\'http://localhost:5173/customer/payment-result?vnp_TxnRef=qa-txn&amp;x=a+b%2Bc\'">LOCAL QA ONLY</body></html>',
      mimeType: 'text/html',
    ).toString();
    // Exercise the unmodified production adapter (including cookie clearing,
    // native controller, loadRequest and delegate). Only local content is used.
    final builder = container.read(paymentWebViewBuilderProvider);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: builder(
      PaymentWebViewRequest(localUrl, (url) {
        if (policy.isReturn(url)) {
          if (!returned.isCompleted) returned.complete(url);
          return false;
        }
        return url == localUrl || url == 'about:blank';
      }, (value) {
        if (value == 100 && !loaded.isCompleted) loaded.complete();
      }, () => failures.add(true)),
    ))));
    final raw = await returned.future.timeout(const Duration(seconds: 30));
    await loaded.future.timeout(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(policy.returnQuery(raw, 'qa-txn'), 'vnp_TxnRef=qa-txn&x=a+b%2Bc');
    expect(failures, isEmpty);
    expect(find.byType(WebViewWidget), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets(
      'native local return reaches real payment handoff, never marks PAID',
      (tester) async {
    final c = await mount(tester);
    final returned = Completer<void>();
    final sub = c.listen(vnpayPaymentControllerProvider, (_, next) {
      if (next.handoff != null && !returned.isCompleted) returned.complete();
    });
    await probe.web.runJavaScript('document.getElementById("return").click()');
    await returned.future.timeout(const Duration(seconds: 15));
    sub.close();
    await tester.pumpAndSettle();
    final s = c.read(vnpayPaymentControllerProvider);
    expect(s.handoff?.rawQuery, 'vnp_TxnRef=qa-txn&x=a+b%2Bc&x=2');
    expect(s.booking?.status, BookingStatus.pending);
    expect(s.phase, PaymentPhase.returned);
    expect(find.byType(WebViewWidget), findsNothing);
    expect(probe.disposed.isCompleted, isTrue);
    expect(payments.calls, 1);
    await finish(tester);
  });
  testWidgets(
      'native return routes to result; only mocked authoritative GET grants PAID',
      (tester) async {
    final c = await mount(tester);
    final requested = Completer<void>();
    final booking = Completer<BookingDetail>();
    results.verifyResponse =
        (_) async => VerifiedPaymentReturn.fromJson(verifiedJson());
    results.respond = (_) {
      if (!requested.isCompleted) requested.complete();
      return booking.future;
    };
    await probe.web.runJavaScript(
        'document.getElementById("return").href="http://localhost:5173/customer/payment-result?$signedFixtureQuery"; document.getElementById("return").click()');
    // Native callbacks schedule the result route; render it before awaiting GET.
    final handoff = Completer<void>();
    final sub = c.listen(vnpayPaymentControllerProvider, (_, next) {
      if (next.handoff != null && !handoff.isCompleted) handoff.complete();
    }, fireImmediately: true);
    await handoff.future.timeout(const Duration(seconds: 15));
    await tester.pump();
    await tester.pump();
    await requested.future.timeout(const Duration(seconds: 15));
    sub.close();
    expect(results.queries.single, signedFixtureQuery);
    expect(c.read(vnpayPaymentControllerProvider).handoff, isNull);
    expect(find.text('Đặt vé thành công!'), findsNothing);
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/customer/payment/result');
    booking.complete(bookingDetail(status: 'PAID'));
    await tester.pumpAndSettle();
    expect(find.text('Đặt vé thành công!'), findsWidgets);
    expect(c.read(paymentPollingControllerProvider(73)).phase,
        PaymentResultPhase.paid);
    expect(await store.read(), isNull);
    expect(payments.calls, 1);
    expect(results.verifications, 1);
    expect(results.gets, 1);
    expect(find.byType(WebViewWidget), findsNothing);
    await finish(tester);
  });
  testWidgets('native load error reaches error UI and GET-only recovery',
      (tester) async {
    final c = await mount(tester);
    probe.errorProbe = true;
    await probe.web.loadRequest(Uri.parse('https://127.0.0.1:1/qa-error'));
    await probe.failed.future.timeout(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(
        c.read(vnpayPaymentControllerProvider).phase, PaymentPhase.interrupted);
    expect(find.textContaining('Không thể tải trang'), findsOneWidget);
    expect(find.byType(WebViewWidget), findsNothing);
    await tester.tap(find.widgetWithText(AppButton, 'Kiểm tra đơn hiện có'));
    await tester.pumpAndSettle();
    expect(payments.calls, 1);
    expect(c.read(vnpayPaymentControllerProvider).attempt, isNull);
    await finish(tester);
  });
  testWidgets('native screen back closes window, retains secure identifiers',
      (tester) async {
    final c = await mount(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Đóng cửa sổ thanh toán?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Đóng cửa sổ'));
    await tester.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/customer/checkout/73');
    expect(probe.disposed.isCompleted, isTrue);
    expect((await store.read())?['bookingId'], 73);
    expect(payments.calls, 1);
    await finish(tester);
  });
  testWidgets(
      'native WebView removed on session invalidation and journal erased',
      (tester) async {
    final c = await mount(tester);
    c.read(sessionInvalidatedEventProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/login');
    expect(find.byType(WebViewWidget), findsNothing);
    expect(probe.disposed.isCompleted, isTrue);
    expect(await store.read(), isNull);
    expect(payments.calls, 1);
    await finish(tester);
  });
  testWidgets('actual Android Home and resume retain attempt without reopening',
      (tester) async {
    final c = await mount(tester);
    final interrupted = Completer<void>();
    final resumed = Completer<void>();
    final sub = c.listen(vnpayPaymentControllerProvider, (_, next) {
      if (next.phase == PaymentPhase.interrupted && !interrupted.isCompleted) {
        interrupted.complete();
        debugPrint('TASK013_QA_BACKGROUND_CONFIRMED');
      } else if (interrupted.isCompleted &&
          next.phase == PaymentPhase.checking &&
          !resumed.isCompleted) {
        resumed.complete();
      }
    });
    debugPrint('TASK013_QA_WAIT_ANDROID_HOME');
    await interrupted.future.timeout(const Duration(seconds: 90));
    await resumed.future.timeout(const Duration(seconds: 90));
    sub.close();
    await tester.pumpAndSettle();
    expect(find.byType(WebViewWidget), findsNothing);
    expect(
        c.read(vnpayPaymentControllerProvider).phase, PaymentPhase.interrupted);
    expect((await store.read())?['bookingId'], 73);
    expect(payments.calls, 1);
    await finish(tester);
  }, skip: !const bool.fromEnvironment('RUN_NATIVE_OS_LIFECYCLE'));
}

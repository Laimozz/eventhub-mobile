import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/checkout_controller.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/ticket_selection_controller.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import '../../support/booking_fixtures.dart';
import '../../support/checkout_fixtures.dart';
import '../../support/event_fixtures.dart';
import '../../unit/router/app_router_test.dart' show TestAuth;
import '../../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;
import 'package:eventhub_mobile/features/payment/data/payment_attempt_store.dart';
import 'package:eventhub_mobile/features/payment/presentation/controllers/vnpay_payment_controller.dart';

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Inter', 'assets/fonts/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf')
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  late FixtureBookingRepository repo;
  late DateTime now;
  setUp(() {
    now = bookingNow;
    repo = FixtureBookingRepository()..tickets = [bookingTicket()];
    repo.create = (_) async => bookingDetail(total: '130000.25');
    repo.detail = (_) async => bookingDetail(total: '130000.25');
  });
  Future<ProviderContainer> mount(WidgetTester tester,
      {bool draft = true,
      String? route,
      double width = 390,
      double scale = 1,
      bool multiple = false}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ProviderScope(overrides: [
      paymentAttemptStoreProvider.overrideWithValue(PaymentAttemptStore(
          MemorySecureBackend(), 'http://localhost:8080', 'test')),
      bookingRepositoryProvider.overrideWithValue(repo),
      bookingClockProvider.overrideWithValue(() => now),
      eventRepositoryProvider.overrideWithValue(FixtureEventRepository()),
      authControllerProvider.overrideWith(() => TestAuth(
          const AuthState.authenticated(User(
              id: 1,
              role: UserRole.customer,
              fullName: 'QA Customer',
              email: 'qa@example.test'))))
    ], child: const EventHubApp()));
    final c =
        ProviderScope.containerOf(tester.element(find.byType(EventHubApp)));
    if (draft) {
      if (multiple) {
        repo.tickets = [bookingTicket(), bookingTicket(id: 8, price: 50)];
      }
      final controller = c.read(ticketSelectionControllerProvider.notifier);
      await controller.openEvent(42);
      controller.change(7, 1);
      if (multiple) controller.change(8, 1);
      await controller.prepareCheckout();
    }
    c.read(appRouterProvider).go(route ?? '/customer/checkout/draft/42');
    await tester.pumpAndSettle();
    return c;
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  Finder submit() => find.widgetWithText(AppButton, 'Xác nhận tạo đơn');
  testWidgets(
      'renders multi-type draft and recipient without POST on opening/rebuild',
      (tester) async {
    final c = await mount(tester, multiple: true);
    expect(repo.createCalls, 0);
    expect(find.textContaining('Ticket 7'), findsOneWidget);
    expect(find.textContaining('Ticket 8'), findsOneWidget);
    expect(find.textContaining('120.050'), findsOneWidget);
    expect(find.textContaining('QA Customer'), findsOneWidget);
    await tester.pump();
    expect(repo.createCalls, 0);
    expect(c.read(ticketSelectionControllerProvider).count, 2);
    await finish(tester);
  });
  testWidgets('missing draft recovers without create', (tester) async {
    final c = await mount(tester, draft: false);
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/customer/events/42/select-tickets');
    expect(repo.createCalls, 0);
    await finish(tester);
  });
  testWidgets('explicit confirm renders server total and actual booking route',
      (tester) async {
    final c = await mount(tester);
    await tester.tap(submit());
    await tester.pumpAndSettle();
    expect(repo.createCalls, 1);
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/customer/checkout/73');
    expect(find.textContaining('Tổng từ máy chủ: 130.000,25'), findsOneWidget);
    expect(find.textContaining('Thời gian còn lại:'), findsOneWidget);
    expect(c.read(ticketSelectionControllerProvider).draft, isNull);
    await tester.pump();
    expect(repo.createCalls, 1);
    await finish(tester);
  });
  testWidgets(
      'F-01 stale booking cannot block recovery of missing event B draft',
      (tester) async {
    final c = await mount(tester, draft: false, route: '/customer/checkout/73');
    expect(c.read(checkoutControllerProvider).booking?.eventId, 42);
    final router = c.read(appRouterProvider);
    router.go('/customer/checkout/draft/43');
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path,
        '/customer/events/43/select-tickets');
    expect(find.text('Chọn vé'), findsOneWidget);
    expect(find.text('Đơn hàng #73'), findsNothing);
    expect(find.textContaining('Tổng từ máy chủ:'), findsNothing);
    final reads = repo.calls.length;
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path,
        '/customer/events/43/select-tickets');
    expect(repo.calls.length, reads);
    expect(repo.createCalls, 0);
    await finish(tester);
  });
  testWidgets('F-02 old POST preserves new draft and does not redirect event B',
      (tester) async {
    final gate = Completer<BookingDetail>();
    final started = Completer<void>();
    repo.create = (_) {
      started.complete();
      return gate.future;
    };
    final c = await mount(tester);
    await tester.tap(submit());
    await tester.pump();
    await started.future;
    final router = c.read(appRouterProvider);
    router.go('/customer/events/43/select-tickets');
    await tester.pumpAndSettle();
    final selection = c.read(ticketSelectionControllerProvider.notifier);
    selection.change(7, 1);
    final draftB = await selection.prepareCheckout();
    expect(draftB?.eventId, 43);
    router.go('/customer/checkout/draft/43');
    await tester.pump();
    gate.complete(bookingDetail());
    await tester.pumpAndSettle();
    expect(c.read(checkoutControllerProvider).booking?.id, 73);
    expect(identical(c.read(ticketSelectionControllerProvider).draft, draftB),
        isTrue);
    expect(router.routeInformationProvider.value.uri.path,
        '/customer/checkout/draft/43');
    expect(find.text('Xác nhận đặt vé'), findsOneWidget);
    expect(find.textContaining('Tổng từ máy chủ:'), findsNothing);
    expect(tester.widget<AppButton>(submit()).onPressed, isNotNull);
    expect(repo.createCalls, 1);
    await finish(tester);
  });
  testWidgets('double tap and leave while pending preserves one result',
      (tester) async {
    final gate = Completer<BookingDetail>();
    repo.create = (_) => gate.future;
    final c = await mount(tester);
    await tester.tap(submit());
    await tester.pump();
    expect(c.read(checkoutControllerProvider).phase, CheckoutPhase.creating);
    await tester.tap(submit());
    await tester.pump();
    expect(repo.createCalls, 1);
    c.read(appRouterProvider).go('/customer/home');
    await tester.pumpAndSettle();
    gate.complete(bookingDetail());
    await tester.pumpAndSettle();
    expect(c.read(checkoutControllerProvider).booking?.id, 73);
    c.read(appRouterProvider).go('/customer/checkout/draft/42');
    await tester.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/customer/checkout/73');
    expect(repo.createCalls, 1);
    await finish(tester);
  });
  testWidgets('ambiguous create blocks retries and offers read-only history',
      (tester) async {
    repo.create = (_) async =>
        throw const NetworkException(NetworkFailureKind.timeout, 'fixture');
    final c = await mount(tester);
    await tester.tap(submit());
    await tester.pumpAndSettle();
    expect(submit(), findsNothing);
    expect(c.read(checkoutControllerProvider).phase, CheckoutPhase.uncertain);
    await tester.scrollUntilVisible(find.text('Kiểm tra đơn hiện có'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Kiểm tra đơn hiện có'));
    await tester.pumpAndSettle();
    expect(repo.historyCalls, 1);
    expect(repo.createCalls, 1);
    c.read(appRouterProvider).go('/customer/home');
    await tester.pumpAndSettle();
    c.read(appRouterProvider).go('/customer/checkout/draft/42');
    await tester.pumpAndSettle();
    expect(submit(), findsNothing);
    expect(repo.createCalls, 1);
    await finish(tester);
  });
  for (final code in [400, 401, 403, 404, 409, 500]) {
    testWidgets('create HTTP $code displays feedback without retry',
        (tester) async {
      repo.create =
          (_) async => throw ServerException(status: code, message: 'fixture');
      await mount(tester);
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(find.textContaining('($code)'), findsOneWidget);
      expect(repo.createCalls, 1);
      await finish(tester);
    });
  }
  testWidgets('free PAID booking never offers payment navigation',
      (tester) async {
    repo.create = (_) async => bookingDetail(status: 'PAID', total: '0');
    repo.detail = (_) async => bookingDetail(status: 'PAID', total: '0');
    await mount(tester);
    await tester.tap(submit());
    await tester.pumpAndSettle();
    expect(find.text('Máy chủ xác nhận đã thanh toán'), findsOneWidget);
    expect(find.text('Tiếp tục với VNPAY'), findsNothing);
    await finish(tester);
  });
  testWidgets('payment handoff preserves bookingId and never starts payment',
      (tester) async {
    final c = await mount(tester, draft: false, route: '/customer/checkout/73');
    final button = find.widgetWithText(AppButton, 'Tiếp tục với VNPAY');
    await tester.scrollUntilVisible(button, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
        c
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        '/customer/payment/vnpay-webview');
    expect(find.textContaining('Đơn hàng #73 — Chưa xác minh thanh toán.'),
        findsOneWidget);
    expect(repo.createCalls, 0);
    expect(c.read(checkoutControllerProvider).booking?.id, 73);
    await finish(tester);
  });
  testWidgets('deadline revalidates and background/resume reads server status',
      (tester) async {
    final c = await mount(tester, route: '/customer/checkout/73', draft: false);
    expect(repo.createCalls, 0);
    now = now.add(const Duration(minutes: 6));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(c.read(checkoutControllerProvider).deadlineReached, isTrue);
    expect(c.read(checkoutControllerProvider).booking?.status,
        BookingStatus.pending);
    expect(
        tester
            .widget<AppButton>(
                find.widgetWithText(AppButton, 'Tiếp tục với VNPAY'))
            .onPressed,
        isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    repo.detail = (_) async => bookingDetail(status: 'EXPIRED');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Máy chủ xác nhận đơn hết hạn'), findsOneWidget);
    await finish(tester);
  });
  testWidgets('logout removes created booking and rejects stale callback',
      (tester) async {
    final gate = Completer<BookingDetail>();
    repo.create = (_) => gate.future;
    final c = await mount(tester);
    await tester.tap(submit());
    await tester.pump();
    c.read(sessionInvalidatedEventProvider.notifier).state++;
    await tester.pump();
    gate.complete(bookingDetail());
    await tester.pumpAndSettle();
    expect(c.read(checkoutControllerProvider).booking, isNull);
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/login');
    await finish(tester);
  });
  for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0)]) {
    testWidgets('checkout font-backed $width $scale', (tester) async {
      await mount(tester, width: width, scale: scale);
      await expectLater(find.byType(Scaffold).last,
          matchesGoldenFile('goldens/checkout_${width.toInt()}_$scale.png'));
      expect(tester.takeException(), isNull);
      await finish(tester);
    });
  }
}

import 'dart:async';
import 'package:eventhub_mobile/features/tickets/data/ticket_repository_impl.dart';
import 'package:eventhub_mobile/features/tickets/domain/models/electronic_ticket.dart';
import '../../support/ticket_fixtures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/payment/data/payment_attempt_store.dart';
import 'package:eventhub_mobile/features/payment/presentation/controllers/payment_polling_controller.dart';
import 'package:eventhub_mobile/features/payment/presentation/controllers/vnpay_payment_controller.dart';
import 'package:eventhub_mobile/features/payment/presentation/screens/payment_result_screen.dart';
import '../../support/payment_result_fixtures.dart';
import '../../support/checkout_fixtures.dart';
import '../../unit/router/app_router_test.dart' show TestAuth;
import '../../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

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
  Future<ProviderContainer> mount(
      WidgetTester tester, FixtureResultRepository repo) async {
    final store =
        PaymentAttemptStore(MemorySecureBackend(), 'https://api.test', 'test');
    await store.save(1, 73, paymentId: 9, transactionId: 'qa-txn');
    final c = ProviderContainer(overrides: [
      ticketRepositoryProvider.overrideWithValue(FixtureTicketRepository()
        ..respond = (_, __) async => const TicketPage([], 0, 20, 0, 0)),
      authControllerProvider.overrideWith(() => TestAuth(
          const AuthState.authenticated(User(id: 1, role: UserRole.customer)))),
      paymentAttemptStoreProvider.overrideWithValue(store),
      paymentResultRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go('/customer/payment/result?bookingId=73');
    await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await tester.pump();
    await tester.pump();
    return c;
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  for (final (status, title) in [
    ('PAID', 'Đặt vé thành công!'),
    ('EXPIRED', 'Đơn hàng đã hết hạn'),
    ('PAYMENT_REVIEW', 'Thanh toán cần đối soát'),
    ('FUTURE', 'Thanh toán chưa được xác nhận'),
    ('CANCELLED', 'Đơn hàng đã hủy'),
    ('PENDING', 'Thanh toán đang xử lý'),
    ('PAYMENT_CONFIRMING', 'Đang chờ xác nhận thanh toán'),
  ]) {
    testWidgets('server $status presentation and exact amount', (tester) async {
      final repo = FixtureResultRepository()
        ..respond =
            (_) async => bookingDetail(status: status, total: '125000.25');
      final c = await mount(tester, repo);
      await tester.pump();
      expect(find.text(title), findsWidgets);
      expect(find.textContaining('125.000,25'), findsWidgets);
      expect(find.text('Mã đơn: #73'), findsOneWidget);
      if (status != 'PAID') {
        expect(find.text('Xem vé điện tử'), findsNothing);
        expect(find.text('Đặt vé thành công!'), findsNothing);
      }
      if (status == 'PAYMENT_REVIEW') {
        expect(find.textContaining('không xử lý hoàn tiền'), findsOneWidget);
      }
      expect(c.read(paymentPollingControllerProvider(73)).booking!.id, 73);
      await finish(tester);
    });
  }
  testWidgets('failed payment state UI with retained booking', (tester) async {
    final repo = FixtureResultRepository()
      ..respond = (_) async => BookingDetail.fromJson(bookingDetailMap()
        ..['payments'] = [
          {
            'id': 9,
            'transactionId': 'qa-txn',
            'paymentMethod': 'VNPAY',
            'status': 'FAILED'
          }
        ]);
    await mount(tester, repo);
    expect(find.text('Giao dịch chưa thành công'), findsWidgets);
    await finish(tester);
  });
  testWidgets(
      'confirmed paid opens booking-scoped tickets without fabricating issuance',
      (tester) async {
    final c = await mount(
        tester,
        FixtureResultRepository()
          ..respond = (_) async => bookingDetail(status: 'PAID'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Xem vé điện tử'));
    await tester.tap(find.text('Xem vé điện tử'));
    await tester.pumpAndSettle();
    expect(
        c.read(appRouterProvider).routeInformationProvider.value.uri.toString(),
        '/customer/my-tickets?bookingId=73');
    final repo = c.read(ticketRepositoryProvider) as FixtureTicketRepository;
    expect(repo.calls.single.bookingId, 73);
    expect(find.text('Chưa có vé trong mục này'), findsOneWidget);
    await finish(tester);
  });
  testWidgets('network error recheck uses GET and can confirm PAID',
      (tester) async {
    final repo = FixtureResultRepository()
      ..respond = (_) async => throw Exception('private raw URL');
    await mount(tester, repo);
    expect(find.text('Kết nối bị gián đoạn'), findsWidgets);
    expect(find.textContaining('private raw URL'), findsNothing);
    repo.respond = (_) async => bookingDetail(status: 'PAID');
    await tester.ensureVisible(find.text('Kiểm tra lại'));
    await tester.tap(find.text('Kiểm tra lại'));
    await tester.pumpAndSettle();
    expect(find.text('Đặt vé thành công!'), findsWidgets);
    expect(repo.gets, 2);
    await finish(tester);
  });
  testWidgets(
      'session invalidation redirects and late polling cannot restore result',
      (tester) async {
    final held = Completer<BookingDetail>();
    final repo = FixtureResultRepository()..respond = (_) => held.future;
    final c = await mount(tester, repo);
    c.read(sessionInvalidatedEventProvider.notifier).state++;
    await tester.pumpAndSettle();
    held.complete(bookingDetail(status: 'PAID'));
    await tester.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/login');
    expect(find.byType(PaymentResultScreen), findsNothing);
    expect(repo.tokens.single.isCancelled, isTrue);
    await finish(tester);
  });
  for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0), (430.0, 1.3)]) {
    testWidgets('CUS07 result real fonts $width $scale', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 950);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(
          tester,
          FixtureResultRepository()
            ..respond =
                (_) async => bookingDetail(status: 'PAID', total: '125000.25'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/result_${width.toInt()}_$scale.png'));
      await tester.ensureVisible(find.text('Về trang chủ khám phá'));
      expect(tester.takeException(), isNull);
      await finish(tester);
    });
  }
}

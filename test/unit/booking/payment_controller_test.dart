import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/payment/data/payment_attempt_store.dart';
import 'package:eventhub_mobile/features/payment/domain/models/payment_attempt.dart';
import 'package:eventhub_mobile/features/payment/presentation/controllers/vnpay_payment_controller.dart';
import '../../support/booking_fixtures.dart';
import '../../support/checkout_fixtures.dart';
import '../../support/payment_fixtures.dart';
import '../core/auth_interceptor_test.dart' show MemorySecureBackend;

void main() {
  late FixtureBookingRepository bookings;
  late FixturePaymentRepository payments;
  late PaymentAttemptStore store;
  late VnPayPaymentController c;
  int? user;
  setUp(() {
    user = 1;
    bookings = FixtureBookingRepository()
      ..detail = (_) async => bookingDetail();
    payments = FixturePaymentRepository();
    store = PaymentAttemptStore(
        MemorySecureBackend(), 'http://localhost:8080', 'test');
    c = VnPayPaymentController(bookings, payments, store,
        PaymentNavigationPolicy(), () => user, () => bookingNow);
  });
  tearDown(() => c.dispose());
  test('storage failure prevents POST and corruption cannot unlock an attempt',
      () async {
    final backend = store.backend as MemorySecureBackend;
    await c.load(73);
    backend.failWrite = true;
    await c.start();
    expect(payments.calls, 0);
    expect(c.state.phase, PaymentPhase.uncertain);
    backend.failWrite = false;
    backend.values[store.key] = 'broken';
    await c.load(73);
    await c.start();
    expect(c.state.phase, PaymentPhase.error);
    expect(payments.calls, 0);
  });
  test('logout during journal write cannot leave a stale attempt or start POST',
      () async {
    await c.load(73);
    final entered = Completer<void>(), release = Completer<void>();
    final backend = store.backend as MemorySecureBackend;
    backend.beforeWrite = () async {
      if (!entered.isCompleted) {
        entered.complete();
        await release.future;
      }
    };
    final work = c.start();
    await entered.future;
    user = null;
    c.invalidate();
    release.complete();
    await work;
    expect(await store.read(), isNull);
    expect(payments.calls, 0);
    expect(c.state.bookingId, isNull);
  });
  test('interruption during POST stores no URL and never reopens stale result',
      () async {
    await c.load(73);
    final started = Completer<void>(), result = Completer<PaymentAttempt>();
    payments.respond = (_) {
      started.complete();
      return result.future;
    };
    final work = c.start();
    await started.future;
    c.interrupt();
    result.complete(PaymentAttempt.fromJson(paymentJson()));
    await work;
    expect(c.state.phase, PaymentPhase.interrupted);
    expect(c.state.attempt, isNull);
    expect((await store.read())?['bookingId'], 73);
    await c.load(73);
    await c.start();
    expect(payments.calls, 1);
  });
  test('journal is isolated by origin and user', () async {
    await store.save(2, 73, paymentId: 9, transactionId: 'qa-txn');
    await c.load(73);
    expect(await store.read(), isNull);
    expect(c.state.phase, PaymentPhase.ready);
    final other =
        PaymentAttemptStore(store.backend, 'https://other.test', 'test');
    await store.save(1, 73);
    expect(await other.read(), isNull);
  });
  test('external navigation cannot escape sandbox allowlist', () async {
    await c.load(73);
    await c.start();
    expect(c.navigate('https://sandbox.vnpayment.vn/paymentv2/next'), isTrue);
    expect(c.navigate('https://bank.example.test/'), isFalse);
    expect(c.state.phase, PaymentPhase.interrupted);
    expect(c.state.handoff, isNull);
  });
  test(
      'GET preflight and explicit single-flight payment, metadata saved without URL',
      () async {
    await c.load(73);
    expect(payments.calls, 0);
    expect(c.state.phase, PaymentPhase.ready);
    final gate = Completer<PaymentAttempt>();
    final started = Completer<void>();
    payments.respond = (_) async {
      expect((await store.read())?['bookingId'], 73);
      started.complete();
      return gate.future;
    };
    final first = c.start();
    await started.future;
    await c.start();
    expect(payments.calls, 1);
    gate.complete(PaymentAttempt.fromJson(paymentJson()));
    await first;
    expect(bookings.detailCalls, 2);
    expect(c.state.phase, PaymentPhase.open);
    expect((await store.read())?.keys.toSet(),
        {'origin', 'userId', 'bookingId', 'paymentId', 'transactionId'});
    await c.start();
    expect(payments.calls, 1);
  });
  for (final status in [
    'PAID',
    'EXPIRED',
    'CANCELLED',
    'PAYMENT_CONFIRMING',
    'PAYMENT_REVIEW',
    'OTHER'
  ]) {
    test('ineligible $status never starts', () async {
      bookings.detail = (_) async => bookingDetail(status: status);
      await c.load(73);
      await c.start();
      expect(c.state.phase, PaymentPhase.blocked);
      expect(payments.calls, 0);
    });
  }
  test('expired and zero-cost PENDING fail closed', () async {
    bookings.detail = (_) async => bookingDetail(expiry: bookingNow);
    await c.load(73);
    await c.start();
    expect(payments.calls, 0);
    bookings.detail = (_) async => bookingDetail(total: '0');
    await c.load(73);
    await c.start();
    expect(payments.calls, 0);
  });
  test('status changes between entry and confirmation', () async {
    await c.load(73);
    bookings.detail = (_) async => bookingDetail(status: 'PAID');
    await c.start();
    expect(c.state.phase, PaymentPhase.blocked);
    expect(payments.calls, 0);
  });
  for (final status in [401, 403, 404, 500]) {
    test('preflight HTTP$status never initiates', () async {
      bookings.detail = (_) async =>
          throw ServerException(status: status, message: 'fixture');
      await c.load(73);
      await c.start();
      expect(c.state.phase, PaymentPhase.error);
      expect(payments.calls, 0);
    });
  }
  test('timeout persists uncertain marker and GET recheck never repeats POST',
      () async {
    payments.respond = (_) async =>
        throw const NetworkException(NetworkFailureKind.timeout, 'fixture');
    await c.load(73);
    await c.start();
    expect(c.state.phase, PaymentPhase.uncertain);
    await c.start();
    await c.load(73);
    await c.start();
    expect(c.state.phase, PaymentPhase.interrupted);
    expect(payments.calls, 1);
    final restarted = VnPayPaymentController(bookings, payments, store,
        PaymentNavigationPolicy(), () => user, () => bookingNow);
    await restarted.load(73);
    await restarted.start();
    expect(restarted.state.phase, PaymentPhase.interrupted);
    expect(restarted.state.attempt, isNull);
    expect(payments.calls, 1);
    restarted.dispose();
  });
  for (final url in [
    'http://sandbox.vnpayment.vn/paymentv2/vpcpay.html',
    'https://evil.test/pay',
    'https://sandbox.vnpayment.vn.evil.test/pay'
  ]) {
    test('invalid gateway $url is uncertain, never opened', () async {
      payments.respond =
          (_) async => PaymentAttempt.fromJson(paymentJson(url: url));
      await c.load(73);
      await c.start();
      expect(c.state.phase, PaymentPhase.uncertain);
      expect(c.state.attempt, isNull);
    });
  }
  test('mismatched booking or transaction fails closed', () async {
    payments.respond =
        (_) async => PaymentAttempt.fromJson(paymentJson(bookingId: 74));
    await c.load(73);
    await c.start();
    expect(c.state.phase, PaymentPhase.uncertain);
  });
  test('return retains exact raw query and is handled only once without PAID',
      () async {
    await c.load(73);
    await c.start();
    const query =
        'vnp_TxnRef=qa-txn&vnp_OrderInfo=a+b%2Bc&x=1&x=2&vnp_ResponseCode=00';
    const raw = 'http://localhost:5173/customer/payment-result?$query';
    expect(c.navigate(raw), isFalse);
    final handoff = c.state.handoff;
    expect(handoff?.rawQuery, query);
    expect(handoff?.bookingId, 73);
    expect(c.state.booking?.status, BookingStatus.pending);
    expect(c.navigate(raw), isFalse);
    expect(identical(c.state.handoff, handoff), isTrue);
    expect(payments.calls, 1);
  });
  test('wrong transaction return and external bank redirect stop WebView',
      () async {
    await c.load(73);
    await c.start();
    expect(
        c.navigate(
            'http://localhost:5173/customer/payment-result?vnp_TxnRef=other'),
        isFalse);
    expect(c.state.phase, PaymentPhase.interrupted);
    expect(c.state.handoff, isNull);
  });
  test(
      'close/background retain IDs; resume only reads and never reopens signed URL',
      () async {
    await c.load(73);
    await c.start();
    c.interrupt();
    expect(c.state.bookingId, 73);
    expect((await store.read())?['paymentId'], 9);
    await c.load(73);
    expect(c.state.phase, PaymentPhase.interrupted);
    expect(c.state.attempt, isNull);
    expect(payments.calls, 1);
  });
  test(
      'logout while POST pending rejects stale success and serially clears journal',
      () async {
    final gate = Completer<PaymentAttempt>(), started = Completer<void>();
    payments.respond = (_) {
      started.complete();
      return gate.future;
    };
    await c.load(73);
    final work = c.start();
    await started.future;
    user = null;
    c.invalidate();
    gate.complete(PaymentAttempt.fromJson(paymentJson()));
    await work;
    expect(c.state.phase, PaymentPhase.idle);
    expect(await store.read(), isNull);
  });
  test('another booking cannot replace an unresolved active attempt', () async {
    await store.save(1, 73);
    await c.load(74);
    await c.start();
    expect(c.state.bookingId, 73);
    expect(c.state.phase, PaymentPhase.interrupted);
    expect(payments.calls, 0);
  });
  test(
      'return URI policy rejects lookalikes and preserves effective default port',
      () {
    final p = PaymentNavigationPolicy();
    for (final bad in [
      'http://localhost:5173/customer/payment-result/',
      'http://localhost:5173/customer/payment-result.evil',
      'http://localhost:5173/x/../customer/payment-result',
      'http://localhost:5173/customer/%70ayment-result',
      'https://localhost:5173/customer/payment-result',
      'http://localhost:5174/customer/payment-result',
      'http://localhost.evil:5173/customer/payment-result',
      'http://user@localhost:5173/customer/payment-result',
      'http://localhost:5173/customer/payment-result#fragment'
    ]) {
      expect(p.isReturn(bad), isFalse, reason: bad);
    }
    expect(
        p.returnQuery(
            'http://localhost:5173/customer/payment-result?vnp_TxnRef=qa-txn&vnp_TxnRef=qa-txn',
            'qa-txn'),
        isNull);
    expect(
        PaymentNavigationPolicy(returnUrl: 'https://return.test/result')
            .isReturn('https://return.test:443/result?a=1'),
        isTrue);
  });
}

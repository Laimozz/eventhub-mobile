import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/payment/data/payment_attempt_store.dart';
import 'package:eventhub_mobile/features/payment/data/payment_result_repository.dart';
import 'package:eventhub_mobile/features/payment/domain/models/payment_attempt.dart';
import 'package:eventhub_mobile/features/payment/presentation/controllers/payment_polling_controller.dart';
import '../../support/payment_result_fixtures.dart';
import '../../support/checkout_fixtures.dart';
import '../core/auth_interceptor_test.dart' show MemorySecureBackend;

void main() {
  late FixtureResultRepository repo;
  late PaymentAttemptStore store;
  late PaymentPollingController c;
  int? user;
  Future<void> setup({bool journal = true}) async {
    user = 1;
    repo = FixtureResultRepository();
    store =
        PaymentAttemptStore(MemorySecureBackend(), 'https://api.test', 'test');
    if (journal) await store.save(1, 73, paymentId: 9, transactionId: 'qa-txn');
    c = PaymentPollingController(
        73, repo, store, PaymentNavigationPolicy(), () => user);
    addTearDown(c.dispose);
  }

  const handoff = PaymentReturn(73, 9, 'qa-txn', signedFixtureQuery);
  testWidgets(
      'verifies once, preserves raw query, delayed IPN PAID clears journal',
      (tester) async {
    await setup();
    repo.respond =
        (_) async => bookingDetail(status: repo.gets < 3 ? 'PENDING' : 'PAID');
    await c.start(handoff: handoff);
    await c.start(handoff: handoff);
    expect(repo.verifications, 1);
    expect(repo.queries.single, signedFixtureQuery);
    expect(c.state.phase, PaymentResultPhase.pending);
    await tester.pump(const Duration(seconds: 2));
    expect(c.state.phase, PaymentResultPhase.pending);
    await tester.pump(const Duration(seconds: 2));
    expect(c.state.phase, PaymentResultPhase.paid);
    expect(repo.gets, 3);
    expect(await store.read(), isNull);
    await tester.pump(const Duration(minutes: 1));
    expect(repo.gets, 3);
  });
  for (final (status, phase) in [
    ('EXPIRED', PaymentResultPhase.expired),
    ('PAYMENT_REVIEW', PaymentResultPhase.review),
    ('CANCELLED', PaymentResultPhase.cancelled),
    ('FUTURE_STATUS', PaymentResultPhase.unknown),
  ]) {
    testWidgets('pending to $status stops safely', (tester) async {
      await setup();
      repo.respond = (_) async =>
          bookingDetail(status: repo.gets == 1 ? 'PENDING' : status);
      await c.start();
      await tester.pump(const Duration(seconds: 2));
      expect(c.state.phase, phase);
      await tester.pump(const Duration(seconds: 40));
      expect(repo.gets, 2);
      if (status == 'PAYMENT_REVIEW' || status == 'FUTURE_STATUS') {
        expect(await store.read(), isNotNull);
      }
    });
  }
  testWidgets(
      '30s timeout is unknown, at most15 GETs; explicit recheck can become paid',
      (tester) async {
    await setup();
    await c.start();
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    expect(repo.gets, 15);
    expect(c.state.phase, PaymentResultPhase.unknown);
    expect(await store.read(), isNotNull);
    repo.respond = (_) async => bookingDetail(status: 'PAID');
    await c.recheck();
    expect(c.state.phase, PaymentResultPhase.paid);
  });
  testWidgets('no overlap, deadline cancels hung GET and rejects late PAID',
      (tester) async {
    await setup();
    final held = Completer<BookingDetail>();
    repo.respond = (_) => held.future;
    final work = c.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    expect(repo.gets, 1);
    expect(repo.tokens.single.isCancelled, isTrue);
    expect(c.state.phase, PaymentResultPhase.unknown);
    held.complete(bookingDetail(status: 'PAID'));
    await work;
    expect(c.state.phase, PaymentResultPhase.unknown);
  });
  testWidgets(
      'logout while polling rejects stale result and clears private presentation',
      (tester) async {
    await setup();
    final held = Completer<BookingDetail>();
    repo.respond = (_) => held.future;
    final work = c.start();
    await tester.pump();
    user = null;
    c.invalidate();
    held.complete(bookingDetail(status: 'PAID'));
    await work;
    expect(c.state.phase, PaymentResultPhase.signedOut);
    expect(c.state.booking, isNull);
    expect(repo.tokens.single.isCancelled, isTrue);
  });
  testWidgets(
      'background cancels, resume waits in-flight then performs GET only',
      (tester) async {
    await setup();
    final held = Completer<BookingDetail>();
    repo.respond = (_) => repo.gets == 1
        ? held.future
        : Future.value(bookingDetail(status: 'PAID'));
    final work = c.start();
    await tester.pump();
    c.suspend();
    c.resume();
    expect(repo.gets, 1);
    held.complete(bookingDetail());
    await work;
    await tester.pump();
    expect(repo.gets, 2);
    expect(c.state.phase, PaymentResultPhase.paid);
    expect(repo.verifications, 0);
  });
  for (final bad in [
    const PaymentReturn(74, 9, 'qa-txn', signedFixtureQuery),
    const PaymentReturn(73, 10, 'qa-txn', signedFixtureQuery),
    const PaymentReturn(73, 9, 'other', signedFixtureQuery),
    const PaymentReturn(73, 9, 'qa-txn', 'vnp_TxnRef=qa-txn'),
    const PaymentReturn(
        73, 9, 'qa-txn', 'vnp_TxnRef=qa-txn&vnp_SecureHash=x#fragment'),
  ]) {
    testWidgets(
        'invalid callback context ${bad.bookingId}/${bad.paymentId}/${bad.rawQuery.length}',
        (tester) async {
      await setup();
      await c.start(handoff: bad);
      expect(c.state.phase, PaymentResultPhase.verificationError);
      expect(repo.verifications, 0);
      expect(repo.gets, 0);
    });
  }
  testWidgets('backend ID mismatch never changes target booking',
      (tester) async {
    await setup();
    repo.verifyResponse =
        (_) async => VerifiedPaymentReturn.fromJson(verifiedJson(id: 74));
    await c.start(handoff: handoff);
    expect(c.state.phase, PaymentResultPhase.verificationError);
    expect(repo.gets, 0);
    expect(await store.read(), isNotNull);
  });
  testWidgets(
      'signature rejection or network failure retains context; independent GET recovery',
      (tester) async {
    await setup();
    repo.verifyResponse = (_) async => throw Exception('rejected');
    await c.start(handoff: handoff);
    expect(c.state.phase, PaymentResultPhase.verificationError);
    expect(await store.read(), isNotNull);
    repo.respond = (_) async => bookingDetail(status: 'PAID');
    await c.recheck(bookingOnly: true);
    expect(c.state.phase, PaymentResultPhase.paid);
    expect(repo.verifications, 1);
  });
  testWidgets('network polling error never becomes failed', (tester) async {
    await setup();
    repo.respond = (_) async => throw Exception('offline');
    await c.start();
    expect(c.state.phase, PaymentResultPhase.networkError);
    expect(await store.read(), isNotNull);
  });
  testWidgets('restart with journal, grace deadline is not client expiry',
      (tester) async {
    await setup();
    final deadline = DateTime.utc(2020);
    repo.respond = (_) async =>
        bookingDetail(status: 'PAYMENT_CONFIRMING', confirmation: deadline);
    await c.start();
    expect(c.state.phase, PaymentResultPhase.confirming);
    expect(c.state.booking!.confirmationDeadline, deadline);
    expect(repo.verifications, 0);
    c.suspend();
  });
  testWidgets('different user cannot reuse callback or erase old journal',
      (tester) async {
    await setup();
    user = 2;
    await c.start(handoff: handoff);
    expect(c.state.phase, PaymentResultPhase.verificationError);
    expect(repo.gets, 0);
    expect((await store.read())?['userId'], 1);
  });
  testWidgets(
      're-login with erased journal validates booking ownership through GET',
      (tester) async {
    await setup(journal: false);
    repo.respond = (_) async => bookingDetail(status: 'PAID', total: '0');
    await c.start();
    expect(c.state.phase, PaymentResultPhase.paid);
    expect(c.state.booking!.total.minorUnits, BigInt.zero);
    expect(repo.verifications, 0);
  });
  testWidgets('matching FAILED payment is presentation failure, not timeout',
      (tester) async {
    await setup();
    repo.respond = (_) async => BookingDetail.fromJson(bookingDetailMap()
      ..['payments'] = [
        {
          'id': 9,
          'transactionId': 'qa-txn',
          'paymentMethod': 'VNPAY',
          'status': 'FAILED'
        }
      ]);
    await c.start();
    expect(c.state.phase, PaymentResultPhase.failed);
    expect(await store.read(), isNotNull);
  });
  testWidgets('old terminal result cannot clear newer journal', (tester) async {
    await setup();
    final held = Completer<BookingDetail>();
    repo.respond = (_) => held.future;
    final work = c.start();
    await tester.pump();
    await store.save(1, 74, paymentId: 10, transactionId: 'new');
    held.complete(bookingDetail(status: 'PAID'));
    await work;
    expect((await store.read())?['bookingId'], 74);
  });
  testWidgets('dispose cancels GET and ignores completion', (tester) async {
    final repo = FixtureResultRepository();
    final store =
        PaymentAttemptStore(MemorySecureBackend(), 'https://a.test', 'test');
    final c = PaymentPollingController(
        73, repo, store, PaymentNavigationPolicy(), () => 1);
    final held = Completer<BookingDetail>();
    repo.respond = (_) => held.future;
    final work = c.start();
    await tester.pump();
    c.dispose();
    expect(repo.tokens.single.isCancelled, isTrue);
    held.complete(bookingDetail(status: 'PAID'));
    await work;
  });
  testWidgets('logout during return verification cannot launch booking polling',
      (tester) async {
    await setup();
    final held = Completer<VerifiedPaymentReturn>();
    repo.verifyResponse = (_) => held.future;
    final work = c.start(handoff: handoff);
    await tester.pump();
    user = null;
    c.invalidate();
    held.complete(VerifiedPaymentReturn.fromJson(verifiedJson()));
    await work;
    expect(repo.gets, 0);
    expect(c.state.phase, PaymentResultPhase.signedOut);
  });
  testWidgets(
      'owned GET mismatch cannot expose another booking or clear journal',
      (tester) async {
    await setup();
    repo.respond = (_) async => bookingDetail(id: 74, status: 'PAID');
    await c.start();
    expect(c.state.phase, PaymentResultPhase.networkError);
    expect(c.state.booking, isNull);
    expect(await store.read(), isNotNull);
  });
  testWidgets('verified SUCCESS return alone cannot grant PAID',
      (tester) async {
    await setup();
    repo.verifyResponse =
        (_) async => VerifiedPaymentReturn.fromJson(verifiedJson()
          ..['bookingStatus'] = 'PAID'
          ..['paymentStatus'] = 'SUCCESS');
    await c.start(handoff: handoff);
    expect(c.state.phase, PaymentResultPhase.pending);
    expect(c.state.booking!.status, BookingStatus.pending);
    c.suspend();
  });
}

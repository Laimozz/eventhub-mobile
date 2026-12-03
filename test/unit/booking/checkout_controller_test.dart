import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/checkout_controller.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/ticket_selection_controller.dart';
import '../../support/booking_fixtures.dart';
import '../../support/checkout_fixtures.dart';

void main() {
  late FixtureBookingRepository repo;
  late TicketSelectionController selection;
  late CheckoutController checkout;
  late DateTime now;
  int? owner;
  setUp(() async {
    now = bookingNow;
    owner = 1;
    repo = FixtureBookingRepository()
      ..tickets = [bookingTicket()]
      ..create = ((_) async => bookingDetail())
      ..detail = ((_) async => bookingDetail());
    selection = TicketSelectionController(repo, () => owner, () => now);
    checkout = CheckoutController(
        repo, () => selection.state, () => owner, () => now, selection.reset);
    await selection.openEvent(42);
    selection.change(7, 1);
    await selection.prepareCheckout();
  });
  tearDown(() {
    checkout.dispose();
    selection.dispose();
  });
  test(
      'confirmed POST uses server amount, retains ID, clears draft only on success',
      () async {
    repo.create = (_) async => bookingDetail(total: '130000.25');
    expect(repo.createCalls, 0);
    final result = await checkout.submit();
    expect(result?.id, 73);
    expect(result?.total.minorUnits, BigInt.from(13000025));
    expect(selection.state.draft, isNull);
    expect(checkout.state.booking?.id, 73);
    expect(await checkout.submit(), isNull);
    expect(repo.createCalls, 1);
  });
  test('empty/expired selection cannot submit', () async {
    selection.reset();
    expect(await checkout.submit(), isNull);
    expect(repo.createCalls, 0);
  });
  for (final nextEvent in [43, 42]) {
    test(
        'completion clears only submitted identity, preserves new draft $nextEvent',
        () async {
      final gate = Completer<BookingDetail>();
      final started = Completer<void>();
      repo.create = (_) {
        started.complete();
        return gate.future;
      };
      final submitted = selection.state.draft;
      final pending = checkout.submit();
      await started.future;
      await selection.openEvent(nextEvent, refresh: true);
      if (selection.state.count == 0) selection.change(7, 1);
      final newer = await selection.prepareCheckout();
      final newState = selection.state;
      expect(newer, isNotNull);
      expect(identical(newer, submitted), isFalse);
      gate.complete(bookingDetail());
      expect((await pending)?.id, 73);
      expect(checkout.state.booking?.id, 73);
      expect(checkout.state.createdFromEvent, 42);
      expect(identical(selection.state, newState), isTrue);
      expect(identical(selection.state.draft, newer), isTrue);
      expect(repo.createCalls, 1);
    });
  }
  test('revalidation prevents changed price/stock/window POST', () async {
    repo.tickets = [bookingTicket(price: 999)];
    expect(await checkout.submit(), isNull);
    expect(repo.createCalls, 0);
    expect(selection.state.draft, isNotNull);
  });
  test(
      'preserved new draft can submit only after another explicit confirmation',
      () async {
    final gate = Completer<BookingDetail>();
    final started = Completer<void>();
    repo.create = (_) {
      started.complete();
      return gate.future;
    };
    final pending = checkout.submit();
    await started.future;
    await selection.openEvent(43);
    selection.change(7, 1);
    final draftB = await selection.prepareCheckout();
    gate.complete(bookingDetail());
    await pending;
    expect(repo.createCalls, 1);
    expect(checkout.state.booking?.id, 73);
    expect(identical(selection.state.draft, draftB), isTrue);
    repo.create = (draft) async {
      expect(identical(draft, draftB), isTrue);
      return BookingDetail.fromJson(bookingDetailMap(id: 74, eventId: 43));
    };
    final second = await checkout.submit();
    expect(second?.id, 74);
    expect(second?.eventId, 43);
    expect(repo.createCalls, 2);
    expect(selection.state.draft, isNull);
  });
  test('single flight spans preflight and POST across navigation/rebuild',
      () async {
    final result = Completer<BookingDetail>();
    repo.create = (_) => result.future;
    final first = checkout.submit();
    await Future<void>.delayed(Duration.zero);
    expect(checkout.state.phase, CheckoutPhase.creating);
    expect(await checkout.submit(), isNull);
    checkout.beginDraft();
    await checkout.open(88);
    expect(repo.createCalls, 1);
    expect(repo.detailCalls, 0);
    result.complete(bookingDetail());
    expect((await first)?.id, 73);
    expect(checkout.state.booking?.id, 73);
  });
  for (final code in [400, 401, 403, 404, 409]) {
    test('HTTP $code rejection preserves draft without auto retry', () async {
      repo.create = (_) async => throw ServerException(
          status: code, message: 'fixture', code: 'REQUEST_ERROR');
      expect(await checkout.submit(), isNull);
      expect(checkout.state.phase, CheckoutPhase.rejected);
      expect(selection.state.draft, isNotNull);
      expect(repo.createCalls, 1);
    });
  }
  for (final error in [
    const NetworkException(NetworkFailureKind.timeout, 'fixture'),
    ServerException(status: 500, message: 'fixture'),
    const FormatException('malformed201')
  ]) {
    test(
        'ambiguous ${error.runtimeType} locks new operations until explicit history review',
        () async {
      repo.create = (_) async => throw error;
      await checkout.submit();
      expect(checkout.state.phase, CheckoutPhase.uncertain);
      checkout.beginDraft();
      await checkout.open(73);
      expect(await checkout.submit(), isNull);
      checkout.acknowledgeUnknown();
      expect(checkout.state.phase, CheckoutPhase.uncertain);
      await checkout.reviewHistory();
      expect(repo.historyCalls, 1);
      expect(repo.createCalls, 1);
      checkout.acknowledgeUnknown();
      expect(checkout.state.phase, CheckoutPhase.idle);
      expect(selection.state.draft, isNotNull);
      expect(repo.createCalls, 1);
    });
  }
  test(
      'explicit history result adopts server-owned booking without another POST',
      () async {
    repo.create = (_) async => throw const FormatException('uncertain');
    await checkout.submit();
    repo.history = (page) async => BookingHistoryPage.fromJson({
          'items': [bookingDetailMap()],
          'page': 0,
          'size': 20,
          'totalElements': 1,
          'totalPages': 1
        });
    await checkout.reviewHistory();
    await checkout.adopt(73);
    expect(checkout.state.booking?.id, 73);
    expect(selection.state.draft, isNull);
    expect(repo.createCalls, 1);
  });
  test('logout rejects in-flight successful create callback', () async {
    final gate = Completer<BookingDetail>();
    final started = Completer<void>();
    repo.create = (_) {
      started.complete();
      return gate.future;
    };
    final result = checkout.submit();
    await started.future;
    owner = null;
    checkout.reset();
    selection.reset();
    gate.complete(bookingDetail());
    expect(await result, isNull);
    expect(checkout.state.booking, isNull);
    expect(checkout.state.phase, CheckoutPhase.idle);
  });
  test('free PAID response is terminal without countdown', () async {
    repo.create = (_) async => bookingDetail(status: 'PAID', total: '0');
    await checkout.submit();
    expect(checkout.state.booking?.status, BookingStatus.paid);
    expect(checkout.state.booking?.deadline, isNull);
  });
  test(
      'expiry rechecks server once, does not invent EXPIRED or regain time on clock rollback',
      () async {
    await checkout.submit();
    now = now.add(const Duration(minutes: 6));
    checkout.tick();
    await Future<void>.delayed(Duration.zero);
    expect(repo.detailCalls, 1);
    expect(checkout.state.deadlineReached, isTrue);
    expect(checkout.state.booking?.status, BookingStatus.pending);
    checkout.tick();
    expect(repo.detailCalls, 1);
    now = bookingNow;
    checkout.tick();
    expect(checkout.state.deadlineReached, isTrue);
  });
  test('resume GET can return server EXPIRED', () async {
    await checkout.submit();
    checkout.foreground(false);
    repo.detail = (_) async => bookingDetail(status: 'EXPIRED');
    checkout.foreground(true);
    await Future<void>.delayed(Duration.zero);
    expect(checkout.state.booking?.status, BookingStatus.expired);
  });
  test('confirming uses grace deadline, unknown status fails closed', () {
    final b = bookingDetail(
        status: 'PAYMENT_CONFIRMING',
        confirmation: bookingNow.add(const Duration(minutes: 7)));
    expect(b.deadline, b.confirmationDeadline);
    expect(bookingDetail(status: 'FUTURE').status, BookingStatus.unknown);
    expect(bookingDetail(status: 'FUTURE').deadline, isNull);
  });
  test('malformed booking response rejected and money remains exact', () {
    expect(bookingDetail(total: '90071992547409.25').total.minorUnits,
        BigInt.parse('9007199254740925'));
    expect(
        () => BookingDetail.fromJson(bookingDetailMap()..['expiredAt'] = 'bad'),
        throwsFormatException);
    expect(
        () => BookingDetail.fromJson(bookingDetailMap()..['currency'] = 'USD'),
        throwsFormatException);
  });
  test(
      'late detail response cannot replace newer route; duplicate same-ID GET coalesces',
      () async {
    final gate = Completer<BookingDetail>();
    repo.detail =
        (id) => id == 73 ? gate.future : Future.value(bookingDetail(id: id));
    final old = checkout.open(73);
    await checkout.open(73);
    expect(repo.detailCalls, 1);
    await checkout.open(74);
    expect(checkout.state.booking?.id, 74);
    gate.complete(bookingDetail());
    await old;
    expect(checkout.state.booking?.id, 74);
  });
  test(
      'status-read failure retains ID but blocks continuation, without changing server status',
      () async {
    await checkout.submit();
    repo.detail = (_) async =>
        throw const NetworkException(NetworkFailureKind.timeout, 'fixture');
    await checkout.refresh();
    expect(checkout.state.booking?.id, 73);
    expect(checkout.state.booking?.status, BookingStatus.pending);
    expect(checkout.state.error, isA<NetworkException>());
    expect(repo.createCalls, 1);
  });
  test(
      'mismatched successful POST result is uncertain and cannot be blindly resubmitted',
      () async {
    repo.create =
        (_) async => BookingDetail.fromJson(bookingDetailMap(eventId: 99));
    expect(await checkout.submit(), isNull);
    expect(checkout.state.phase, CheckoutPhase.uncertain);
    expect(await checkout.submit(), isNull);
    expect(repo.createCalls, 1);
  });
}

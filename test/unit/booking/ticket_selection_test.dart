import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/features/booking/domain/models/ticket_selection_item.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/ticket_selection_controller.dart';
import '../../support/booking_fixtures.dart';

void main() {
  late FixtureBookingRepository repo;
  late TicketSelectionController controller;
  int? owner;
  setUp(() {
    owner = 1;
    repo = FixtureBookingRepository()
      ..tickets = [
        bookingTicket(),
        bookingTicket(id: 8, stock: 200, price: 250001)
      ];
    controller = TicketSelectionController(repo, () => owner, () => bookingNow);
  });
  tearDown(() => controller.dispose());
  test('F-01 equal window parses, remains unavailable; reversed fails', () {
    final map = bookingTicketMap()..['saleEndTime'] = '2026-11-01T00:00:00';
    expect(BookingTicketType.fromJson(map).availableAt(bookingNow), isFalse);
    map['saleEndTime'] = '2026-10-31T00:00:00';
    expect(() => BookingTicketType.fromJson(map), throwsFormatException);
  });
  for (final entry in {
    'bookable': 'true',
    'currency': 'USD',
    'remainingQuantity': -1,
    'price': -1,
    'name': '',
    'saleStartTime': 'invalid'
  }.entries) {
    test('malformed ${entry.key} fails closed', () {
      expect(
          () => BookingTicketType.fromJson(
              bookingTicketMap()..[entry.key] = entry.value),
          throwsFormatException);
    });
  }
  test('exact decimal subtotal, stock and decrement bounds', () async {
    final map = bookingTicketMap()
      ..['price'] = (decodeLosslessJson('{"price":150000.25}') as Map)['price'];
    repo.tickets = [BookingTicketType.fromJson(map)];
    await controller.openEvent(42);
    for (var i = 0; i < 10; i++) {
      controller.change(7, 1);
    }
    expect(controller.state.count, 5);
    expect(controller.state.total.minorUnits, BigInt.from(75000125));
    for (var i = 0; i < 10; i++) {
      controller.change(7, -1);
    }
    expect(controller.state.quantities, isEmpty);
    expect(await controller.prepareCheckout(), isNull);
  });
  test('100 each/total and multi-type sum', () async {
    await controller.openEvent(42);
    controller.change(7, 1);
    for (var i = 0; i < 105; i++) {
      controller.change(8, 1);
    }
    expect(controller.state.quantities, {7: 1, 8: 99});
    expect(controller.state.count, 100);
    expect(controller.state.total.minorUnits,
        BigInt.from((120000 + 250001 * 99) * 100));
  });
  test('at most 20 distinct types', () async {
    repo.tickets = [for (var id = 1; id <= 21; id++) bookingTicket(id: id)];
    await controller.openEvent(42);
    for (var id = 1; id <= 21; id++) {
      controller.change(id, 1);
    }
    expect(controller.state.quantities.length, 20);
    expect(controller.state.quantities.containsKey(21), isFalse);
  });
  test('sold out, server false, expired, future, equal windows cannot select',
      () async {
    repo.tickets = [
      bookingTicket(stock: 0),
      bookingTicket(id: 8, bookable: false),
      for (final (id, start, end) in [
        (9, '2026-11-01', '2026-11-20'),
        (10, '2026-11-28', '2026-12-01'),
        (11, '2026-11-01', '2026-11-01')
      ])
        BookingTicketType.fromJson(bookingTicketMap(id: id)
          ..['saleStartTime'] = '${start}T00:00:00'
          ..['saleEndTime'] = '${end}T00:00:00')
    ];
    await controller.openEvent(42);
    for (final ticket in repo.tickets) {
      controller.change(ticket.id, 1);
    }
    expect(controller.state.count, 0);
  });
  test('draft preserved on same event, cleared on event switch and abandonment',
      () async {
    await controller.openEvent(42);
    controller.change(7, 1);
    final draft = await controller.prepareCheckout();
    expect(draft?.eventId, 42);
    expect(draft?.ownerId, 1);
    expect(draft?.items.single.ticketTypeId, 7);
    expect(draft?.items.single.quantity, 1);
    await controller.openEvent(42);
    expect(controller.state.draft, same(draft));
    controller.resumeSelection();
    controller.change(7, 1);
    expect(controller.state.count, 2);
    await controller.openEvent(43);
    expect(controller.state.count, 0);
    controller.reset();
    expect(controller.state.eventId, isNull);
  });
  test('price/stock refresh requires review before second Continue', () async {
    await controller.openEvent(42);
    controller.change(7, 1);
    controller.change(7, 1);
    repo.tickets = [bookingTicket(stock: 1, price: 200000)];
    expect(await controller.prepareCheckout(), isNull);
    expect(controller.state.quantities, {7: 1});
    expect(controller.state.notice, isNotNull);
    final draft = await controller.prepareCheckout();
    expect(draft?.estimatedTotal.minorUnits, BigInt.from(20000000));
  });
  test('unavailable refresh removes selection and prevents handoff', () async {
    await controller.openEvent(42);
    controller.change(7, 1);
    repo.tickets = [bookingTicket(bookable: false)];
    expect(await controller.prepareCheckout(), isNull);
    expect(controller.state.count, 0);
  });
  test('duplicate Continue has one pending read and one draft', () async {
    await controller.openEvent(42);
    controller.change(7, 1);
    final pending = Completer<List<BookingTicketType>>();
    repo.fetch = (_) => pending.future;
    final first = controller.prepareCheckout();
    expect(await controller.prepareCheckout(), isNull);
    expect(repo.calls.length, 2);
    pending.complete(repo.tickets);
    expect(await first, isNotNull);
    expect(await controller.prepareCheckout(), isNull);
  });
  test('late event response cannot overwrite newer event', () async {
    final pending = Completer<List<BookingTicketType>>();
    repo.fetch = (id) => id == 42 ? pending.future : Future.value(repo.tickets);
    final old = controller.openEvent(42);
    await controller.openEvent(43);
    pending.complete([]);
    await old;
    expect(controller.state.eventId, 43);
    expect(controller.state.tickets, isNotEmpty);
  });
  test('logout and same-user new session reject stale checkout callback',
      () async {
    await controller.openEvent(42);
    controller.change(7, 1);
    final pending = Completer<List<BookingTicketType>>();
    repo.fetch = (_) => pending.future;
    final old = controller.prepareCheckout();
    owner = null;
    controller.reset();
    owner = 1;
    repo.fetch = null;
    await controller.openEvent(43);
    controller.change(7, 1);
    pending.complete(repo.tickets);
    expect(await old, isNull);
    expect(controller.state.eventId, 43);
    expect(controller.state.draft, isNull);
    expect(await controller.prepareCheckout(), isNotNull);
  });
  test('load errors disable old draft and retry recovers', () async {
    await controller.openEvent(42);
    controller.change(7, 1);
    repo.fetch = (_) async => throw TimeoutException('fixture');
    expect(await controller.prepareCheckout(), isNull);
    expect(controller.state.phase, SelectionPhase.error);
    expect(controller.state.validAt(bookingNow), isFalse);
    repo.fetch = null;
    await controller.openEvent(42, refresh: true);
    expect(controller.state.count, 1);
  });
  test('invalid ID invalidates pending response without API request', () async {
    final pending = Completer<List<BookingTicketType>>();
    repo.fetch = (_) => pending.future;
    final old = controller.openEvent(42);
    await controller.openEvent(0);
    pending.complete(repo.tickets);
    await old;
    expect(controller.state.phase, SelectionPhase.error);
    expect(repo.calls, [42]);
  });
}

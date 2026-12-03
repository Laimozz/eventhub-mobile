import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/features/tickets/domain/models/electronic_ticket.dart';
import '../../support/ticket_fixtures.dart';

void main() {
  test('exact price, UTC event dates and backend ticket code', () {
    final t = ElectronicTicket.fromJson(electronicTicketJson());
    expect(t.unitPrice.minorUnits, BigInt.from(12500025));
    expect(t.event.startTime, ticketNow);
    expect(t.ticketCode, fixtureCode);
    expect(t.ticketCode, isNot(t.qrToken));
    expect(t.eligibleAt(ticketNow), isTrue);
    expect(t.eligibleAt(t.event.endTime), isFalse);
  });
  for (final status in ['USED', 'CANCELED', 'CANCELLED', 'FUTURE']) {
    test('$status never offers active QR even if server flag true', () {
      final t = ElectronicTicket.fromJson(
          electronicTicketJson(status: status)..['canCheckIn'] = true);
      expect(t.eligibleAt(ticketNow), isFalse);
    });
  }
  for (final code in [
    null,
    '',
    ' $fixtureCode',
    '$fixtureCode ',
    'legacy-uuid',
    '{"ticketId":1}'
  ]) {
    test('missing/unsupported code rejected: $code', () {
      expect(
          ElectronicTicket.fromJson(
                  electronicTicketJson()..['ticketCode'] = code)
              .eligibleAt(ticketNow),
          isFalse);
    });
  }
  for (final field in [
    'id',
    'bookingId',
    'unitPrice',
    'event',
    'canCheckIn',
    'status'
  ]) {
    test('required $field cannot be fabricated', () {
      expect(
          () =>
              ElectronicTicket.fromJson(electronicTicketJson()..remove(field)),
          throwsFormatException);
    });
  }
  test('check-in and event cancellation suppress QR', () {
    final json = electronicTicketJson()
      ..['checkedInAt'] = ticketNow.toIso8601String();
    expect(ElectronicTicket.fromJson(json).eligibleAt(ticketNow), isFalse);
    json['checkedInAt'] = null;
    (json['event'] as Map)['status'] = 'CANCELED';
    expect(ElectronicTicket.fromJson(json).eligibleAt(ticketNow), isFalse);
  });
  test('page metadata and supported filters', () {
    final json = {
      'items': [electronicTicketJson()],
      'page': 0,
      'size': 20,
      'totalElements': 21,
      'totalPages': 2
    };
    expect(TicketPage.fromJson(json).hasNext, isTrue);
    expect(TicketFilter.values.map((v) => v.apiValue), ['VALID', 'USED', null]);
    json['items'] = [electronicTicketJson(), electronicTicketJson()];
    expect(() => TicketPage.fromJson(json), throwsFormatException);
  });
}

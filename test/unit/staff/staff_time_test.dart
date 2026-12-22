import 'package:eventhub_mobile/core/utils/date_time_formatter.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_assigned_event.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_event_detail.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_check_in_result.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_ticket_item.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/staff_fixtures.dart';
import '../../support/manual_lookup_fixtures.dart';
import '../../support/scanner_fixtures.dart';

void main() {
  test('event 36 UTC list and native detail display the same instant', () {
    final list = StaffAssignedEvent.fromJson({
      ...staffJson(),
      'startTime': '2026-12-22T18:20:00',
      'endTime': '2026-12-23T06:20:00',
    });
    final detail = StaffEventDetail.fromJson({
      ...staffDetailJson(),
      'startTime': '2026-12-22T18:20:00',
      'endTime': '2026-12-23T06:20:00',
    });
    expect(detail.startTime, list.startTime);
    expect(detail.endTime, list.endTime);
    expect(formatGmt7(detail.startTime), '23/12/2026 01:20');
  });

  test('explicit UTC and offsets are respected; precision is preserved', () {
    final expected = DateTime.utc(2026, 12, 22, 18, 20, 0, 123, 456);
    for (final value in [
      '2026-12-22T18:20:00.123456',
      '2026-12-23T01:20:00.123456+07:00',
      '2026-12-22T18:20:00.123456Z',
    ]) {
      expect(parseBackendUtc(value), expected);
    }
    expect(() => parseBackendUtc('2026-02-30T01:20:00'), throwsFormatException);
  });

  test('ticket native timestamp agrees with UTC check-in result', () {
    final ticket = StaffTicketItem.fromJson({
      ...ticketJson(status: 'USED'),
      'checkedInAt': '2026-12-22T18:20:00',
    });
    final result = StaffCheckInResult.fromJson({
      ...checkInJson(),
      'checkedInAt': '2026-12-22T18:20:00',
    });
    expect(ticket.checkedInAt, result.checkedInAt);
    expect(StaffTicketItem.fromJson(ticketJson()).checkedInAt, isNull);
  });
}

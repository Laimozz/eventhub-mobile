import 'dart:convert';
import 'dart:io';

import 'package:eventhub_mobile/core/utils/date_time_formatter.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_assigned_event.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_event_detail.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_ticket_stats.dart';
import 'package:flutter_test/flutter_test.dart';

// Replay of archived corrected-backend GET responses, NOT a fresh live GET.
void main() {
  dynamic captured(String name) => jsonDecode(
      File('../local-qa-checkin/f03-runtime/$name.json').readAsStringSync());

  test('archived F03 list/detail preserve UTC and cross midnight once in GMT+7',
      () {
    final detail = StaffEventDetail.fromJson(captured('detail'));
    final list = (captured('list') as List)
        .map((item) => StaffAssignedEvent.fromJson(item))
        .singleWhere((event) => event.eventId == detail.eventId);
    expect(list.startTime, detail.startTime);
    expect(list.endTime, detail.endTime);
    expect(list.assignedAt, detail.assignedAt);
    expect(list.startTime, DateTime.utc(2026, 11, 27, 16, 30, 33));
    expect(list.endTime, DateTime.utc(2026, 11, 27, 18, 30, 33));
    expect(formatGmt7(list.startTime), '27/11/2026 23:30');
    expect(formatGmt7(detail.endTime), '28/11/2026 01:30');
  });

  test('archived F03 staff counters decode without synthetic rate conversion',
      () {
    final stats = StaffTicketStats.fromJson(captured('stats'));
    expect(stats.totalTickets, 1);
    expect(stats.checkedInTickets, 1);
    expect(stats.remainingTickets, 0);
    expect(stats.checkInRate, 100);
    expect(stats.progress, 1);
  });
}

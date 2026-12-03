import 'package:eventhub_mobile/features/staff/domain/models/staff_ticket_item.dart';
import 'package:dio/dio.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_check_in_result.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_event_detail.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_ticket_stats.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_assigned_event.dart';
import 'package:eventhub_mobile/features/staff/domain/repositories/staff_repository.dart';

Map<String, dynamic> staffJson({int id = 42, String status = 'ACTIVE'}) => {
      'assignmentId': 99,
      'eventId': id,
      'eventName': 'QA Staff Event $id',
      'startTime': '2026-11-27T10:00:00',
      'endTime': '2026-11-27T14:00:00',
      'assignedAt': '2026-11-26T10:00:00',
      'eventStatus': 'ONGOING',
      'staffStatus': status,
      'totalTickets': 10,
      'checkedInTickets': 3,
      'venueCity': 'Hà Nội',
      'venueAddress': 'QA venue',
      'organizerName': 'QA Organizer',
    };

class FixtureStaffRepository implements StaffRepository {
  @override
  Future<StaffTicketPage> tickets(int id, StaffTicketFilter filter,
          {CancelToken? cancelToken}) async =>
      StaffTicketPage.fromJson({
        'items': [],
        'page': filter.page,
        'size': 20,
        'totalElements': 0,
        'totalPages': 0
      });
  @override
  Future<List<StaffCustomer>> customers(int id,
          {CancelToken? cancelToken}) async =>
      [];
  @override
  Future<List<StaffTicketType>> ticketTypes(int id,
          {CancelToken? cancelToken}) async =>
      [];
  Future<StaffCheckInResult> Function(int, String)? submit;
  final submissions = <(int, String)>[];
  @override
  Future<StaffCheckInResult> checkIn(int id, String code,
      {CancelToken? cancelToken}) {
    submissions.add((id, code));
    return submit?.call(id, code) ??
        Future.error(StateError('No check-in fixture configured'));
  }

  Future<StaffEventDetail> Function(int)? detail;
  Future<StaffTicketStats> Function(int)? stats;
  final detailIds = <int>[];
  final statsIds = <int>[];
  final detailTokens = <CancelToken?>[];
  @override
  Future<StaffEventDetail> eventDetail(int id, {CancelToken? cancelToken}) {
    detailIds.add(id);
    detailTokens.add(cancelToken);
    return detail?.call(id) ??
        Future.value(StaffEventDetail.fromJson(staffDetailJson(id: id)));
  }

  @override
  Future<StaffTicketStats> ticketStats(int id, {CancelToken? cancelToken}) {
    statsIds.add(id);
    return stats?.call(id) ??
        Future.value(StaffTicketStats.fromJson(staffStatsJson()));
  }

  FixtureStaffRepository({this.load});
  final Future<List<StaffAssignedEvent>> Function(StaffEventFilter)? load;
  final filters = <StaffEventFilter>[];
  final tokens = <CancelToken?>[];
  @override
  Future<List<StaffAssignedEvent>> assignedEvents(
      {StaffEventFilter filter = const StaffEventFilter(),
      CancelToken? cancelToken}) {
    filters.add(filter);
    tokens.add(cancelToken);
    return load?.call(filter) ?? Future.value(const []);
  }
}

Map<String, dynamic> staffDetailJson({int id = 42}) => {
      ...staffJson(id: id),
      'venueCapacity': 100,
      'description': 'QA event description',
    }..removeWhere((key, _) =>
        ['assignmentId', 'totalTickets', 'checkedInTickets'].contains(key));
Map<String, dynamic> staffStatsJson() => {
      'totalTickets': 1000,
      'checkedInTickets': 742,
      'remainingTickets': 250,
      'checkInRate': 74.2
    };

import '../models/staff_ticket_item.dart';
import 'package:dio/dio.dart';
import '../models/staff_assigned_event.dart';
import '../models/staff_event_detail.dart';
import '../models/staff_ticket_stats.dart';
import '../models/staff_check_in_result.dart';

abstract interface class StaffRepository {
  Future<StaffTicketPage> tickets(int eventId, StaffTicketFilter filter,
      {CancelToken? cancelToken});
  Future<List<StaffCustomer>> customers(int eventId,
      {CancelToken? cancelToken});
  Future<List<StaffTicketType>> ticketTypes(int eventId,
      {CancelToken? cancelToken});
  Future<StaffCheckInResult> checkIn(int eventId, String ticketCode,
      {CancelToken? cancelToken});
  Future<StaffEventDetail> eventDetail(int eventId, {CancelToken? cancelToken});
  Future<StaffTicketStats> ticketStats(int eventId, {CancelToken? cancelToken});
  Future<List<StaffAssignedEvent>> assignedEvents(
      {StaffEventFilter filter = const StaffEventFilter(),
      CancelToken? cancelToken});
}

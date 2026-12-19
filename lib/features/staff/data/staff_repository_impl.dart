import '../domain/models/staff_ticket_item.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/qr_payload_parser.dart';
import '../domain/models/staff_assigned_event.dart';
import '../domain/models/staff_event_detail.dart';
import '../domain/models/staff_ticket_stats.dart';
import '../domain/models/staff_check_in_result.dart';
import '../domain/repositories/staff_repository.dart';
import 'staff_api_service.dart';

final staffRepositoryProvider = Provider<StaffRepository>((ref) =>
    StaffRepositoryImpl(StaffApiService(ref.watch(apiClientProvider))));

class StaffRepositoryImpl implements StaffRepository {
  const StaffRepositoryImpl(this.api);
  final StaffApiService api;
  @override
  Future<StaffTicketPage> tickets(int eventId, StaffTicketFilter filter,
      {CancelToken? cancelToken}) async {
    final raw = await api.lookup(eventId, 'tickets', filter.query, cancelToken);
    final page = StaffTicketPage.fromJson(raw as Map<String, dynamic>);
    if (page.page != filter.page) {
      throw const FormatException('Mismatched page');
    }
    return page;
  }

  @override
  Future<List<StaffCustomer>> customers(int eventId,
          {CancelToken? cancelToken}) async =>
      List.unmodifiable(
          (await api.lookup(eventId, 'customers', {}, cancelToken) as List)
              .map((e) => StaffCustomer.fromJson(e as Map<String, dynamic>)));
  @override
  Future<List<StaffTicketType>> ticketTypes(int eventId,
          {CancelToken? cancelToken}) async =>
      List.unmodifiable(
          (await api.lookup(eventId, 'ticket-types', {}, cancelToken) as List)
              .map((e) => StaffTicketType.fromJson(e as Map<String, dynamic>)));
  @override
  Future<StaffCheckInResult> checkIn(int eventId, String ticketCode,
      {CancelToken? cancelToken}) async {
    final result = StaffCheckInResult.fromJson(
        await api.checkIn(eventId, ticketCode, cancelToken));
    // UUID scans resolve to the canonical EH code in the backend response.
    if (QrPayloadParser.classify(ticketCode) == QrPayloadKind.ticketCode &&
        result.ticketCode != ticketCode) {
      throw const FormatException('Mismatched check-in response');
    }
    return result;
  }

  @override
  Future<StaffEventDetail> eventDetail(int eventId,
      {CancelToken? cancelToken}) async {
    final detail =
        StaffEventDetail.fromJson(await api.eventDetail(eventId, cancelToken));
    if (detail.eventId != eventId) {
      throw const FormatException('Mismatched staff event');
    }
    return detail;
  }

  @override
  Future<StaffTicketStats> ticketStats(int eventId,
          {CancelToken? cancelToken}) async =>
      StaffTicketStats.fromJson(await api.ticketStats(eventId, cancelToken));
  @override
  Future<List<StaffAssignedEvent>> assignedEvents(
      {StaffEventFilter filter = const StaffEventFilter(),
      CancelToken? cancelToken}) async {
    final raw = await api.assignedEvents(filter, cancelToken);
    if (raw is! List) throw const FormatException('Invalid staff list');
    final items = raw.map((item) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Invalid staff event');
      }
      return StaffAssignedEvent.fromJson(item);
    }).toList();
    if (items.map((e) => e.assignmentId).toSet().length != items.length) {
      throw const FormatException('Duplicate assignments');
    }
    return List.unmodifiable(items);
  }
}

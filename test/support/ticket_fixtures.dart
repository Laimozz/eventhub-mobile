import 'package:dio/dio.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/features/tickets/domain/models/electronic_ticket.dart';
import 'package:eventhub_mobile/features/tickets/domain/repositories/ticket_repository.dart';

final ticketNow = DateTime.utc(2026, 11, 26, 12);
const fixtureCode = 'EH0123456789abcdef0123456789ABCDEF';
Map<String, dynamic> electronicTicketJson(
        {int id = 1, String status = 'VALID'}) =>
    {
      'id': id,
      'bookingId': 73,
      'ticketCode': fixtureCode,
      'qrToken': 'legacy-uuid-must-not-be-encoded',
      'status': status,
      'ticketTypeName': 'Standard',
      'unitPrice': JsonNumber('125000.25'),
      'ownerName': 'QA Customer',
      'checkedInAt': null,
      'canCheckIn': status == 'VALID',
      'event': {
        'id': 42,
        'name': 'QA Music Festival',
        'status': 'APPROVED',
        'city': 'Hồ Chí Minh',
        'address': 'QA Venue',
        'thumbnailImageUrl': null,
        'startTime': ticketNow.toIso8601String(),
        'endTime': ticketNow.add(const Duration(hours: 2)).toIso8601String()
      }
    };
TicketPage ticketPage({String status = 'VALID', int page = 0, int pages = 1}) =>
    TicketPage([
      ElectronicTicket.fromJson(
          electronicTicketJson(id: page + 1, status: status))
    ], page, 20, pages, pages);

class FixtureTicketRepository implements TicketRepository {
  final calls =
      <({int page, TicketFilter filter, int? bookingId, CancelToken? token})>[];
  Future<TicketPage> Function(int, TicketFilter)? respond;
  @override
  Future<TicketPage> list(
      {int page = 0,
      TicketFilter filter = TicketFilter.valid,
      int? bookingId,
      CancelToken? cancelToken}) {
    calls.add(
        (page: page, filter: filter, bookingId: bookingId, token: cancelToken));
    return respond?.call(page, filter) ?? Future.value(ticketPage());
  }
}

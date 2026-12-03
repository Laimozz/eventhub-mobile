import 'package:dio/dio.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_ticket_item.dart';
import 'staff_fixtures.dart';
import 'scanner_fixtures.dart';

Map<String, dynamic> ticketJson({String status = 'VALID', int id = 1}) => {
      'ticketId': id,
      'ticketCode': qaCode,
      'status': status,
      'checkedInAt': null,
      'customerId': 13,
      'customerName': 'QA Customer',
      'customerEmail': 'qa@example.test',
      'customerPhone': null,
      'ticketTypeId': 3,
      'ticketTypeName': 'QA Standard',
      'ticketPrice': 125000,
      'checkedInByName': null
    };
StaffTicketPage ticketPage(
        {int page = 0, String status = 'VALID', bool empty = false}) =>
    StaffTicketPage.fromJson({
      'items': empty ? [] : [ticketJson(status: status)],
      'page': page,
      'size': 20,
      'totalElements': empty ? 0 : 21,
      'totalPages': empty ? 0 : 2
    });

class LookupRepo extends FixtureStaffRepository {
  final queries = <(int, StaffTicketFilter)>[];
  final lookupTokens = <CancelToken?>[];
  Future<StaffTicketPage> Function(int, StaffTicketFilter)? getPage;
  @override
  Future<StaffTicketPage> tickets(int id, StaffTicketFilter filter,
      {CancelToken? cancelToken}) {
    queries.add((id, filter));
    lookupTokens.add(cancelToken);
    return getPage?.call(id, filter) ??
        Future.value(ticketPage(page: filter.page));
  }

  @override
  Future<List<StaffCustomer>> customers(int id,
          {CancelToken? cancelToken}) async =>
      [
        StaffCustomer.fromJson({
          'id': 13,
          'fullName': 'QA Customer',
          'email': 'qa@example.test',
          'phone': null,
          'ticketCount': 21
        })
      ];
  @override
  Future<List<StaffTicketType>> ticketTypes(int id,
          {CancelToken? cancelToken}) async =>
      [
        StaffTicketType.fromJson(
            {'id': 3, 'name': 'QA Standard', 'price': 125000, 'quantity': 21})
      ];
}

import '../../../../core/network/lossless_money_json.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/date_time_formatter.dart';

int staffInt(Object? v, {int min = 0}) {
  if (v is! int || v < min) {
    throw const FormatException('Invalid staff integer');
  }
  return v;
}

String staffText(Object? v) {
  if (v is! String) throw const FormatException('Invalid staff text');
  return v;
}

String? staffOptional(Object? v) => v == null ? null : staffText(v);

class StaffTicketItem {
  StaffTicketItem.fromJson(Map<String, dynamic> j)
      : ticketId = staffInt(j['ticketId'], min: 1),
        ticketCode = staffText(j['ticketCode']),
        status = staffText(j['status']),
        customerId = staffInt(j['customerId'], min: 1),
        customerName = staffOptional(j['customerName']),
        customerEmail = staffOptional(j['customerEmail']),
        customerPhone = staffOptional(j['customerPhone']),
        ticketTypeId = staffInt(j['ticketTypeId'], min: 1),
        ticketTypeName = staffText(j['ticketTypeName']),
        ticketPrice = moneyFromJson(j['ticketPrice']),
        checkedInByName = staffOptional(j['checkedInByName']),
        checkedInAt = j['checkedInAt'] == null
            ? null
            : parseBackendUtc(staffText(j['checkedInAt']));
  final int ticketId, customerId, ticketTypeId;
  final String ticketCode, status, ticketTypeName;
  final String? customerName, customerEmail, customerPhone, checkedInByName;
  final Money ticketPrice;
  final DateTime? checkedInAt;
  bool get canConfirm => status == 'VALID';
}

class StaffCustomer {
  StaffCustomer.fromJson(Map<String, dynamic> j)
      : id = staffInt(j['id'], min: 1),
        fullName = staffOptional(j['fullName']),
        email = staffOptional(j['email']),
        phone = staffOptional(j['phone']),
        ticketCount = staffInt(j['ticketCount']);
  final int id, ticketCount;
  final String? fullName, email, phone;
  bool matches(String q) =>
      '$fullName $email $phone'.toLowerCase().contains(q.trim().toLowerCase());
}

class StaffTicketType {
  StaffTicketType.fromJson(Map<String, dynamic> j)
      : id = staffInt(j['id'], min: 1),
        name = staffText(j['name']),
        price = moneyFromJson(j['price']),
        quantity = staffInt(j['quantity']);
  final int id, quantity;
  final String name;
  final Money price;
}

class StaffTicketFilter {
  const StaffTicketFilter(
      {this.customerId, this.ticketTypeId, this.status, this.page = 0});
  final int? customerId, ticketTypeId;
  final String? status;
  final int page;
  Map<String, dynamic> get query {
    staffInt(page);
    if (customerId != null) staffInt(customerId, min: 1);
    if (ticketTypeId != null) staffInt(ticketTypeId, min: 1);
    if (status != null && !['VALID', 'USED', 'CANCELLED'].contains(status)) {
      throw const FormatException('Invalid ticket filter');
    }
    return {
      'page': page,
      'size': 20,
      if (customerId != null) 'customerId': customerId,
      if (ticketTypeId != null) 'ticketTypeId': ticketTypeId,
      if (status != null) 'status': status
    };
  }
}

class StaffTicketPage {
  StaffTicketPage.fromJson(Map<String, dynamic> j)
      : items = List.unmodifiable((j['items'] as List)
            .map((e) => StaffTicketItem.fromJson(e as Map<String, dynamic>))),
        page = staffInt(j['page']),
        size = staffInt(j['size'], min: 1),
        totalElements = staffInt(j['totalElements']),
        totalPages = staffInt(j['totalPages']) {
    if (size > 200 ||
        items.length > size ||
        items.map((e) => e.ticketId).toSet().length != items.length) {
      throw const FormatException('Invalid ticket page');
    }
  }
  final List<StaffTicketItem> items;
  final int page, size, totalElements, totalPages;
  bool get hasNext => page + 1 < totalPages;
}

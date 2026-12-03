import '../../../../core/network/lossless_money_json.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/utils/money.dart';

enum TicketStatus { valid, used, canceled, unknown }

enum TicketFilter { valid, used, all }

extension TicketFilterValue on TicketFilter {
  String? get apiValue => switch (this) {
        TicketFilter.valid => 'VALID',
        TicketFilter.used => 'USED',
        TicketFilter.all => null,
      };
  String get label => switch (this) {
        TicketFilter.valid => 'Vé chưa sử dụng',
        TicketFilter.used => 'Đã check-in',
        TicketFilter.all => 'Tất cả',
      };
}

Map<String, dynamic> ticketObject(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Invalid ticket object');
  }
  return value;
}

int _integer(Object? value, {int minimum = 1}) {
  if (value is! int || value < minimum) {
    throw const FormatException('Invalid ticket integer');
  }
  return value;
}

String _text(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('Invalid ticket text');
  }
  return value;
}

String? _optionalText(Object? value) {
  if (value != null && value is! String) {
    throw const FormatException('Invalid optional text');
  }
  return value as String?;
}

class TicketEvent {
  TicketEvent(Map<String, dynamic> json)
      : id = _integer(json['id']),
        name = _text(json['name']),
        status = _text(json['status']),
        city = _text(json['city']),
        address = _text(json['address']),
        imageUrl = _optionalText(json['thumbnailImageUrl']),
        startTime = parseBackendUtc(_text(json['startTime'])),
        endTime = parseBackendUtc(_text(json['endTime']));
  final int id;
  final String name, status, city, address;
  final String? imageUrl;
  final DateTime startTime, endTime;
}

class ElectronicTicket {
  ElectronicTicket.fromJson(Map<String, dynamic> json)
      : id = _integer(json['id']),
        bookingId = _integer(json['bookingId']),
        ticketCode = _optionalText(json['ticketCode']),
        qrToken = _optionalText(json['qrToken']),
        rawStatus = _text(json['status']),
        typeName = _text(json['ticketTypeName']),
        ownerName = _text(json['ownerName']),
        unitPrice = moneyFromJson(json['unitPrice']),
        checkedInAt = json['checkedInAt'] == null
            ? null
            : parseBackendUtc(_text(json['checkedInAt'])),
        canCheckIn = _eligibility(json['canCheckIn']),
        event = TicketEvent(ticketObject(json['event'])) {
    if (unitPrice.minorUnits.isNegative) {
      throw const FormatException('Negative ticket price');
    }
  }
  final int id, bookingId;
  final String? ticketCode, qrToken;
  final String rawStatus, typeName, ownerName;
  final Money unitPrice;
  final DateTime? checkedInAt;
  final bool canCheckIn;
  final TicketEvent event;
  TicketStatus get status => switch (rawStatus) {
        'VALID' => TicketStatus.valid,
        'USED' => TicketStatus.used,
        'CANCELED' || 'CANCELLED' => TicketStatus.canceled,
        _ => TicketStatus.unknown,
      };
  static bool _eligibility(Object? value) {
    if (value is! bool) {
      throw const FormatException('Missing ticket eligibility');
    }
    return value;
  }

  bool eligibleAt(DateTime now) =>
      canCheckIn &&
      status == TicketStatus.valid &&
      checkedInAt == null &&
      {'APPROVED', 'ONGOING'}.contains(event.status) &&
      event.endTime.isAfter(now.toUtc()) &&
      RegExp(r'^EH[0-9a-fA-F]{32}$').hasMatch(ticketCode ?? '');
}

class TicketPage {
  const TicketPage(
      this.items, this.page, this.size, this.totalElements, this.totalPages);
  factory TicketPage.fromJson(Map<String, dynamic> json) {
    final input = json['items'];
    if (input is! List) throw const FormatException('Invalid ticket list');
    final items =
        input.map((v) => ElectronicTicket.fromJson(ticketObject(v))).toList();
    final page = _integer(json['page'], minimum: 0),
        size = _integer(json['size']);
    final total = _integer(json['totalElements'], minimum: 0),
        pages = _integer(json['totalPages'], minimum: 0);
    if (size > 50 ||
        items.length > size ||
        items.map((t) => t.id).toSet().length != items.length) {
      throw const FormatException('Invalid ticket page');
    }
    return TicketPage(List.unmodifiable(items), page, size, total, pages);
  }
  final List<ElectronicTicket> items;
  final int page, size, totalElements, totalPages;
  bool get hasNext => page + 1 < totalPages;
}

import '../../../../core/network/lossless_money_json.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/utils/money.dart';

enum BookingStatus {
  pending,
  paid,
  expired,
  cancelled,
  confirming,
  review,
  unknown
}

BookingStatus bookingStatus(Object? value) => switch (value) {
      'PENDING' => BookingStatus.pending,
      'PAID' => BookingStatus.paid,
      'EXPIRED' => BookingStatus.expired,
      'CANCELLED' || 'CANCELED' => BookingStatus.cancelled,
      'PAYMENT_CONFIRMING' => BookingStatus.confirming,
      'PAYMENT_REVIEW' => BookingStatus.review,
      _ => BookingStatus.unknown,
    };
int positiveId(Object? value) {
  if (value is! int || value <= 0) {
    throw const FormatException('Invalid booking ID');
  }
  return value;
}

String requiredText(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('Invalid booking text');
  }
  return value;
}

Map<String, dynamic> bookingMap(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Invalid booking object');
  }
  return value;
}

Money bookingMoney(Object? value) {
  final money = moneyFromJson(value);
  if (money.minorUnits.isNegative) {
    throw const FormatException('Negative booking amount');
  }
  return money;
}

class BookingLine {
  const BookingLine(this.ticketTypeId, this.name, this.quantity, this.unitPrice,
      this.subtotal,
      {this.tickets = const []});
  final List<BookingIssuedTicket> tickets;
  final int ticketTypeId, quantity;
  final String name;
  final Money unitPrice, subtotal;
  factory BookingLine.fromJson(Map<String, dynamic> json) {
    final q = positiveId(json['quantity']);
    if (q > 100) throw const FormatException('Invalid booking quantity');
    return BookingLine(
        positiveId(json['ticketTypeId']),
        requiredText(json['ticketTypeName']),
        q,
        bookingMoney(json['unitPrice']),
        bookingMoney(json['subtotal']),
        tickets: json['tickets'] == null
            ? const []
            : List.unmodifiable((json['tickets'] as List)
                .map((v) => BookingIssuedTicket(bookingMap(v)))));
  }
}

class BookingSummary {
  BookingSummary(Map<String, dynamic> json)
      : event = BookingEvent(bookingMap(json['event'])),
        id = positiveId(json['id']),
        eventId = positiveId(bookingMap(json['event'])['id']),
        eventName = requiredText(bookingMap(json['event'])['name']),
        status = bookingStatus(json['status']),
        total = bookingMoney(json['totalAmount']),
        createdAt = parseBackendUtc(requiredText(json['createdAt'])),
        expiredAt = parseBackendUtc(requiredText(json['expiredAt'])),
        confirmationDeadline = json['paymentConfirmationDeadline'] == null
            ? null
            : parseBackendUtc(
                requiredText(json['paymentConfirmationDeadline'])) {
    if (json['currency'] != 'VND') {
      throw const FormatException('Unsupported booking currency');
    }
  }
  final int id, eventId;
  final BookingEvent event;
  final String eventName;
  final BookingStatus status;
  final Money total;
  final DateTime createdAt, expiredAt;
  final DateTime? confirmationDeadline;
  DateTime? get deadline => status == BookingStatus.pending
      ? expiredAt
      : status == BookingStatus.confirming
          ? confirmationDeadline
          : null;
}

class BookingDetail extends BookingSummary {
  BookingDetail.fromJson(Map<String, dynamic> json)
      : items = _items(json['items']),
        payments = _payments(json['payments']),
        super(json) {
    if (json['payments'] is! List) {
      throw const FormatException('Invalid booking payments');
    }
  }
  final List<BookingLine> items;
  final List<BookingPayment> payments;
  static List<BookingPayment> _payments(Object? value) {
    if (value is! List) throw const FormatException('Invalid booking payments');
    return List.unmodifiable(value.map((p) => BookingPayment(bookingMap(p))));
  }

  static List<BookingLine> _items(Object? input) {
    if (input is! List || input.isEmpty || input.length > 20) {
      throw const FormatException('Invalid booking items');
    }
    final result =
        input.map((v) => BookingLine.fromJson(bookingMap(v))).toList();
    if (result.map((e) => e.ticketTypeId).toSet().length != result.length ||
        result.fold(0, (n, t) => n + t.quantity) > 100) {
      throw const FormatException('Invalid booking item limits');
    }
    return List.unmodifiable(result);
  }
}

class BookingPayment {
  BookingPayment(Map<String, dynamic> json)
      : amount = json['amount'] == null ? null : bookingMoney(json['amount']),
        createdAt = optionalBookingTime(json['createdAt']),
        paidAt = optionalBookingTime(json['paidAt']),
        gatewayTransactionId =
            optionalBookingText(json['gatewayTransactionId']),
        responseCode = optionalBookingText(json['responseCode']),
        id = positiveId(json['id']),
        transactionId = requiredText(json['transactionId']),
        method = requiredText(json['paymentMethod']),
        status = requiredText(json['status']);
  final int id;
  final String transactionId, method, status;
  final Money? amount;
  final DateTime? createdAt, paidAt;
  final String? gatewayTransactionId, responseCode;
}

class BookingHistoryPage {
  BookingHistoryPage.fromJson(Map<String, dynamic> json)
      : items = _items(json['items']),
        page = _page(json['page']),
        size = positiveId(json['size']),
        totalElements = _page(json['totalElements']),
        totalPages = _page(json['totalPages']) {
    if (size > 50 ||
        items.length > size ||
        items.map((b) => b.id).toSet().length != items.length) {
      throw const FormatException('Invalid history page');
    }
  }
  final List<BookingSummary> items;
  final int page, size, totalElements, totalPages;
  bool get hasNext => page + 1 < totalPages;
  static int _page(Object? v) {
    if (v is! int || v < 0) throw const FormatException('Invalid page');
    return v;
  }

  static List<BookingSummary> _items(Object? v) {
    if (v is! List) throw const FormatException('Invalid history');
    return List.unmodifiable(v.map((i) => BookingSummary(bookingMap(i))));
  }
}

String? optionalBookingText(Object? value) {
  if (value == null) return null;
  if (value is! String) {
    throw const FormatException('Invalid optional booking text');
  }
  return value;
}

DateTime? optionalBookingTime(Object? value) =>
    value == null ? null : parseBackendUtc(requiredText(value));

class BookingEvent {
  BookingEvent(Map<String, dynamic> json)
      : imageUrl = optionalBookingText(json['thumbnailImageUrl']),
        status = optionalBookingText(json['status']),
        city = optionalBookingText(json['city']),
        address = optionalBookingText(json['address']),
        startTime = optionalBookingTime(json['startTime']),
        endTime = optionalBookingTime(json['endTime']);
  final String? imageUrl, status, city, address;
  final DateTime? startTime, endTime;
}

/// Booking TicketInfo has no canCheckIn: historical text only, never QR.
class BookingIssuedTicket {
  BookingIssuedTicket(Map<String, dynamic> json)
      : id = positiveId(json['id']),
        code = optionalBookingText(json['ticketCode']),
        status = requiredText(json['status']),
        checkedInAt = optionalBookingTime(json['checkedInAt']);
  final int id;
  final String? code;
  final String status;
  final DateTime? checkedInAt;
}

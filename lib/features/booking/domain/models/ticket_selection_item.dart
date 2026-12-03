import '../../../../core/network/lossless_money_json.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/utils/money.dart';

/// BookingResponses.TicketTypeInfo; deliberately no public salesStatus field.
final class BookingTicketType {
  const BookingTicketType(
      {required this.id,
      required this.name,
      required this.price,
      required this.remainingQuantity,
      required this.bookable,
      required this.saleStartTime,
      required this.saleEndTime,
      this.description,
      this.imageUrl});
  final int id, remainingQuantity;
  final String name;
  final String? description, imageUrl;
  final Money price;
  final bool bookable;
  final DateTime saleStartTime, saleEndTime;
  factory BookingTicketType.fromJson(Map<String, dynamic> json) {
    if (json['id'] is! int ||
        (json['id'] as int) <= 0 ||
        json['name'] is! String ||
        (json['name'] as String).trim().isEmpty ||
        json['currency'] != 'VND' ||
        json['remainingQuantity'] is! int ||
        (json['remainingQuantity'] as int) < 0 ||
        json['bookable'] is! bool ||
        json['saleStartTime'] is! String ||
        json['saleEndTime'] is! String ||
        (json['description'] != null && json['description'] is! String) ||
        (json['imageUrl'] != null && json['imageUrl'] is! String)) {
      throw const FormatException('Invalid booking ticket type');
    }
    final start = parseBackendUtc(json['saleStartTime'] as String),
        end = parseBackendUtc(json['saleEndTime'] as String);
    final price = moneyFromJson(json['price']);
    if (end.isBefore(start) || price.minorUnits.isNegative) {
      throw const FormatException('Invalid ticket price/window');
    }
    return BookingTicketType(
        id: json['id'] as int,
        name: json['name'] as String,
        price: price,
        remainingQuantity: json['remainingQuantity'] as int,
        bookable: json['bookable'] as bool,
        saleStartTime: start,
        saleEndTime: end,
        description: json['description'] as String?,
        imageUrl: json['imageUrl'] as String?);
  }
  bool availableAt(DateTime now) =>
      bookable &&
      remainingQuantity > 0 &&
      !now.isBefore(saleStartTime) &&
      now.isBefore(saleEndTime);
}

final class TicketSelectionItem {
  const TicketSelectionItem(this.ticketTypeId, this.quantity);
  final int ticketTypeId, quantity;
}

/// In-memory handoff only. No booking/reservation exists and no price is sent
/// as authority. TASK-012 consumes IDs/quantities and revalidates on creation.
final class BookingDraft {
  BookingDraft(
      {required this.ownerId,
      required this.eventId,
      required List<TicketSelectionItem> items,
      required this.estimatedTotal})
      : items = List.unmodifiable(items);
  final int ownerId, eventId;
  final List<TicketSelectionItem> items;
  final Money estimatedTotal;
}

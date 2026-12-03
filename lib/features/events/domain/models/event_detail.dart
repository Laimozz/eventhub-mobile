import '../../../../core/network/lossless_money_json.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/utils/money.dart';
import 'event_summary.dart';

EventSalesStatus publicSalesStatus(Object? value) => switch (value) {
      'ON_SALE' => EventSalesStatus.onSale,
      'SOLD_OUT' => EventSalesStatus.soldOut,
      'NOT_ON_SALE' => EventSalesStatus.notOnSale,
      'SALES_ENDED' => EventSalesStatus.salesEnded,
      _ => EventSalesStatus.unavailable,
    };
String? _optionalText(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value != null && value is! String) throw FormatException('Invalid $key');
  return value as String?;
}

/// Public information only. Separate from TASK-011's booking ticket DTO.
final class PublicTicketType {
  const PublicTicketType(
      {required this.id,
      required this.name,
      required this.price,
      required this.remainingQuantity,
      required this.saleStartTime,
      required this.saleEndTime,
      required this.salesStatus,
      this.description});
  final int id, remainingQuantity;
  final String name;
  final String? description;
  final Money price;
  final DateTime saleStartTime, saleEndTime;
  final EventSalesStatus salesStatus;
  factory PublicTicketType.fromJson(Map<String, dynamic> json) {
    if (json['id'] is! int ||
        (json['id'] as int) <= 0 ||
        json['name'] is! String ||
        (json['name'] as String).trim().isEmpty ||
        json['remainingQuantity'] is! int ||
        (json['remainingQuantity'] as int) < 0 ||
        json['saleStartTime'] is! String ||
        json['saleEndTime'] is! String) {
      throw const FormatException('Invalid public ticket type');
    }
    final price = moneyFromJson(json['price']);
    final start = parseBackendUtc(json['saleStartTime'] as String),
        end = parseBackendUtc(json['saleEndTime'] as String);
    if (price.minorUnits.isNegative || end.isBefore(start)) {
      throw const FormatException('Invalid ticket price/window');
    }
    return PublicTicketType(
        id: json['id'] as int,
        name: json['name'] as String,
        price: price,
        description: _optionalText(json, 'description'),
        remainingQuantity: json['remainingQuantity'] as int,
        saleStartTime: start,
        saleEndTime: end,
        salesStatus: publicSalesStatus(json['salesStatus']));
  }
  bool availableAt(DateTime now) =>
      salesStatus == EventSalesStatus.onSale &&
      remainingQuantity > 0 &&
      !now.isBefore(saleStartTime) &&
      now.isBefore(saleEndTime);
}

final class EventDetail {
  EventDetail(
      {required this.summary,
      required List<PublicTicketType> ticketTypes,
      required List<EventSummary> suggestedEvents,
      this.description,
      this.bannerImageUrl,
      this.imageZoneUrl,
      this.organizerName,
      this.categoryName,
      this.address})
      : ticketTypes = List.unmodifiable(ticketTypes),
        suggestedEvents = List.unmodifiable(suggestedEvents);
  final EventSummary summary;
  final String? description,
      bannerImageUrl,
      imageZoneUrl,
      organizerName,
      categoryName,
      address;
  final List<PublicTicketType> ticketTypes;
  final List<EventSummary> suggestedEvents;
  factory EventDetail.fromJson(Map<String, dynamic> json) {
    final venue = json['venue'];
    if (venue != null && venue is! Map<String, dynamic>) {
      throw const FormatException('Invalid venue');
    }
    if (json['ticketTypes'] is! List || json['suggestedEvents'] is! List) {
      throw const FormatException('Missing detail lists');
    }
    final summary = EventSummary.fromJson({
      ...json,
      'city': venue == null
          ? ''
          : _optionalText(venue as Map<String, dynamic>, 'city') ?? ''
    });
    if (!summary.endTime.isAfter(summary.startTime)) {
      throw const FormatException('Invalid event window');
    }
    Map<String, dynamic> object(Object? value) {
      if (value is! Map<String, dynamic>) {
        throw const FormatException('Invalid detail item');
      }
      return value;
    }

    return EventDetail(
        summary: summary,
        description: _optionalText(json, 'description'),
        bannerImageUrl: _optionalText(json, 'bannerImageUrl'),
        imageZoneUrl: _optionalText(json, 'imageZoneUrl'),
        organizerName: _optionalText(json, 'organizerName'),
        categoryName: _optionalText(json, 'categoryName'),
        address: venue == null
            ? null
            : _optionalText(venue as Map<String, dynamic>, 'address'),
        ticketTypes: (json['ticketTypes'] as List)
            .map((e) => PublicTicketType.fromJson(object(e)))
            .toList(),
        suggestedEvents: (json['suggestedEvents'] as List)
            .map((e) => EventSummary.fromJson(object(e)))
            .toList());
  }

  /// Conservative navigation hint only; booking service must revalidate later.
  bool canSelectAt(DateTime now) =>
      summary.status == 'APPROVED' &&
      summary.salesStatus == EventSalesStatus.onSale &&
      now.isBefore(summary.startTime) &&
      ticketTypes.any((t) => t.availableAt(now));
  String bookingLabelAt(DateTime now) {
    if (summary.status == 'COMPLETED' || !now.isBefore(summary.endTime)) {
      return 'Sự kiện đã kết thúc';
    }
    if (!now.isBefore(summary.startTime) ||
        summary.salesStatus == EventSalesStatus.salesEnded) {
      return 'Đã đóng bán vé';
    }
    if (summary.salesStatus == EventSalesStatus.soldOut) return 'Hết vé';
    if (summary.salesStatus == EventSalesStatus.notOnSale) return 'Chưa mở bán';
    return canSelectAt(now) ? 'Mua vé ngay' : 'Hiện chưa thể chọn vé';
  }
}

import '../../../../core/network/lossless_money_json.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/utils/money.dart';

enum EventSalesStatus { onSale, soldOut, notOnSale, salesEnded, unavailable }

/// Public summary, not a ticket-type availability/booking contract.
final class EventSummary {
  const EventSummary(
      {required this.id,
      required this.name,
      required this.startTime,
      required this.endTime,
      required this.city,
      required this.status,
      required this.salesStatus,
      this.thumbnailImageUrl,
      this.startingPrice});
  final int id;
  final String name, city, status;
  final String? thumbnailImageUrl;
  final DateTime startTime, endTime;
  final Money? startingPrice;
  final EventSalesStatus salesStatus;

  factory EventSummary.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'], city = json['city'];
    if (id is! int ||
        id <= 0 ||
        name is! String ||
        name.trim().isEmpty ||
        city is! String ||
        json['startTime'] is! String ||
        json['endTime'] is! String ||
        !['APPROVED', 'ONGOING', 'COMPLETED'].contains(json['status']) ||
        (json['thumbnailImageUrl'] != null &&
            json['thumbnailImageUrl'] is! String)) {
      throw const FormatException('Invalid public event summary');
    }
    final price = json['startingPrice'] == null
        ? null
        : moneyFromJson(json['startingPrice']);
    if (price != null && price.minorUnits.isNegative) {
      throw const FormatException('Invalid starting price');
    }
    return EventSummary(
        id: id,
        name: name,
        city: city,
        thumbnailImageUrl: json['thumbnailImageUrl'] as String?,
        startTime: parseBackendUtc(json['startTime'] as String),
        endTime: parseBackendUtc(json['endTime'] as String),
        startingPrice: price,
        status: json['status'] as String,
        salesStatus: switch (json['salesStatus']) {
          'ON_SALE' => EventSalesStatus.onSale,
          'SOLD_OUT' => EventSalesStatus.soldOut,
          'NOT_ON_SALE' => EventSalesStatus.notOnSale,
          'SALES_ENDED' => EventSalesStatus.salesEnded,
          _ => EventSalesStatus.unavailable,
        });
  }
}

final class PublicEventPage {
  PublicEventPage(
      {required List<EventSummary> items,
      required this.page,
      required this.size,
      required this.totalElements,
      required this.totalPages})
      : items = List.unmodifiable(items);
  final List<EventSummary> items;
  final int page, size, totalElements, totalPages;
  bool get hasNext => page < totalPages - 1;

  factory PublicEventPage.fromJson(Map<String, dynamic> json) {
    if (json['content'] is! List ||
        json['page'] is! int ||
        json['size'] is! int ||
        json['totalElements'] is! int ||
        json['totalPages'] is! int ||
        (json['page'] as int) < 0 ||
        (json['size'] as int) < 1 ||
        (json['totalElements'] as int) < 0 ||
        (json['totalPages'] as int) < 0) {
      throw const FormatException('Invalid public events page');
    }
    return PublicEventPage(
        items: (json['content'] as List).map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Invalid event');
          }
          return EventSummary.fromJson(item);
        }).toList(),
        page: json['page'] as int,
        size: json['size'] as int,
        totalElements: json['totalElements'] as int,
        totalPages: json['totalPages'] as int);
  }
}

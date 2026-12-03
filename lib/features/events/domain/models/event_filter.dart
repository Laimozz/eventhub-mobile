/// Only parameters supported by PublicEventController. Dates are UTC instants.
final class EventFilter {
  const EventFilter(
      {this.search = '',
      this.categoryId,
      this.city,
      this.fromDate,
      this.toDate});
  final String search;
  final int? categoryId;
  final String? city;
  final DateTime? fromDate, toDate;
  EventFilter withSearch(String value) => EventFilter(
      search: value.trim(),
      categoryId: categoryId,
      city: city,
      fromDate: fromDate,
      toDate: toDate);
  Map<String, dynamic> toQuery() => {
        if (search.trim().isNotEmpty) 'search': search.trim(),
        if (categoryId != null) 'categoryId': categoryId,
        if (city != null && city!.trim().isNotEmpty) 'city': city!.trim(),
        if (fromDate != null)
          'fromDate': fromDate!.toUtc().toIso8601String().replaceFirst('Z', ''),
        if (toDate != null)
          'toDate': toDate!.toUtc().toIso8601String().replaceFirst('Z', ''),
      };

  /// Inclusive Vietnam calendar day boundaries, independent of device timezone.
  static DateTime dayStart(DateTime day) =>
      DateTime.utc(day.year, day.month, day.day)
          .subtract(const Duration(hours: 7));
  static DateTime dayEnd(DateTime day) => dayStart(day)
      .add(const Duration(days: 1))
      .subtract(const Duration(microseconds: 1));
  bool get isEmpty => toQuery().isEmpty;
  @override
  bool operator ==(Object other) =>
      other is EventFilter &&
      search == other.search &&
      categoryId == other.categoryId &&
      city == other.city &&
      fromDate == other.fromDate &&
      toDate == other.toDate;
  @override
  int get hashCode => Object.hash(search, categoryId, city, fromDate, toDate);
}

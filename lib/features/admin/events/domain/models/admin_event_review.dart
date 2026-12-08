import '../../../../../core/network/lossless_money_json.dart';
import '../../../../../core/utils/date_time_formatter.dart';
import '../../../../../core/utils/money.dart';

Map<String, dynamic> reviewObject(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Invalid review object');
  }
  return value;
}

String reviewText(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is! String || v.trim().isEmpty) throw FormatException('Invalid $key');
  return v;
}

String? reviewOptional(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v != null && v is! String) throw FormatException('Invalid $key');
  return v as String?;
}

int reviewInt(Map<String, dynamic> j, String key, {int min = 0}) {
  final v = j[key];
  if (v is! int || v < min || v > 2147483647) {
    throw FormatException('Invalid $key');
  }
  return v;
}

int _totalElements(Map<String, dynamic> j) {
  final value = j['totalElements'];
  if (value is! int || value < 0) {
    throw const FormatException('Invalid totalElements');
  }
  return value;
}

DateTime reviewTime(Map<String, dynamic> j, String key) =>
    parseBackendUtc(reviewText(j, key));
List<T> _list<T>(Map<String, dynamic> j, String key,
    T Function(Map<String, dynamic>) parse) {
  final value = j[key];
  if (value is! List) throw FormatException('Missing $key');
  return List.unmodifiable(value.map((e) => parse(reviewObject(e))));
}

bool _boolean(Map<String, dynamic> j, String key) {
  final value = j[key];
  if (value is! bool) throw FormatException('Missing $key');
  return value;
}

/// Java nonnegative Long, kept as exact decimal through request serialization.
final class ReviewVersion {
  ReviewVersion._(this.value);
  final BigInt value;
  factory ReviewVersion.parse(Object? raw) {
    final text = raw is int
        ? raw.toString()
        : raw is JsonNumber
            ? raw.lexeme
            : '';
    if (!RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(text)) {
      throw const FormatException('Invalid review version');
    }
    final value = BigInt.parse(text);
    if (value > BigInt.parse('9223372036854775807')) {
      throw const FormatException('Version overflow');
    }
    return ReviewVersion._(value);
  }
  JsonNumber get wire => JsonNumber(value.toString());
  @override
  String toString() => value.toString();
}

final class ReviewOrganizer {
  ReviewOrganizer.fromJson(Map<String, dynamic> j)
      : id = reviewInt(j, 'id', min: 1),
        name = reviewText(j, 'fullName'),
        email = reviewText(j, 'email');
  final int id;
  final String name, email;
}

final class AdminPendingEvent {
  AdminPendingEvent.fromJson(Map<String, dynamic> j)
      : id = reviewInt(j, 'id', min: 1),
        name = reviewText(j, 'name'),
        thumbnail = reviewOptional(j, 'thumbnailImageUrl'),
        category = reviewText(j, 'categoryName'),
        organizer = ReviewOrganizer.fromJson(reviewObject(j['organizer'])),
        createdAt = reviewTime(j, 'createdAt'),
        status = reviewText(j, 'status');
  final int id;
  final String name, category, status;
  final String? thumbnail;
  final ReviewOrganizer organizer;
  final DateTime createdAt;
}

final class AdminPendingPage {
  AdminPendingPage.fromJson(Map<String, dynamic> j)
      : items = _list(j, 'items', AdminPendingEvent.fromJson),
        page = reviewInt(j, 'page'),
        pageSize = reviewInt(j, 'pageSize', min: 1),
        totalPages = reviewInt(j, 'totalPages'),
        totalElements = _totalElements(j) {
    if (pageSize > 100 || items.length > pageSize) {
      throw const FormatException('Invalid page bounds');
    }
  }
  final List<AdminPendingEvent> items;
  final int page, pageSize, totalPages, totalElements;
}

final class ReviewVenue {
  ReviewVenue.fromJson(Map<String, dynamic> j)
      : id = reviewInt(j, 'id', min: 1),
        city = reviewOptional(j, 'city'),
        address = reviewOptional(j, 'address'),
        capacity = j['capacity'] == null ? null : reviewInt(j, 'capacity');
  final int id;
  final int? capacity;
  final String? city, address;
}

final class ReviewTicket {
  ReviewTicket.fromJson(Map<String, dynamic> j)
      : id = reviewInt(j, 'id', min: 1),
        name = reviewText(j, 'name'),
        description = reviewOptional(j, 'description'),
        image = reviewOptional(j, 'imageUrl'),
        price = moneyFromJson(j['price']),
        quantity = reviewInt(j, 'quantity'),
        reserved = reviewInt(j, 'reservedQuantity'),
        remaining = reviewInt(j, 'remainingQuantity'),
        saleStart = reviewTime(j, 'saleStartTime'),
        saleEnd = reviewTime(j, 'saleEndTime'),
        status = reviewText(j, 'status') {
    if (price.minorUnits.isNegative || saleEnd.isBefore(saleStart)) {
      throw const FormatException('Invalid ticket');
    }
  }
  final int id, quantity, reserved, remaining;
  final String name, status;
  final String? description, image;
  final Money price;
  final DateTime saleStart, saleEnd;
}

final class ReviewGuest {
  ReviewGuest.fromJson(Map<String, dynamic> j)
      : id = reviewInt(j, 'id', min: 1),
        name = reviewText(j, 'name'),
        role = reviewOptional(j, 'role'),
        description = reviewOptional(j, 'description'),
        image = reviewOptional(j, 'imageUrl');
  final int id;
  final String name;
  final String? role, description, image;
}

/// Admin EventResponse is deliberately separate from the public EventDetail.
final class AdminReviewDetail {
  factory AdminReviewDetail.fromJson(Map<String, dynamic> j) =>
      AdminReviewDetail._(
          reviewObject(j['event']),
          ReviewOrganizer.fromJson(reviewObject(j['organizer'])),
          ReviewVersion.parse(j['version']));
  AdminReviewDetail._(Map<String, dynamic> e, this.organizer, this.version)
      : id = reviewInt(e, 'id', min: 1),
        organizerId = reviewInt(e, 'organizerId', min: 1),
        categoryId = reviewInt(e, 'categoryId', min: 1),
        name = reviewText(e, 'name'),
        description = reviewOptional(e, 'description'),
        thumbnail = reviewOptional(e, 'thumbnailImageUrl'),
        banner = reviewOptional(e, 'bannerImageUrl'),
        imageZone = reviewOptional(e, 'imageZoneUrl'),
        start = reviewTime(e, 'startTime'),
        end = reviewTime(e, 'endTime'),
        createdAt = reviewTime(e, 'createdAt'),
        status = reviewText(e, 'status'),
        category = reviewText(e, 'categoryName'),
        venue = ReviewVenue.fromJson(reviewObject(e['venue'])),
        tickets = _list(e, 'ticketTypes', ReviewTicket.fromJson),
        guests = _list(e, 'guests', ReviewGuest.fromJson),
        cancelReason = reviewOptional(e, 'cancelReason'),
        rejectReason = reviewOptional(e, 'rejectReason'),
        canceledAt =
            e['canceledAt'] == null ? null : reviewTime(e, 'canceledAt'),
        organizerCanEdit = _boolean(e, 'canEdit'),
        organizerCanCancel = _boolean(e, 'canCancel') {
    if (organizerId != organizer.id || !end.isAfter(start)) {
      throw const FormatException('Invalid review identity/time');
    }
  }
  final int id, organizerId, categoryId;
  final String name, status, category;
  final String? description,
      thumbnail,
      banner,
      imageZone,
      cancelReason,
      rejectReason;
  final DateTime start, end, createdAt;
  final DateTime? canceledAt;
  final bool organizerCanEdit, organizerCanCancel;
  final ReviewOrganizer organizer;
  final ReviewVersion version;
  final ReviewVenue venue;
  final List<ReviewTicket> tickets;
  final List<ReviewGuest> guests;
  bool get pending => status == 'PENDING_APPROVAL';
}

final class AdminReviewResult {
  AdminReviewResult.fromJson(Map<String, dynamic> j)
      : eventId = reviewInt(j, 'eventId', min: 1),
        status = reviewText(j, 'status'),
        reviewedBy = reviewInt(j, 'reviewedBy', min: 1),
        reviewedAt = reviewTime(j, 'reviewedAt'),
        reason = reviewOptional(j, 'reason'),
        version = ReviewVersion.parse(j['version']) {
    if (!['APPROVED', 'REJECTED'].contains(status)) {
      throw const FormatException('Unconfirmed decision');
    }
  }
  final int eventId, reviewedBy;
  final String status;
  final String? reason;
  final DateTime reviewedAt;
  final ReviewVersion version;
}

String? rejectionError(String reason) => reason.trim().isEmpty
    ? 'Vui lòng nhập lý do từ chối.'
    : reason.trim().length > 255
        ? 'Lý do tối đa 255 ký tự.'
        : null;

import '../../../../core/utils/date_time_formatter.dart';

void validateStaffEventId(int id) {
  if (id <= 0 || id > 2147483647) {
    throw const FormatException('Invalid staff event ID');
  }
}

class StaffEventDetail {
  StaffEventDetail.fromJson(Map<String, dynamic> json)
      : eventId = _id(json['eventId']),
        eventName = _text(json['eventName']),
        description = _optional(json['description']),
        thumbnailImageUrl = _optional(json['thumbnailImageUrl']),
        bannerImageUrl = _optional(json['bannerImageUrl']),
        imageZoneUrl = _optional(json['imageZoneUrl']),
        startTime = parseBackendUtc(_text(json['startTime'])),
        endTime = parseBackendUtc(_text(json['endTime'])),
        assignedAt = parseBackendUtc(_text(json['assignedAt'])),
        eventStatus = _optional(json['eventStatus']),
        staffStatus = _optional(json['staffStatus']),
        venueCity = _optional(json['venueCity']),
        venueAddress = _optional(json['venueAddress']),
        venueCapacity = _capacity(json['venueCapacity']),
        organizerName = _optional(json['organizerName']);
  final int eventId;
  final String eventName;
  final String? description,
      thumbnailImageUrl,
      bannerImageUrl,
      imageZoneUrl,
      eventStatus,
      staffStatus,
      venueCity,
      venueAddress,
      organizerName;
  final int? venueCapacity;
  final DateTime startTime, endTime, assignedAt;
  static int _id(Object? v) {
    if (v is! int) throw const FormatException('Invalid event ID');
    validateStaffEventId(v);
    return v;
  }

  static String _text(Object? v) {
    if (v is! String || v.trim().isEmpty) {
      throw const FormatException('Invalid event text');
    }
    return v;
  }

  static String? _optional(Object? v) {
    if (v == null) return null;
    if (v is! String) throw const FormatException('Invalid event metadata');
    return v;
  }

  static int? _capacity(Object? v) {
    if (v == null) return null;
    if (v is! int || v < 0) throw const FormatException('Invalid capacity');
    return v;
  }
}

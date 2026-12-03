import '../../../../core/utils/date_time_formatter.dart';

enum StaffEventStatusFilter { approved, ongoing, completed }

extension StaffEventStatusValue on StaffEventStatusFilter {
  String get apiValue => name.toUpperCase();
  String get label => switch (this) {
        StaffEventStatusFilter.approved => 'Đã duyệt',
        StaffEventStatusFilter.ongoing => 'Đang diễn ra',
        StaffEventStatusFilter.completed => 'Đã kết thúc',
      };
}

class StaffEventFilter {
  const StaffEventFilter({this.date, this.status});
  final String? date;
  final StaffEventStatusFilter? status;
  Map<String, dynamic> get query {
    if (date != null) {
      final parsed = DateTime.tryParse(date!);
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date!) ||
          parsed == null ||
          '${parsed.year.toString().padLeft(4, '0')}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}' !=
              date) {
        throw const FormatException('Invalid staff calendar date');
      }
      // Backend date takes precedence; never imply both filters are applied.
      return {'date': date};
    }
    return {if (status != null) 'status': status!.apiValue};
  }
}

class StaffAssignedEvent {
  StaffAssignedEvent.fromJson(Map<String, dynamic> json)
      : assignmentId = _integer(json['assignmentId'], 1),
        eventId = _integer(json['eventId'], 1),
        eventName = _required(json['eventName']),
        description = _optional(json['description']),
        thumbnailImageUrl = _optional(json['thumbnailImageUrl']),
        bannerImageUrl = _optional(json['bannerImageUrl']),
        startTime = parseBackendUtc(_required(json['startTime'])),
        endTime = parseBackendUtc(_required(json['endTime'])),
        eventStatus = _optional(json['eventStatus']),
        staffStatus = _optional(json['staffStatus']),
        venueCity = _optional(json['venueCity']),
        venueAddress = _optional(json['venueAddress']),
        organizerName = _optional(json['organizerName']),
        assignedAt = parseBackendUtc(_required(json['assignedAt'])),
        totalTickets = _integer(json['totalTickets'], 0),
        checkedInTickets = _integer(json['checkedInTickets'], 0);
  final int assignmentId, eventId, totalTickets, checkedInTickets;
  final String eventName;
  final String? description,
      thumbnailImageUrl,
      bannerImageUrl,
      eventStatus,
      staffStatus,
      venueCity,
      venueAddress,
      organizerName;
  final DateTime startTime, endTime, assignedAt;
  bool get activeAssignment => staffStatus == 'ACTIVE';
  bool get countsConsistent => checkedInTickets <= totalTickets;
  double get ratio =>
      totalTickets == 0 ? 0 : (checkedInTickets / totalTickets).clamp(0.0, 1.0);
  String get percentage => countsConsistent
      ? '${(ratio * 100).toStringAsFixed(1)}%'
      : 'Chưa xác định';
  static int _integer(Object? v, int min) {
    if (v is! int || v < min) {
      throw const FormatException('Invalid staff integer');
    }
    return v;
  }

  static String _required(Object? v) {
    if (v is! String || v.trim().isEmpty) {
      throw const FormatException('Invalid staff text');
    }
    return v;
  }

  static String? _optional(Object? v) {
    if (v == null) return null;
    if (v is! String) {
      throw const FormatException('Invalid optional staff text');
    }
    return v;
  }
}

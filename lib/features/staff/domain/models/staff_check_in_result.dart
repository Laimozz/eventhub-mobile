import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/utils/qr_payload_parser.dart';

class StaffCheckInResult {
  StaffCheckInResult.fromJson(Map<String, dynamic> json)
      : success = _success(json['success']),
        message = _text(json['message']),
        ticketId = _id(json['ticketId']),
        ticketCode = _code(json['ticketCode']),
        attendeeName = _attendeeName(json['attendeeName']),
        ticketType = _text(json['ticketType']),
        checkedInAt = parseBackendUtc(_text(json['checkedInAt']));
  final bool success;
  final String message, ticketCode, attendeeName, ticketType;
  final int ticketId;
  final DateTime checkedInAt;
  static bool _success(Object? v) {
    if (v is! bool) throw const FormatException('Missing check-in status');
    return v;
  }

  static String _text(Object? v) {
    if (v is! String || v.isEmpty) {
      throw const FormatException('Missing check-in field');
    }
    return v;
  }

  // users.full_name is nullable. Missing display metadata must not turn a
  // confirmed check-in into an unknown mutation outcome.
  static String _attendeeName(Object? v) {
    if (v == null || (v is String && v.trim().isEmpty)) return 'Khán giả';
    return _text(v);
  }

  static int _id(Object? v) {
    if (v is! int || v <= 0) throw const FormatException('Invalid ticket ID');
    return v;
  }

  static String _code(Object? v) {
    if (v is! String ||
        QrPayloadParser.classify(v) != QrPayloadKind.ticketCode) {
      throw const FormatException('Invalid ticket code');
    }
    return v;
  }
}

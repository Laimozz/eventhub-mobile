import '../../../../core/network/lossless_money_json.dart';

class StaffTicketStats {
  StaffTicketStats.fromJson(Map<String, dynamic> json)
      : totalTickets = _count(json['totalTickets']),
        checkedInTickets = _count(json['checkedInTickets']),
        remainingTickets = _count(json['remainingTickets']),
        checkInRate = _rate(json['checkInRate']);
  final int totalTickets, checkedInTickets, remainingTickets;

  /// Server percentage (0..100), not a fraction. Never derive remaining tickets.
  final double checkInRate;
  double get progress => checkInRate / 100;
  static int _count(Object? v) {
    if (v is! int || v < 0) throw const FormatException('Invalid ticket count');
    return v;
  }

  static double _rate(Object? v) {
    if (v is JsonNumber) v = double.tryParse(v.lexeme);
    if (v is! num || !v.isFinite || v < 0 || v > 100) {
      throw const FormatException('Invalid check-in percentage');
    }
    return v.toDouble();
  }
}

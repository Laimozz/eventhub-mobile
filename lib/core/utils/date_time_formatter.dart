import 'package:intl/intl.dart';

/// LocalDateTime on the backend is UTC, never the device's timezone.
DateTime parseBackendUtc(String value) {
  final match = RegExp(
          r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,9}))?(Z|[+-]\d{2}:\d{2})?$')
      .firstMatch(value);
  if (match == null) throw const FormatException('Expected an ISO timestamp');
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final hour = int.parse(match[4]!);
  final minute = int.parse(match[5]!);
  final second = int.parse(match[6]!);
  if (month < 1 ||
      month > 12 ||
      day < 1 ||
      day > DateTime.utc(year, month + 1, 0).day ||
      hour > 23 ||
      minute > 59 ||
      second > 59) {
    throw const FormatException('Invalid timestamp components');
  }
  final zone = match[8];
  if (zone != null &&
      zone != 'Z' &&
      (int.parse(zone.substring(1, 3)) > 23 ||
          int.parse(zone.substring(4)) > 59)) {
    throw const FormatException('Invalid timestamp offset');
  }
  return DateTime.parse(zone == null ? '${value}Z' : value).toUtc();
}

String formatGmt7(DateTime instant, {String pattern = 'dd/MM/yyyy HH:mm'}) =>
    DateFormat(pattern).format(instant.toUtc().add(const Duration(hours: 7)));

/// The current staff native-projection endpoints return GMT+7 wall time without
/// an offset. Other endpoints (including check-in results) still return UTC.
/// Preserve explicit offsets so they are never applied twice.
DateTime parseBackendStaffTime(String value) {
  final hasOffset = RegExp(r'(Z|[+-]\d{2}:\d{2})$').hasMatch(value);
  return parseBackendUtc(hasOffset ? value : '$value+07:00');
}

/// Display hint only. A zero duration requires server status reconciliation.
Duration remainingUntil(DateTime deadline, {required DateTime now}) {
  final remaining = deadline.toUtc().difference(now.toUtc());
  return remaining.isNegative ? Duration.zero : remaining;
}

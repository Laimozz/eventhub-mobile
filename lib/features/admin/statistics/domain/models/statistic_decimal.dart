import '../../../../../core/network/lossless_money_json.dart';

/// Statistics can contain scale-4 fees. Shared scale-2 Money stays unchanged.
final class StatisticDecimal {
  const StatisticDecimal._(this.coefficient, this.scale);
  final BigInt coefficient;
  final int scale;

  factory StatisticDecimal.fromJson(Object value) => switch (value) {
        int() => StatisticDecimal.parse(value.toString()),
        JsonNumber() => StatisticDecimal.parse(value.lexeme),
        _ => throw const FormatException('Expected lossless statistics number'),
      };

  factory StatisticDecimal.parse(String value) {
    final match = RegExp(r'^(-?)(0|[1-9]\d*)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$')
        .firstMatch(value);
    if (match == null) {
      throw const FormatException('Invalid statistics decimal');
    }
    final fraction = match[3] ?? '';
    final exponent = int.tryParse(match[4] ?? '0');
    // Bound hostile payload expansion, not financial precision or magnitude.
    if (exponent == null || exponent.abs() > 10000 || value.length > 10000) {
      throw const FormatException('Statistics decimal too large');
    }
    var coefficient = BigInt.parse('${match[1]}${match[2]}$fraction');
    var scale = fraction.length - exponent;
    if (scale < 0) {
      coefficient *= BigInt.from(10).pow(-scale);
      scale = 0;
    }
    return StatisticDecimal._(coefficient, scale);
  }

  String toDecimalString() {
    final digits = coefficient.abs().toString().padLeft(scale + 1, '0');
    final sign = coefficient.isNegative ? '-' : '';
    if (scale == 0) return '$sign$digits';
    return '$sign${digits.substring(0, digits.length - scale)}.'
        '${digits.substring(digits.length - scale)}';
  }

  /// Group integer digits only; every fractional digit remains authoritative.
  String get localized {
    final parts = toDecimalString().split('.');
    final grouped = parts[0]
        .replaceAllMapped(RegExp(r'\d(?=(\d{3})+(?!\d))'), (m) => '${m[0]}.');
    return '$grouped${parts.length == 2 ? ',${parts[1]}' : ''}';
  }

  String get vnd => '$localized ₫';
}

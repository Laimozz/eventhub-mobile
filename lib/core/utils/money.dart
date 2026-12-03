/// Exact VND amount in hundredths. Never construct authoritative money from double.
final class Money implements Comparable<Money> {
  const Money.fromMinorUnits(this.minorUnits);
  final BigInt minorUnits;

  factory Money.parse(String value) {
    final match = RegExp(r'^(-?)(0|[1-9]\d*)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$')
        .firstMatch(value);
    if (match == null || value.length > 1024) {
      throw const FormatException('Invalid monetary decimal');
    }
    final fraction = match[3] ?? '';
    final exponent = int.tryParse(match[4] ?? '0');
    if (exponent == null || exponent.abs() > 1024) {
      throw const FormatException('Monetary exponent out of range');
    }
    final scale = fraction.length - exponent;
    if (scale > 2) {
      throw const FormatException('Money supports at most two decimals');
    }
    var units =
        BigInt.parse('${match[2]}$fraction') * BigInt.from(10).pow(2 - scale);
    if (match[1] == '-') units = -units;
    return Money.fromMinorUnits(units);
  }

  Money operator +(Money other) =>
      Money.fromMinorUnits(minorUnits + other.minorUnits);
  Money operator -(Money other) =>
      Money.fromMinorUnits(minorUnits - other.minorUnits);
  Money operator *(int quantity) =>
      Money.fromMinorUnits(minorUnits * BigInt.from(quantity));

  String toDecimalString() {
    final magnitude = minorUnits.abs();
    return '${minorUnits.isNegative ? '-' : ''}${magnitude ~/ BigInt.from(100)}.${(magnitude % BigInt.from(100)).toString().padLeft(2, '0')}';
  }

  @override
  int compareTo(Money other) => minorUnits.compareTo(other.minorUnits);
  @override
  bool operator ==(Object other) =>
      other is Money && minorUnits == other.minorUnits;
  @override
  int get hashCode => minorUnits.hashCode;
}

import 'money.dart';

String formatVnd(Money money) {
  final parts = money.toDecimalString().split('.');
  final negative = parts.first.startsWith('-');
  final digits = negative ? parts.first.substring(1) : parts.first;
  final grouped = StringBuffer(negative ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) grouped.write('.');
    grouped.write(digits[i]);
  }
  if (parts.last != '00') grouped.write(',${parts.last}');
  return '$grouped đ';
}

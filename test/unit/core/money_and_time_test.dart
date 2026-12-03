import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/utils/currency_formatter.dart';
import 'package:eventhub_mobile/core/utils/date_time_formatter.dart';
import 'package:eventhub_mobile/core/utils/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('exact VND parse, format and arithmetic without double', () {
    final fixtures = {
      '0': '0 đ',
      '0.01': '0,01 đ',
      '0.10': '0,10 đ',
      '150000.00': '150.000 đ',
      '150000.25': '150.000,25 đ',
      '99999999999999999.99': '99.999.999.999.999.999,99 đ',
      '-0.01': '-0,01 đ'
    };
    for (final entry in fixtures.entries) {
      final money = Money.parse(entry.key);
      expect(formatVnd(money), entry.value);
      expect(Money.parse(money.toDecimalString()), money);
    }
    expect(
        (Money.parse('0.10') + Money.parse('0.20')).toDecimalString(), '0.30');
    expect((Money.parse('99999999999999999.99') * 100).toDecimalString(),
        '9999999999999999999.00');
    expect((Money.parse('1') - Money.parse('0.01')).toDecimalString(), '0.99');
    expect(Money.parse('1.5e5'), Money.parse('150000'));
    expect(Money.parse('1e-2'), Money.parse('0.01'));
  });
  test('rejects excess scale, malformed money, missing and floating values',
      () {
    for (final value in [
      '0.001',
      '1.230',
      'NaN',
      '1,00',
      '',
      '.1',
      '01',
      '+1',
      ' 1',
      '1e-3',
      '1e999999'
    ]) {
      expect(() => Money.parse(value), throwsFormatException, reason: value);
    }
    for (final value in [null, 0.1, '1.00', true]) {
      expect(() => moneyFromJson(value), throwsFormatException);
    }
  });
  test('JSON tokenizer preserves nested amounts, exponent and escaped strings',
      () {
    const source =
        r'{"id":42,"items":[{"amount":99999999999999999.99},{"amount":1.5e5}],"escaped":"\"amount\":0.01,\\path","unicode":"\u0111","ok":true,"none":null}';
    final decoded = decodeLosslessJson(source) as Map;
    expect(decoded['id'], 42);
    expect(decoded['unicode'], 'đ');
    expect(decoded['escaped'], '"amount":0.01,\\path');
    expect(moneyFromJson(decoded['items'][0]['amount']).toDecimalString(),
        '99999999999999999.99');
    expect(moneyFromJson(decoded['items'][1]['amount']).toDecimalString(),
        '150000.00');
    expect(encodeLosslessJson(decoded), source.replaceAll(r'\u0111', 'đ'));
    final wire =
        encodeLosslessJson({'amount': Money.parse('99999999999999999.99')});
    expect(wire, '{"amount":99999999999999999.99}');
    expect(moneyFromJson((decodeLosslessJson(wire) as Map)['amount']),
        Money.parse('99999999999999999.99'));
    expect(
        encodeLosslessJson(
            decodeLosslessJson('[123456789012345678901234567890,1e-2]')),
        '[123456789012345678901234567890,1e-2]');
  });
  test(
      'JSON tokenizer rejects malformed structure rather than rewriting strings',
      () {
    for (final value in [
      '[1,]',
      '{"x":1,}',
      '{"x":01}',
      '1 2',
      'truex',
      '"bad\\q"',
      '{"x":1e}',
      '[',
      '',
      'NaN'
    ]) {
      expect(() => decodeLosslessJson(value), throwsFormatException,
          reason: value);
    }
  });
  test(
      'UTC timestamps with no offset, Z and explicit offsets represent same instant',
      () {
    final utc = DateTime.utc(2026, 11, 23);
    for (final value in [
      '2026-11-23T00:00:00',
      '2026-11-23T00:00:00Z',
      '2026-11-23T07:00:00+07:00',
      '2026-11-22T19:00:00-05:00'
    ]) {
      expect(parseBackendUtc(value), utc);
      expect(parseBackendUtc(value).isUtc, true);
      expect(formatGmt7(parseBackendUtc(value)), '23/11/2026 07:00');
    }
    expect(formatGmt7(parseBackendUtc('2026-12-31T18:30:00Z')),
        '01/01/2027 01:30');
    expect(parseBackendUtc('2024-02-29T00:00:00.123456789Z').microsecond, 456);
  });
  test('invalid dates and date-only values cannot silently normalize', () {
    for (final value in [
      '',
      'null',
      '2026-11-23',
      '2026-02-29T00:00:00',
      '2026-13-01T00:00:00',
      '2026-01-00T00:00:00',
      '2026-01-01T24:00:00',
      '2026-01-01T00:60:00',
      '2026-01-01T00:00:60',
      '2026-01-01T00:00:00+25:00'
    ]) {
      expect(() => parseBackendUtc(value), throwsFormatException,
          reason: value);
    }
  });
  test(
      'countdown recomputes from instants on resume and clamps elapsed deadline',
      () {
    final deadline = parseBackendUtc('2026-11-23T00:05:00Z');
    expect(
        remainingUntil(deadline,
            now: parseBackendUtc('2026-11-23T07:00:00+07:00')),
        const Duration(minutes: 5));
    expect(
        remainingUntil(deadline, now: parseBackendUtc('2026-11-23T00:04:30Z')),
        const Duration(seconds: 30));
    expect(
        remainingUntil(deadline, now: parseBackendUtc('2026-11-23T00:06:00Z')),
        Duration.zero);
    // Skew changes the display hint; this helper cannot assign server status.
    expect(
        remainingUntil(deadline, now: parseBackendUtc('2026-11-22T23:59:00Z')),
        const Duration(minutes: 6));
  });
}

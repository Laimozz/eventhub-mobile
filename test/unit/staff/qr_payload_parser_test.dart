import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/utils/qr_payload_parser.dart';
import '../../support/scanner_fixtures.dart';

void main() {
  test('exact EH34 accepts mixed hex without trimming or conversion', () {
    expect(QrPayloadParser.classify(qaCode), QrPayloadKind.ticketCode);
    expect(QrPayloadParser.classify(qaCode.toUpperCase()),
        QrPayloadKind.ticketCode);
  });
  test(
      'web UUID is unsupported legacy token',
      () => expect(
          QrPayloadParser.classify('01234567-89ab-cdef-0123-456789abcdef'),
          QrPayloadKind.legacyWebToken));
  for (final value in [
    null,
    '',
    ' $qaCode',
    '$qaCode ',
    'eh0123456789abcdef0123456789abcdef',
    '42',
    '{"ticketCode":"$qaCode"}',
    'EH123',
    'https://example.test/$qaCode'
  ]) {
    test('reject malformed $value',
        () => expect(QrPayloadParser.classify(value), QrPayloadKind.invalid));
  }
}

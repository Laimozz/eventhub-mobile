enum QrPayloadKind { ticketCode, legacyWebToken, invalid }

class QrPayloadParser {
  static QrPayloadKind classify(String? raw) {
    if (raw == null) return QrPayloadKind.invalid;
    if (RegExp(r'^EH[0-9a-fA-F]{32}$').hasMatch(raw)) {
      return QrPayloadKind.ticketCode;
    }
    if (RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(raw)) {
      return QrPayloadKind.legacyWebToken;
    }
    return QrPayloadKind.invalid;
  }
}

import '../../../booking/domain/models/booking_detail.dart';
import '../../../../core/utils/date_time_formatter.dart';

/// Backend-generated values. URL is ephemeral and must never be logged/stored.
class PaymentAttempt {
  PaymentAttempt.fromJson(Map<String, dynamic> json)
      : bookingId = positiveId(json['bookingId']),
        paymentId = positiveId(json['paymentId']),
        transactionId = requiredText(json['transactionId']),
        url = requiredText(json['paymentUrl']),
        expiredAt = parseBackendUtc(requiredText(json['expiredAt']));
  final int bookingId, paymentId;
  final String transactionId, url;
  final DateTime expiredAt;
}

/// The original return query must be verified with the backend before success.
class PaymentReturn {
  const PaymentReturn(
      this.bookingId, this.paymentId, this.transactionId, this.rawQuery);
  final int bookingId, paymentId;
  final String transactionId, rawQuery;
}

class PaymentNavigationPolicy {
  // Exact defaults verified in backend application.properties. Deployment must
  // configure the matching return URI; never infer it from an incoming link.
  PaymentNavigationPolicy(
      {String returnUrl = const String.fromEnvironment('VNPAY_RETURN_URL',
          defaultValue: 'http://localhost:5173/customer/payment-result')})
      : expectedReturn = Uri.parse(returnUrl);
  final Uri expectedReturn;
  Uri? _parse(String raw) {
    if (raw.contains(RegExp(r'[\s\\\x00-\x1f]')) ||
        RegExp(r'%(?![a-fA-F0-9]{2})').hasMatch(raw)) {
      return null;
    }
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        !uri.hasAuthority) {
      return null;
    }
    return uri;
  }

  bool gateway(String raw, {bool initial = false}) {
    final u = _parse(raw);
    return u != null &&
        u.scheme == 'https' &&
        u.host == 'sandbox.vnpayment.vn' &&
        u.port == 443 &&
        (!initial || u.path == '/paymentv2/vpcpay.html');
  }

  bool isReturn(String raw) {
    final u = _parse(raw), e = expectedReturn;
    return u != null &&
        ['http', 'https'].contains(e.scheme) &&
        e.userInfo.isEmpty &&
        !e.hasQuery &&
        !e.hasFragment &&
        u.scheme == e.scheme &&
        u.host == e.host &&
        u.port == e.port &&
        u.path == e.path &&
        RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://[^/?#]+([^?#]*)')
                .firstMatch(raw)
                ?.group(1) ==
            e.path;
  }

  String? returnQuery(String raw, String transactionId) {
    if (!isReturn(raw)) return null;
    try {
      final references = Uri.parse(raw).queryParametersAll['vnp_TxnRef'];
      if (references == null ||
          references.length != 1 ||
          references.single != transactionId) {
        return null;
      }
      final separator = raw.indexOf('?');
      return separator < 0 ? null : raw.substring(separator + 1);
    } on FormatException {
      return null;
    }
  }
}

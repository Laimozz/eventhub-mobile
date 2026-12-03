import 'package:eventhub_mobile/features/booking/data/booking_api_service.dart';
import 'package:eventhub_mobile/features/payment/data/payment_repository.dart';
import 'package:eventhub_mobile/features/payment/domain/models/payment_attempt.dart';
import 'booking_fixtures.dart';

Map<String, dynamic> paymentJson({int bookingId = 73, String? url}) => {
      'bookingId': bookingId,
      'paymentId': 9,
      'transactionId': 'qa-txn',
      'paymentUrl': url ??
          'https://sandbox.vnpayment.vn/paymentv2/vpcpay.html?vnp_TxnRef=qa-txn&vnp_SecureHash=fixture',
      'expiredAt': bookingNow.add(const Duration(minutes: 5)).toIso8601String(),
    };

class FixturePaymentRepository implements PaymentRepository {
  int calls = 0;
  Future<PaymentAttempt> Function(int)? respond;
  @override
  BookingApiService get api =>
      throw UnsupportedError('Fixture uses start only');
  @override
  Future<PaymentAttempt> start(int id) async {
    calls++;
    return respond == null
        ? PaymentAttempt.fromJson(paymentJson(bookingId: id))
        : respond!(id);
  }
}

import 'package:dio/dio.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/payment/data/payment_result_repository.dart';
import 'checkout_fixtures.dart';

Map<String, dynamic> verifiedJson({int id = 73}) => {
      'bookingId': id,
      'bookingStatus': 'PENDING',
      'paymentStatus': 'PENDING',
      'responseCode': '00',
      'transactionStatus': '00',
    };
const signedFixtureQuery =
    'vnp_TxnRef=qa-txn&vnp_SecureHash=fixture&x=a+b%2Bc&x=2';

class FixtureResultRepository implements PaymentResultRepository {
  int gets = 0, verifications = 0;
  final queries = <String>[];
  final tokens = <CancelToken>[];
  Future<BookingDetail> Function(int)? respond;
  Future<VerifiedPaymentReturn> Function(String)? verifyResponse;
  @override
  ApiClient get client => throw UnsupportedError('Fixture');
  @override
  Future<BookingDetail> booking(int id, CancelToken token) async {
    gets++;
    tokens.add(token);
    return respond == null ? bookingDetail(id: id) : respond!(id);
  }

  @override
  Future<VerifiedPaymentReturn> verify(String raw, CancelToken token) async {
    verifications++;
    queries.add(raw);
    tokens.add(token);
    return verifyResponse == null
        ? VerifiedPaymentReturn.fromJson(verifiedJson())
        : verifyResponse!(raw);
  }
}

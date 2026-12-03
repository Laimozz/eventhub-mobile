import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../../booking/domain/models/booking_detail.dart';

class VerifiedPaymentReturn {
  VerifiedPaymentReturn.fromJson(Map<String, dynamic> json)
      : bookingId = positiveId(json['bookingId']),
        bookingStatus = requiredText(json['bookingStatus']),
        paymentStatus = requiredText(json['paymentStatus']),
        responseCode = requiredText(json['responseCode']),
        transactionStatus = requiredText(json['transactionStatus']);
  final int bookingId;
  final String bookingStatus, paymentStatus, responseCode, transactionStatus;
}

class PaymentResultRepository {
  const PaymentResultRepository(this.client);
  final ApiClient client;
  Future<VerifiedPaymentReturn> verify(String raw, CancelToken token) async {
    // Never convert the signed query into queryParameters or log it.
    final response = await client.request<Object?>(
        '/api/payments/vnpay/return?$raw',
        cancelToken: token);
    if (response.statusCode != 200) {
      throw const FormatException('Unexpected verification response');
    }
    return VerifiedPaymentReturn.fromJson(bookingMap(response.data));
  }

  Future<BookingDetail> booking(int id, CancelToken token) async {
    final response =
        await client.request<Object?>('/api/bookings/$id', cancelToken: token);
    if (response.statusCode != 200) {
      throw const FormatException('Unexpected booking response');
    }
    return BookingDetail.fromJson(bookingMap(response.data));
  }
}

import '../../booking/data/booking_api_service.dart';
import '../../booking/domain/models/booking_detail.dart';
import '../domain/models/payment_attempt.dart';

class PaymentRepository {
  const PaymentRepository(this.api);
  final BookingApiService api;
  Future<PaymentAttempt> start(int bookingId) async =>
      PaymentAttempt.fromJson(bookingMap(await api.startPayment(bookingId)));
}

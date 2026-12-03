import 'package:dio/dio.dart';
import '../models/ticket_selection_item.dart';
import '../models/booking_detail.dart';

abstract interface class BookingRepository {
  Future<List<BookingTicketType>> getTicketTypes(int eventId);
  Future<BookingDetail> createBooking(BookingDraft draft);
  Future<BookingDetail> getBooking(int bookingId, {CancelToken? cancelToken});
  Future<BookingHistoryPage> getHistory(
      {int page = 0, CancelToken? cancelToken});
}

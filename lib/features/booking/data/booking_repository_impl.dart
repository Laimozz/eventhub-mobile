import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../domain/repositories/booking_repository.dart';
import '../domain/models/ticket_selection_item.dart';
import 'booking_api_service.dart';
import '../domain/models/booking_detail.dart';

final bookingRepositoryProvider = Provider<BookingRepository>((ref) =>
    BookingRepositoryImpl(BookingApiService(ref.watch(apiClientProvider))));

final class BookingRepositoryImpl implements BookingRepository {
  const BookingRepositoryImpl(this.api);
  final BookingApiService api;
  @override
  Future<BookingDetail> createBooking(BookingDraft draft) async =>
      BookingDetail.fromJson(bookingMap(await api.create(draft)));
  @override
  Future<BookingDetail> getBooking(int bookingId,
      {CancelToken? cancelToken}) async {
    final booking = BookingDetail.fromJson(
        bookingMap(await api.detail(bookingId, cancelToken: cancelToken)));
    if (booking.id != bookingId) {
      throw const FormatException('Booking ID mismatch');
    }
    return booking;
  }

  @override
  Future<BookingHistoryPage> getHistory(
          {int page = 0, CancelToken? cancelToken}) async =>
      BookingHistoryPage.fromJson(
          bookingMap(await api.history(page, cancelToken: cancelToken)));
  @override
  Future<List<BookingTicketType>> getTicketTypes(int eventId) async {
    final data = await api.ticketTypes(eventId);
    if (data is! List) {
      throw const FormatException('Invalid booking ticket list');
    }
    final items = data.map((value) {
      if (value is! Map<String, dynamic>) {
        throw const FormatException('Invalid booking ticket');
      }
      return BookingTicketType.fromJson(value);
    }).toList();
    if (items.map((t) => t.id).toSet().length != items.length) {
      throw const FormatException('Duplicate ticket types');
    }
    return List.unmodifiable(items);
  }
}

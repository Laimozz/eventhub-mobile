import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/models/ticket_selection_item.dart';

final class BookingApiService {
  const BookingApiService(this.client);
  final ApiClient client;
  Future<Object?> startPayment(int bookingId) async {
    if (bookingId <= 0 || bookingId > 2147483647) {
      throw const FormatException('Invalid booking ID');
    }
    final response = await client.request<Object?>(
        '${ApiEndpoints.bookings}/$bookingId/payments/vnpay',
        method: 'POST',
        retryOnUnauthorized: false);
    if (response.statusCode != 200) {
      throw const FormatException('Unexpected payment response');
    }
    return response.data;
  }

  Future<Object?> create(BookingDraft draft) async {
    if (draft.eventId <= 0 ||
        draft.items.isEmpty ||
        draft.items.length > 20 ||
        draft.items.map((i) => i.ticketTypeId).toSet().length !=
            draft.items.length ||
        draft.items.any(
            (i) => i.ticketTypeId <= 0 || i.quantity < 1 || i.quantity > 100) ||
        draft.items.fold(0, (n, i) => n + i.quantity) > 100) {
      throw const FormatException('Invalid booking selection');
    }
    final response = await client.request<Object?>(ApiEndpoints.bookings,
        method: 'POST',
        retryOnUnauthorized: false,
        data: {
          'eventId': draft.eventId,
          'items': [
            for (final i in draft.items)
              {'ticketTypeId': i.ticketTypeId, 'quantity': i.quantity}
          ]
        });
    if (response.statusCode != 201) {
      throw const FormatException('Unexpected create response');
    }
    return response.data;
  }

  Future<Object?> detail(int id, {CancelToken? cancelToken}) async {
    if (id <= 0 || id > 2147483647) {
      throw const FormatException('Invalid booking ID');
    }
    return (await client.request<Object?>('${ApiEndpoints.bookings}/$id',
            cancelToken: cancelToken))
        .data;
  }

  Future<Object?> history(int page, {CancelToken? cancelToken}) async {
    if (page < 0) throw const FormatException('Invalid history page');
    return (await client.request<Object?>(ApiEndpoints.bookings,
            cancelToken: cancelToken,
            queryParameters: {'page': page, 'size': 20}))
        .data;
  }

  Future<Object?> ticketTypes(int eventId) async {
    if (eventId <= 0 || eventId > 2147483647) {
      throw const FormatException('Invalid event ID');
    }
    return (await client.request<Object?>(
            '${ApiEndpoints.bookings}/events/$eventId/ticket-types'))
        .data;
  }
}

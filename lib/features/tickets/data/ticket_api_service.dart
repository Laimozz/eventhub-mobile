import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../domain/models/electronic_ticket.dart';

class TicketApiService {
  const TicketApiService(this.client);
  final ApiClient client;
  Future<Object?> list(
      {int page = 0,
      TicketFilter filter = TicketFilter.valid,
      int? bookingId,
      CancelToken? cancelToken}) async {
    if (page < 0 ||
        (bookingId != null && (bookingId <= 0 || bookingId > 2147483647))) {
      throw const FormatException('Invalid ticket request');
    }
    final response = await client.request<Object?>('/api/tickets',
        queryParameters: {
          'page': page,
          'size': 20,
          if (filter.apiValue != null) 'status': filter.apiValue,
          if (bookingId != null) 'bookingId': bookingId
        },
        cancelToken: cancelToken);
    if (response.statusCode != 200) {
      throw const FormatException('Unexpected ticket response');
    }
    return response.data;
  }
}

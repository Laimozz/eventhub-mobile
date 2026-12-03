import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/models/event_filter.dart';

final class EventApiService {
  const EventApiService(this.client);
  final ApiClient client;
  Future<Object?> detail(int eventId) async {
    if (eventId <= 0 || eventId > 2147483647) {
      throw const FormatException('Invalid event ID');
    }
    return (await client
            .request<Object?>('${ApiEndpoints.publicEvents}/$eventId'))
        .data;
  }

  Future<Object?> events(
          {required int page,
          required int size,
          EventFilter filter = const EventFilter()}) async =>
      (await client.request<Object?>(ApiEndpoints.publicEvents,
              queryParameters: {
            'page': page,
            'size': size,
            ...filter.toQuery()
          }))
          .data;
  Future<Object?> categories() async =>
      (await client.request<Object?>('/api/categories')).data;
}

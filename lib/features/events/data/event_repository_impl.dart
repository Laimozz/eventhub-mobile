import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../domain/models/category.dart';
import '../domain/models/event_filter.dart';
import '../domain/models/event_detail.dart';
import '../domain/models/event_summary.dart';
import '../domain/repositories/event_repository.dart';
import 'event_api_service.dart';

final eventRepositoryProvider = Provider<EventRepository>((ref) =>
    EventRepositoryImpl(EventApiService(ref.watch(apiClientProvider))));

final class EventRepositoryImpl implements EventRepository {
  const EventRepositoryImpl(this.api);
  final EventApiService api;
  @override
  Future<EventDetail> getEventDetail(int eventId) async {
    final data = await api.detail(eventId);
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid event detail');
    }
    final detail = EventDetail.fromJson(data);
    if (detail.summary.id != eventId) {
      throw const FormatException('Mismatched event ID');
    }
    return detail;
  }

  @override
  Future<PublicEventPage> getPublicEvents(
      {int page = 0,
      int size = 10,
      EventFilter filter = const EventFilter()}) async {
    final data = await api.events(page: page, size: size, filter: filter);
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid events response');
    }
    return PublicEventPage.fromJson(data);
  }

  @override
  Future<List<EventCategory>> getCategories() async {
    final data = await api.categories();
    if (data is! List) {
      throw const FormatException('Invalid categories response');
    }
    return List.unmodifiable(data.map((item) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Invalid category');
      }
      return EventCategory.fromJson(item);
    }));
  }
}

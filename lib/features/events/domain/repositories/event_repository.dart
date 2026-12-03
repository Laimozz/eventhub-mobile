import '../models/event_summary.dart';
import '../models/category.dart';
import '../models/event_filter.dart';
import '../models/event_detail.dart';

abstract interface class EventRepository {
  Future<EventDetail> getEventDetail(int eventId);
  Future<PublicEventPage> getPublicEvents(
      {int page = 0, int size = 10, EventFilter filter = const EventFilter()});
  Future<List<EventCategory>> getCategories();
}

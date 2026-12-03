import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_detail.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_filter.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_summary.dart';
import 'package:eventhub_mobile/features/events/domain/models/category.dart';
import 'package:eventhub_mobile/features/events/domain/repositories/event_repository.dart';

// Source-derived fixture, not observed server data. No remote demo images.
const eventJson = '''{"id":42,"name":"Đêm nhạc bên sông",
"thumbnailImageUrl":null,"startTime":"2026-12-01T18:30:00",
"endTime":"2026-12-02T20:00:00","city":"TP. Hồ Chí Minh",
"startingPrice":150000.25,"status":"APPROVED","salesStatus":"ON_SALE"}''';
Map<String, dynamic> eventMap() =>
    decodeLosslessJson(eventJson) as Map<String, dynamic>;
PublicEventPage eventPage({bool empty = false}) => PublicEventPage(
    items: empty ? [] : [EventSummary.fromJson(eventMap())],
    page: 0,
    size: 10,
    totalElements: empty ? 0 : 1,
    totalPages: empty ? 0 : 1);

class FixtureEventRepository implements EventRepository {
  @override
  Future<EventDetail> getEventDetail(int eventId) async =>
      EventDetail.fromJson({
        ...eventMap(),
        'id': eventId,
        'venue': {'city': 'TP. Hồ Chí Minh', 'address': 'Địa điểm fixture'},
        'ticketTypes': [],
        'suggestedEvents': []
      });
  FixtureEventRepository({this.empty = false});
  final bool empty;
  int eventCalls = 0, categoryCalls = 0;
  Future<PublicEventPage> Function()? fetch;
  @override
  Future<PublicEventPage> getPublicEvents(
      {int page = 0,
      int size = 10,
      EventFilter filter = const EventFilter()}) async {
    eventCalls++;
    return fetch == null ? eventPage(empty: empty) : fetch!();
  }

  @override
  Future<List<EventCategory>> getCategories() async {
    categoryCalls++;
    return const [EventCategory(id: 1, name: 'Âm nhạc')];
  }
}

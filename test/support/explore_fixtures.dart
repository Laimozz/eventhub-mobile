import 'package:eventhub_mobile/features/events/domain/models/event_filter.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_summary.dart';
import 'event_fixtures.dart';

PublicEventPage explorePage(int page,
        {List<int> ids = const [42], int pages = 3}) =>
    PublicEventPage(
        items: ids
            .map((id) => EventSummary.fromJson({...eventMap(), 'id': id}))
            .toList(),
        page: page,
        size: 10,
        totalElements: pages * 10,
        totalPages: pages);

class ExploreRepository extends FixtureEventRepository {
  final calls = <(int, EventFilter)>[];
  Future<PublicEventPage> Function(int, EventFilter)? send;
  @override
  Future<PublicEventPage> getPublicEvents(
      {int page = 0,
      int size = 10,
      EventFilter filter = const EventFilter()}) async {
    calls.add((page, filter));
    return send == null ? explorePage(page, pages: 1) : send!(page, filter);
  }
}

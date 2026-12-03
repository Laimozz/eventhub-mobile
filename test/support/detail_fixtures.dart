import 'package:eventhub_mobile/features/events/domain/models/event_detail.dart';
import 'event_fixtures.dart';

final detailNow = DateTime.utc(2026, 11, 25);
Map<String, dynamic> detailMap({int id = 42}) => {
      ...eventMap(),
      'id': id,
      'name': 'Sự kiện $id',
      'description': 'Âm nhạc bên sông.\nThông tin từ ban tổ chức.',
      'bannerImageUrl': null,
      'imageZoneUrl': null,
      'organizerName': 'EventHub fixture',
      'categoryName': 'Âm nhạc',
      'venue': {'city': 'TP. Hồ Chí Minh', 'address': 'Địa điểm fixture'},
      'suggestedEvents': [
        {...eventMap(), 'id': 43, 'name': 'Gợi ý 43'}
      ],
      'ticketTypes': [
        {
          'id': 7,
          'name': 'Vé phổ thông',
          'description': null,
          'price': eventMap()['startingPrice'],
          'remainingQuantity': 5,
          'saleStartTime': '2026-11-01T00:00:00',
          'saleEndTime': '2026-12-01T18:00:00',
          'salesStatus': 'ON_SALE'
        }
      ],
    };

Map<String, dynamic> mixedWindowDetailMap({int id = 42}) {
  final data = detailMap(id: id);
  final normal = (data['ticketTypes'] as List).single as Map<String, dynamic>;
  return {
    ...data,
    'ticketTypes': [
      normal,
      {
        ...normal,
        'id': 8,
        'name': 'Zero-duration ticket',
        'saleStartTime': '2026-11-25T00:00:00',
        'saleEndTime': '2026-11-25T00:00:00',
        'salesStatus': 'SALES_ENDED',
      }
    ],
  };
}

class DetailRepository extends FixtureEventRepository {
  final detailCalls = <int>[];
  Future<EventDetail> Function(int)? detail;
  @override
  Future<EventDetail> getEventDetail(int eventId) async {
    detailCalls.add(eventId);
    return detail == null
        ? EventDetail.fromJson(detailMap(id: eventId))
        : detail!(eventId);
  }
}

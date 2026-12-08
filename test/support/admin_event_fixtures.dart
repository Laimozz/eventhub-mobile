import 'package:dio/dio.dart';
import 'package:eventhub_mobile/features/admin/events/domain/admin_events_repository.dart';
import 'package:eventhub_mobile/features/admin/events/domain/models/admin_event_review.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';

Map<String, dynamic> adminOrganizerJson() =>
    {'id': 4, 'fullName': 'Nhà tổ chức QA', 'email': 'organizer@example.test'};
Map<String, dynamic> adminPendingJson({int id = 42}) => {
      'id': id,
      'name': 'Đêm nhạc EventHub QA',
      'thumbnailImageUrl': null,
      'categoryName': 'Âm nhạc',
      'organizer': adminOrganizerJson(),
      'createdAt': '2026-12-06T17:30:00',
      'status': 'PENDING_APPROVAL',
    };
Map<String, dynamic> adminPageJson(
        {int page = 0, int pages = 1, List<Map<String, dynamic>>? items}) =>
    {
      'items': items ?? [adminPendingJson()],
      'page': page,
      'pageSize': 20,
      'totalPages': pages,
      'totalElements': pages == 0
          ? 0
          : pages == 1
              ? (items?.length ?? 1)
              : 21,
    };
Map<String, dynamic> adminDetailJson({int id = 42, Object version = 7}) => {
      'version': version,
      'organizer': adminOrganizerJson(),
      'event': {
        'id': id,
        'organizerId': 4,
        'categoryId': 1,
        'name': 'Đêm nhạc EventHub QA',
        'description':
            'Sự kiện kiểm thử hồ sơ quản trị, không phải lời mời mua vé.',
        'thumbnailImageUrl': null,
        'bannerImageUrl': null,
        'imageZoneUrl': null,
        'startTime': '2026-12-06T17:30:00',
        'endTime': '2026-12-06T19:30:00Z',
        'createdAt': '2026-12-01T01:00:00',
        'status': 'PENDING_APPROVAL',
        'categoryName': 'Âm nhạc',
        'venue': {
          'id': 2,
          'city': 'Hà Nội',
          'address': 'Địa điểm QA',
          'capacity': 300
        },
        'ticketTypes': [
          {
            'id': 3,
            'name': 'Vé QA',
            'description': null,
            'imageUrl': null,
            'price': JsonNumber('123456789.25'),
            'quantity': 100,
            'reservedQuantity': 0,
            'remainingQuantity': 100,
            'saleStartTime': '2026-12-01T01:00:00',
            'saleEndTime': '2026-12-06T16:00:00',
            'status': 'INACTIVE'
          }
        ],
        'guests': [
          {
            'id': 5,
            'name': 'Khách mời QA',
            'role': 'Ca sĩ',
            'description': null,
            'imageUrl': null
          }
        ],
        'cancelReason': null,
        'canceledAt': null,
        'canEdit': true,
        'canCancel': true,
        'rejectReason': null,
      },
    };
Map<String, dynamic> adminResultJson(
        {int id = 42, String? reason, Object version = 8, int owner = 1}) =>
    {
      'eventId': id,
      'status': reason == null ? 'APPROVED' : 'REJECTED',
      'reviewedBy': owner,
      'reviewedAt': '2026-12-06T17:40:00',
      'reason': reason,
      'version': version,
    };

class FakeAdminEvents implements AdminEventsRepository {
  int reads = 0, details = 0;
  final pages = <int>[];
  final decisions = <(int, String, String?)>[];
  Future<AdminPendingPage> Function(int)? fetch;
  Future<AdminReviewDetail> Function(int)? read;
  Future<AdminReviewResult> Function(int, ReviewVersion, String?)? decideWith;
  @override
  Future<AdminPendingPage> pending(int page, {CancelToken? cancelToken}) async {
    reads++;
    pages.add(page);
    return fetch == null
        ? AdminPendingPage.fromJson(adminPageJson(page: page))
        : await fetch!(page);
  }

  @override
  Future<AdminReviewDetail> detail(int id, {CancelToken? cancelToken}) async {
    details++;
    return read == null
        ? AdminReviewDetail.fromJson(adminDetailJson(id: id))
        : await read!(id);
  }

  @override
  Future<AdminReviewResult> decide(int id, ReviewVersion version,
      {String? reason, CancelToken? cancelToken}) async {
    decisions.add((id, version.toString(), reason));
    return decideWith == null
        ? AdminReviewResult.fromJson(adminResultJson(
            id: id,
            reason: reason,
            version: JsonNumber((version.value + BigInt.one).toString())))
        : await decideWith!(id, version, reason);
  }
}

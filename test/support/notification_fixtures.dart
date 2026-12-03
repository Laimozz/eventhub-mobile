import 'package:dio/dio.dart';
import 'package:eventhub_mobile/features/notifications/data/notification_repository.dart';
import 'package:eventhub_mobile/features/notifications/domain/models/app_notification.dart';

Map<String, dynamic> notificationJson(
        {int id = 1, bool read = false, String? type = 'BOOKING_CONFIRMED'}) =>
    {
      'id': id,
      'title': 'Đặt vé thành công',
      'content': 'Thông tin cập nhật dành cho tài khoản QA.',
      'type': type,
      'createdAt': '2026-11-29T03:00:00',
      'read': read
    };
NotificationPage notificationPage(
        {int page = 0,
        List<Map<String, dynamic>>? items,
        int totalPages = 1}) =>
    NotificationPage.fromJson({
      'items': items ?? [notificationJson()],
      'page': page,
      'pageSize': 20,
      'totalElements': totalPages == 0 ? 0 : totalPages * 20,
      'totalPages': totalPages
    });

class FakeNotifications implements NotificationRepository {
  int reads = 0, counts = 0;
  bool read = false;
  final mutations = <int?>[];
  final tokens = <CancelToken?>[];
  Future<NotificationPage> Function(int)? fetch;
  Future<int> Function()? count;
  Future<void> Function(int?)? mutate;
  @override
  Future<NotificationPage> list(int page, {CancelToken? cancelToken}) {
    reads++;
    tokens.add(cancelToken);
    return fetch?.call(page) ??
        Future.value(notificationPage(
            page: page, items: [notificationJson(read: read)]));
  }

  @override
  Future<int> unreadCount({CancelToken? cancelToken}) {
    counts++;
    return count?.call() ?? Future.value(read ? 0 : 1);
  }

  @override
  Future<void> markRead(int? id, {CancelToken? cancelToken}) async {
    mutations.add(id);
    if (mutate != null) {
      await mutate!(id);
    } else {
      read = true;
    }
  }
}

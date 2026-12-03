import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../domain/models/app_notification.dart';
import '../domain/repositories/notification_repository.dart';
export '../domain/repositories/notification_repository.dart';

final notificationRepositoryProvider = Provider<NotificationRepository>(
    (ref) => DioNotificationRepository(ref.watch(apiClientProvider)));

class DioNotificationRepository implements NotificationRepository {
  const DioNotificationRepository(this.client);
  final ApiClient client;
  @override
  Future<NotificationPage> list(int page, {CancelToken? cancelToken}) async {
    if (page < 0) throw const FormatException('Invalid page');
    final r = await client.request<Object?>('/api/notifications',
        queryParameters: {'page': page, 'pageSize': 20},
        cancelToken: cancelToken);
    if (r.statusCode != 200 || r.data is! Map<String, dynamic>) {
      throw const FormatException('Invalid notification response');
    }
    final result = NotificationPage.fromJson(r.data! as Map<String, dynamic>);
    if (result.page != page) throw const FormatException('Mismatched page');
    return result;
  }

  @override
  Future<int> unreadCount({CancelToken? cancelToken}) async {
    final r = await client.request<Object?>('/api/notifications/unread-count',
        cancelToken: cancelToken);
    if (r.statusCode != 200 || r.data is! int || (r.data! as int) < 0) {
      throw const FormatException('Invalid unread count');
    }
    return r.data! as int;
  }

  @override
  Future<void> markRead(int? id, {CancelToken? cancelToken}) async {
    if (id != null && (id < 1 || id > 2147483647)) {
      throw const FormatException('Invalid notification ID');
    }
    final r = await client.request<Object?>(
        id == null
            ? '/api/notifications/read-all'
            : '/api/notifications/$id/read',
        method: 'PATCH',
        cancelToken: cancelToken,
        retryOnUnauthorized: false);
    if (r.statusCode != 204) {
      throw const FormatException('Unconfirmed notification update');
    }
  }
}

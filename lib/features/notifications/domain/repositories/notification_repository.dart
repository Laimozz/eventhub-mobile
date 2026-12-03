import 'package:dio/dio.dart';
import '../models/app_notification.dart';

abstract interface class NotificationRepository {
  Future<NotificationPage> list(int page, {CancelToken? cancelToken});
  Future<int> unreadCount({CancelToken? cancelToken});
  Future<void> markRead(int? id, {CancelToken? cancelToken});
}

import '../../../../core/utils/date_time_formatter.dart';

class AppNotification {
  AppNotification.fromJson(Map<String, dynamic> j)
      : id = _integer(j['id'], 1),
        title = _text(j['title']),
        content = _text(j['content']),
        type = _text(j['type']),
        createdAt = parseBackendUtc(j['createdAt'] as String),
        isRead = j['read'] as bool;
  final int id;
  final String? title, content, type;
  final DateTime createdAt;
  final bool isRead;
  // Current DTO supplies no related entity ID or trusted destination metadata.
  // Never interpret title/content/type or extra URL fields as a route.
  String? get internalDestination => null;
  static String? _text(Object? v) => v == null ? null : v as String;
}

int _integer(Object? v, int min) {
  if (v is! int || v < min) {
    throw const FormatException('Invalid notification integer');
  }
  return v;
}

class NotificationPage {
  NotificationPage.fromJson(Map<String, dynamic> j)
      : items = List.unmodifiable((j['items'] as List)
            .map((e) => AppNotification.fromJson(e as Map<String, dynamic>))),
        page = _integer(j['page'], 0),
        pageSize = _integer(j['pageSize'], 1),
        totalElements = _integer(j['totalElements'], 0),
        totalPages = _integer(j['totalPages'], 0) {
    if (pageSize > 100 || items.length > pageSize) {
      throw const FormatException('Invalid notification page');
    }
  }
  final List<AppNotification> items;
  final int page, pageSize, totalElements, totalPages;
  bool get hasNext => page + 1 < totalPages;
}

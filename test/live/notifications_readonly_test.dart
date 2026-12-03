import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/notifications/data/notification_repository.dart';
import 'package:eventhub_mobile/features/notifications/presentation/controllers/notifications_controller.dart';
import 'package:eventhub_mobile/features/notifications/presentation/widgets/notification_item_tile.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _Sockets extends HttpOverrides {}

void main() {
  testWidgets(
      'TASK021 CUSTOMER real GET-only repository/provider/notification UI',
      (t) async {
    late ProviderContainer c;
    late ApiClient client;
    late int length;
    late int count;
    final methods = <String>[];
    var cookie = false;
    var httpOnly = false;
    await t.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
          client = ApiClient(
              baseUrl: 'http://127.0.0.1:8080',
              secureStorage: MemorySecureBackend());
          addTearDown(client.close);
          client.dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
            methods.add('${o.method} ${o.uri.path}');
            if (o.method != 'GET' &&
                !(o.method == 'POST' && o.uri.path == '/api/auth/login')) {
              h.reject(DioException(
                  requestOptions: o, error: StateError('QA disallows writes')));
              return;
            }
            if (o.method == 'GET' &&
                o.headers['cookie']?.toString().contains('access_token=') ==
                    true) {
              cookie = true;
            }
            h.next(o);
          }, onResponse: (r, h) {
            if (r.requestOptions.uri.path == '/api/auth/login') {
              httpOnly = (r.headers['set-cookie'] ?? []).any((v) =>
                  v.contains('access_token=') &&
                  v.toLowerCase().contains('httponly'));
            }
            h.next(r);
          }));
          c = ProviderContainer(
              overrides: [apiClientProvider.overrideWithValue(client)]);
          addTearDown(c.dispose);
          expect(
              await c.read(authControllerProvider.notifier).login(
                  email: Platform.environment['EVENTHUB_TEST_EMAIL'] ?? '',
                  password:
                      Platform.environment['EVENTHUB_TEST_PASSWORD'] ?? ''),
              isTrue);
          expect(c.read(authControllerProvider).user!.role, UserRole.customer);
          c.read(appRouterProvider).go('/common/notifications');
          await t.pumpWidget(UncontrolledProviderScope(
              container: c, child: const EventHubApp()));
          final data =
              await c.read(notificationsControllerProvider.notifier).ready;
          length = data!.items.length;
          count = (await c.read(unreadCountProvider.notifier).ready)!;
          final again = await c.read(notificationRepositoryProvider).list(0);
          expect(again.items.map((n) => (n.id, n.isRead)),
              data.items.map((n) => (n.id, n.isRead)));
          expect(await c.read(notificationRepositoryProvider).unreadCount(),
              count);
        }, _Sockets()));
    await t.pumpAndSettle();
    if (length == 0) {
      expect(find.text('Bạn không có thông báo mới'), findsOneWidget);
    } else {
      expect(find.byType(NotificationItemTile), findsNWidgets(length));
    }
    expect(find.text('$count chưa đọc'), findsOneWidget);
    expect(cookie, isTrue);
    expect(httpOnly, isTrue);
    expect(
        methods.where((v) => !v.startsWith('GET ')), ['POST /api/auth/login']);
    debugPrint(
        'TASK021 real CUSTOMER GET200 list/unread-count; items=$length unread=$count; cookie reuse, exact DTO/provider/UI and repeated read state verified; no PATCH.');
    await t.pumpWidget(const SizedBox());
    await t.pump();
  }, skip: Platform.environment['EVENTHUB_RUN_NOTIFICATIONS_QA'] != 'true');
}

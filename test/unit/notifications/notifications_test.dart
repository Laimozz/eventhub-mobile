import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'dart:async';
import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/notifications/data/notification_repository.dart';
import 'package:eventhub_mobile/features/notifications/domain/models/app_notification.dart';
import 'package:eventhub_mobile/features/notifications/presentation/controllers/notifications_controller.dart';
import '../../support/notification_fixtures.dart';
import '../router/app_router_test.dart' show TestAuth, signed;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  ProviderContainer mount(FakeNotifications repo,
      {UserRole role = UserRole.customer}) {
    final c = ProviderContainer(overrides: [
      notificationRepositoryProvider.overrideWithValue(repo),
      authControllerProvider.overrideWith(() => TestAuth(signed(role)))
    ]);
    addTearDown(c.dispose);
    c.listen(notificationsControllerProvider, (_, __) {});
    return c;
  }

  test('DTO nullable fields unknown types and exact UTC/read', () {
    final n = AppNotification.fromJson(
        {...notificationJson(type: 'FUTURE'), 'title': null, 'content': null});
    expect(n.title, isNull);
    expect(n.content, isNull);
    expect(n.type, 'FUTURE');
    expect(n.isRead, isFalse);
    expect(n.createdAt, DateTime.utc(2026, 11, 29, 3));
    expect(
        () =>
            AppNotification.fromJson({...notificationJson(), 'read': 'false'}),
        throwsA(isA<TypeError>()));
    expect(() => AppNotification.fromJson({...notificationJson(), 'id': 0}),
        throwsFormatException);
  });
  for (final kind in [
    'EVENT_APPROVED',
    'BOOKING_CONFIRMED',
    'TICKETS',
    'PAYMENT_RESULT',
    'STAFF_EVENT',
    'UNKNOWN'
  ]) {
    test('no invented destination for $kind even with extra untrusted IDs/URL',
        () {
      final n = AppNotification.fromJson({
        ...notificationJson(type: kind),
        'eventId': 42,
        'bookingId': 1,
        'url': 'https://evil.example'
      });
      expect(n.internalDestination, isNull);
    });
  }
  test('repository pageSize/204 PATCH/CSRF exact no extra fields', () async {
    final adapter = FakeAdapter((r) async => response(
        r.method == 'PATCH'
            ? ''
            : r.path.endsWith('unread-count')
                ? '2'
                : jsonEncode({
                    'items': [notificationJson()],
                    'page': 0,
                    'pageSize': 20,
                    'totalElements': 1,
                    'totalPages': 1
                  }),
        r.method == 'PATCH' ? 204 : 200));
    final client = ApiClient(
        baseUrl: 'http://localhost:8080',
        cookieJar: CookieJar(),
        adapter: adapter,
        enableSession: false);
    addTearDown(client.close);
    final repo = DioNotificationRepository(client);
    expect((await repo.list(0)).items.single.id, 1);
    expect(
        adapter.requests.single.queryParameters, {'page': 0, 'pageSize': 20});
    expect(await repo.unreadCount(), 2);
    await repo.markRead(1);
    await repo.markRead(null);
    expect(adapter.requests.map((r) => r.path), [
      '/api/notifications',
      '/api/notifications/unread-count',
      '/api/notifications/1/read',
      '/api/notifications/read-all'
    ]);
    expect(
        adapter.requests
            .skip(2)
            .every((r) => r.headers['X-CSRF-Protection'] == '1'),
        isTrue);
  });
  for (final role in [
    UserRole.customer,
    UserRole.organizer,
    UserRole.staff,
    UserRole.admin
  ]) {
    test('role $role access contract', () async {
      final repo = FakeNotifications();
      final c = mount(repo, role: role);
      final data = await c.read(notificationsControllerProvider.notifier).ready;
      expect(
          data != null,
          [UserRole.customer, UserRole.organizer, UserRole.admin]
              .contains(role));
      expect(repo.reads, notificationsAllowed(signed(role)) ? 1 : 0);
    });
  }
  test('pagination merges IDs and guards duplicate next-page taps', () async {
    final repo = FakeNotifications()
      ..fetch = (p) async => notificationPage(
          page: p,
          items: [notificationJson(), if (p == 1) notificationJson(id: 2)],
          totalPages: 2);
    final c = mount(repo);
    await c.read(notificationsControllerProvider.notifier).ready;
    final n = c.read(notificationsControllerProvider.notifier);
    await Future.wait([n.loadMore(), n.loadMore()]);
    expect(
        c
            .read(notificationsControllerProvider)
            .requireValue!
            .items
            .map((e) => e.id),
        [1, 2]);
    expect(repo.reads, 2);
  });
  test('late page cannot overwrite refreshed list', () async {
    final repo = FakeNotifications()
      ..fetch = (p) async => notificationPage(page: p, totalPages: 2);
    final c = mount(repo);
    await c.read(notificationsControllerProvider.notifier).ready;
    final late = Completer<NotificationPage>();
    repo.fetch = (p) => p == 1
        ? late.future
        : Future.value(notificationPage(items: [notificationJson(id: 9)]));
    final n = c.read(notificationsControllerProvider.notifier);
    final pending = n.loadMore();
    await n.refresh();
    late.complete(notificationPage(page: 1, items: [notificationJson(id: 2)]));
    await pending;
    expect(
        c.read(notificationsControllerProvider).requireValue!.items.single.id,
        9);
  });
  test('duplicate mutation locked until authoritative reconciliation',
      () async {
    final repo = FakeNotifications();
    final c = mount(repo);
    await c.read(notificationsControllerProvider.notifier).ready;
    final gate = Completer<void>();
    repo.mutate = (_) => gate.future;
    final n = c.read(notificationsControllerProvider.notifier);
    final pending = n.markRead(1);
    await n.markRead(null);
    expect(repo.mutations, [1]);
    expect(
        c
            .read(notificationsControllerProvider)
            .requireValue!
            .items
            .single
            .isRead,
        isFalse);
    repo.read = true;
    gate.complete();
    await pending;
    expect(
        c
            .read(notificationsControllerProvider)
            .requireValue!
            .items
            .single
            .isRead,
        isTrue);
  });
  test('uncertain PATCH reconciles GET without retry or false success',
      () async {
    final repo = FakeNotifications()
      ..mutate = (_) => Future.error(TimeoutException('unknown'));
    final c = mount(repo);
    await c.read(notificationsControllerProvider.notifier).ready;
    await c.read(notificationsControllerProvider.notifier).markRead(null);
    expect(repo.mutations, [null]);
    expect(
        c
            .read(notificationsControllerProvider)
            .requireValue!
            .items
            .single
            .isRead,
        isFalse);
    expect(c.read(notificationsControllerProvider).requireValue!.message,
        isNotNull);
    expect(repo.reads, 2);
  });
  test('failed reconciliation blocks another mutation until manual GET',
      () async {
    final repo = FakeNotifications();
    final c = mount(repo);
    await c.read(notificationsControllerProvider.notifier).ready;
    repo.fetch = (_) => Future.error(StateError('offline'));
    final n = c.read(notificationsControllerProvider.notifier);
    await n.markRead(1);
    await n.markRead(null);
    expect(repo.mutations, [1]);
    expect(c.read(notificationsControllerProvider).requireValue!.uncertain,
        isTrue);
    repo.fetch =
        (_) async => notificationPage(items: [notificationJson(read: true)]);
    await n.refresh();
    expect(c.read(notificationsControllerProvider).requireValue!.uncertain,
        isFalse);
  });
  for (final logout in [true, false]) {
    test(
        'late read and mutation after ${logout ? 'logout' : 'account switch'} discarded',
        () async {
      final repo = FakeNotifications();
      final c = mount(repo);
      await c.read(notificationsControllerProvider.notifier).ready;
      final gate = Completer<void>();
      repo.mutate = (_) => gate.future;
      final pending =
          c.read(notificationsControllerProvider.notifier).markRead(1);
      repo.fetch = (_) async => notificationPage(items: [], totalPages: 0);
      (c.read(authControllerProvider.notifier) as TestAuth).emit(logout
          ? const AuthState.unauthenticated()
          : const AuthState.authenticated(
              User(id: 999, role: UserRole.organizer)));
      await c.pump();
      gate.complete();
      await pending;
      await c.pump();
      expect(c.read(notificationsControllerProvider).valueOrNull?.items ?? [],
          isEmpty);
    });
  }
  for (final status in [400, 403, 404, 500]) {
    test('PATCH HTTP$status leaves read state authoritative and sends once',
        () async {
      final repo = FakeNotifications()
        ..mutate = (_) =>
            Future.error(ServerException(status: status, message: 'rejected'));
      final c = mount(repo);
      await c.read(notificationsControllerProvider.notifier).ready;
      await c.read(notificationsControllerProvider.notifier).markRead(1);
      expect(repo.mutations, [1]);
      expect(
          c
              .read(notificationsControllerProvider)
              .requireValue!
              .items
              .single
              .isRead,
          isFalse);
      expect(repo.reads, 2);
    });
  }
  test('late unread count after account switch cannot replace new badge',
      () async {
    final old = Completer<int>();
    final repo = FakeNotifications()..count = () => old.future;
    final c = mount(repo);
    c.read(notificationForegroundProvider.notifier).state = true;
    final sub = c.listen(unreadCountProvider, (_, __) {});
    addTearDown(sub.close);
    repo.count = () async => 0;
    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(User(id: 999, role: UserRole.organizer)));
    await c.pump();
    expect(await c.read(unreadCountProvider.notifier).ready, 0);
    old.complete(99);
    await c.pump();
    expect(c.read(unreadCountProvider).valueOrNull, 0);
  });
  test('late list after logout is discarded and unread makes no guest request',
      () async {
    final repo = FakeNotifications();
    final c = mount(repo);
    await c.read(notificationsControllerProvider.notifier).ready;
    final old = Completer<NotificationPage>();
    repo.fetch = (_) => old.future;
    final pending = c.read(notificationsControllerProvider.notifier).refresh();
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await c.pump();
    old.complete(notificationPage());
    await pending;
    await c.pump();
    expect(c.read(notificationsControllerProvider).valueOrNull, isNull);
    expect(await c.read(unreadCountProvider.notifier).ready, isNull);
    expect(repo.counts, 0);
  });
  test(
      'failed new-account GET never retains previous private notification value',
      () async {
    final repo = FakeNotifications();
    final c = mount(repo);
    await c.read(notificationsControllerProvider.notifier).ready;
    repo.fetch = (_) => Future.error(StateError('new account offline'));
    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(User(id: 999, role: UserRole.organizer)));
    await c.pump();
    await expectLater(c.read(notificationsControllerProvider.notifier).ready,
        throwsStateError);
    expect(c.read(notificationsControllerProvider).valueOrNull, isNull);
  });
}

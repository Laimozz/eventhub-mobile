import 'dart:io';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/config/env_config.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/ticket_selection_controller.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/event_detail_controller.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _Sockets extends HttpOverrides {}

// Explicit opt-in creates ONE disposable CUSTOMER through normal registration.
// Never alters events, inventory, existing users, bookings or payments.
// Secure storage adapter uses memory: this is host-renderer integration, not a
// claim about Android Keystore/iOS Keychain. No credentials/cookies are logged.
void main() {
  testWidgets(
      'live CUSTOMER booking GET, persisted cookies, provider and screen',
      (tester) async {
    expect(['http://127.0.0.1:8080', 'http://localhost:8080'],
        contains(EnvConfig.apiBaseUrl));
    final storage = MemorySecureBackend();
    late ProviderContainer c;
    late ApiClient client;
    var eventId = 1;
    var missingEvent = false;
    final statuses = <String, int?>{};
    var httpOnly = false;
    var csrf = false;
    var getCookie = false;
    var registrationCookies = false;
    Future<T?> real<T>(Future<T> Function() action) => tester
        .runAsync(() => HttpOverrides.runWithHttpOverrides(action, _Sockets()));
    await real(() async {
      final guest = ApiClient(
          baseUrl: EnvConfig.apiBaseUrl,
          secureStorage: MemorySecureBackend(),
          enableSession: false);
      try {
        await expectLater(
            guest.request<Object?>('/api/bookings/events/1/ticket-types'),
            throwsA(isA<ServerException>()
                .having((e) => e.status, 'guest HTTP', 401)));
      } finally {
        guest.close();
      }
      client = ApiClient(baseUrl: EnvConfig.apiBaseUrl, secureStorage: storage);
      addTearDown(client.close);
      client.dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
        // Enforce request scope at the actual transport boundary.
        final allowed = o.method == 'GET' ||
            (o.method == 'POST' &&
                ['/api/auth/register', '/api/auth/login'].contains(o.path));
        if (!allowed) {
          h.reject(DioException(
              requestOptions: o,
              error: StateError('Forbidden integration-test mutation')));
          return;
        }
        if (o.path == '/api/auth/login') {
          csrf = o.headers['X-CSRF-Protection'].toString() == '1';
        }
        if (o.path.contains('/ticket-types')) {
          getCookie = o.headers.entries.any((e) =>
              e.key.toLowerCase() == 'cookie' &&
              e.value.toString().contains('access_token='));
        }
        h.next(o);
      }, onResponse: (r, h) {
        statuses[r.requestOptions.path] = r.statusCode;
        final headers = r.headers['set-cookie'] ?? [];
        if (r.requestOptions.path == '/api/auth/register') {
          registrationCookies = headers.isNotEmpty;
        }
        if (r.requestOptions.path == '/api/auth/login') {
          httpOnly = ['access_token=', 'refresh_token='].every((name) =>
              headers.any((s) =>
                  s.startsWith(name) && s.toLowerCase().contains('httponly')));
        }
        h.next(r);
      }, onError: (e, h) {
        statuses[e.requestOptions.path] = e.response?.statusCode;
        h.next(e);
      }));
      c = ProviderContainer(
          overrides: [apiClientProvider.overrideWithValue(client)]);
      addTearDown(c.dispose);
      final auth = c.read(authControllerProvider.notifier);
      final random = Random.secure();
      final nonce =
          List.generate(12, (_) => random.nextInt(16).toRadixString(16)).join();
      final password =
          'T011!${List.generate(32, (_) => random.nextInt(36).toRadixString(36)).join()}';
      final email =
          'task011-${DateTime.now().microsecondsSinceEpoch}-$nonce@example.test';
      expect(
          await auth.register(
              email: email,
              password: password,
              fullName: 'TASK011 disposable CUSTOMER',
              role: UserRole.customer),
          isTrue);
      expect(statuses['/api/auth/register'], 201);
      expect(registrationCookies, isFalse);
      expect(await auth.login(email: email, password: password), isTrue);
      expect(statuses['/api/auth/login'], 200);
      expect(httpOnly, isTrue);
      expect(csrf, isTrue);
      expect(c.read(authControllerProvider).user?.role, UserRole.customer);
      expect(storage.values.isNotEmpty, isTrue);
      final reopened = ApiClient(
          baseUrl: EnvConfig.apiBaseUrl,
          secureStorage: storage,
          enableSession: false);
      try {
        final identity =
            await reopened.request<Map<String, dynamic>>('/api/users/me');
        expect(identity.statusCode, 200);
        expect(identity.data?['role'], 'CUSTOMER');
      } finally {
        reopened.close();
      }
      final page = await c.read(eventRepositoryProvider).getPublicEvents();
      eventId = page.items.isEmpty ? 1 : page.items.first.id;
      try {
        final tickets =
            await c.read(bookingRepositoryProvider).getTicketTypes(eventId);
        expect(
            tickets.every((t) =>
                t.price.minorUnits >= BigInt.zero && t.remainingQuantity >= 0),
            isTrue);
      } on ServerException catch (e) {
        expect(e.status, 404);
        expect(e.code, 'REQUEST_ERROR');
        missingEvent = true;
      }
      expect(getCookie, isTrue);
      await c
          .read(ticketSelectionControllerProvider.notifier)
          .openEvent(eventId);
      final state = c.read(ticketSelectionControllerProvider);
      expect(state.phase,
          missingEvent ? SelectionPhase.error : SelectionPhase.ready);
      if (missingEvent) expect((state.error as ServerException).status, 404);
      debugPrint(
          'TASK011 live: registration201, CUSTOMER login200, HttpOnly=true, CSRF=true, cookie reopen /users/me200, guest401, booking GET=${statuses['/api/bookings/events/$eventId/ticket-types']}; public events=${page.totalElements}.');
    });
    await real(() async {
      c.read(appRouterProvider).go('/customer/events/$eventId/select-tickets');
      await tester.pumpWidget(
          UncontrolledProviderScope(container: c, child: const EventHubApp()));
      await c
          .read(ticketSelectionControllerProvider.notifier)
          .openEvent(eventId);
      try {
        await c.read(eventDetailControllerProvider(eventId).future);
      } on ServerException catch (e) {
        expect(e.status, 404);
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('Chọn vé'), findsOneWidget);
    if (missingEvent) {
      expect(find.text('Sự kiện không tồn tại hoặc chưa thể đặt vé.'),
          findsOneWidget);
      expect(
          tester
              .widget<AppButton>(find.widgetWithText(AppButton, 'Tiếp tục'))
              .onPressed,
          isNull);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose(); // cancel flow deadline timer before test teardown
  },
      skip: !const bool.fromEnvironment('RUN_BACKEND_TICKET_SELECTION'),
      timeout: const Timeout(Duration(seconds: 60)));
}

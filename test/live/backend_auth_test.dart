import 'dart:async';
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
import 'package:eventhub_mobile/core/network/auth_interceptor.dart';
import 'package:eventhub_mobile/core/storage/cookie_storage.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_form_state.dart';

// Explicit opt-in: creates two disposable accounts through the real API.
// Host Flutter renderer + real sockets; platform storage is a memory test seam.
// Never print requests, passwords, cookie values, or full Dio exceptions.
class _RealHttp extends HttpOverrides {}

class _Storage implements SecureCookieBackend {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

void main() {
  const enabled = bool.fromEnvironment('RUN_BACKEND_AUTH');
  test('live transport preflight without account creation', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final client =
          ApiClient(baseUrl: EnvConfig.apiBaseUrl, secureStorage: _Storage());
      try {
        int? status;
        try {
          await client.request<dynamic>('/api/auth/register',
              method: 'POST', data: <String, dynamic>{});
        } on ServerException catch (error) {
          status = error.status;
        }
        expect(status, 400);
      } finally {
        client.close();
      }
    }, _RealHttp());
  }, skip: !enabled, timeout: const Timeout(Duration(seconds: 30)));
  testWidgets(
      'live CUSTOMER and ORGANIZER registration, login, cookies and UI routing',
      (tester) async {
    final base = EnvConfig.apiBaseUrl;
    expect(base == 'http://127.0.0.1:8080' || base == 'http://localhost:8080',
        isTrue,
        reason:
            'This opt-in test is restricted to the authorized local backend.');
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<T?> real<T>(Future<T> Function() action) => tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(action, _RealHttp()));
    final random = Random.secure();
    final run =
        '${DateTime.now().microsecondsSinceEpoch}-${random.nextInt(1000000)}';
    for (final role in ['CUSTOMER', 'ORGANIZER']) {
      final email = 'task006-$run-${role.toLowerCase()}@example.test';
      final password =
          List.generate(32, (_) => String.fromCharCode(33 + random.nextInt(90)))
              .join();
      final storage = _Storage();
      late ApiClient client;
      late ProviderContainer container;
      final statuses = <String, int?>{};
      var cookieHeadersValid = false;
      var registrationHasCookies = false;
      RequestOptions? loginSource;
      await real(() async {
        client = ApiClient(
            baseUrl: base,
            secureStorage: storage,
            onSessionInvalidated: () => container
                .read(sessionInvalidatedEventProvider.notifier)
                .state++);
        client.dio.interceptors
            .add(InterceptorsWrapper(onResponse: (res, handler) {
          statuses[res.requestOptions.path] = res.statusCode;
          final headers = res.headers['set-cookie'] ?? [];
          if (res.requestOptions.path == '/api/auth/register') {
            registrationHasCookies = headers.isNotEmpty;
          }
          if (res.requestOptions.path == '/api/auth/login') {
            cookieHeadersValid = headers.any((v) =>
                    v.startsWith('access_token=') &&
                    v.toLowerCase().contains('httponly')) &&
                headers.any((v) =>
                    v.startsWith('refresh_token=') &&
                    v.toLowerCase().contains('httponly'));
            loginSource = res.requestOptions;
          }
          handler.next(res);
        }));
        container = ProviderContainer(
            overrides: [apiClientProvider.overrideWithValue(client)]);
      });
      addTearDown(client.close);
      addTearDown(container.dispose);
      container.read(appRouterProvider).go('/register');
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container, child: const EventHubApp()));
      await tester.pumpAndSettle();
      if (role == 'ORGANIZER') {
        await tester.tap(find.text('Ban tổ chức'));
        await tester.pump();
      }
      for (final field in {
        0: 'TASK006 disposable $role',
        1: email,
        3: password,
        4: password
      }.entries) {
        await tester.ensureVisible(find.byType(TextFormField).at(field.key));
        await tester.enterText(
            find.byType(TextFormField).at(field.key), field.value);
      }
      Future<void> submit(String label) async {
        final target = find.widgetWithText(AppButton, label);
        await tester.ensureVisible(target);
        final complete = Completer<void>();
        var started = false;
        final subscription = container.listen(authFormStateProvider, (_, next) {
          if (next.busy) {
            started = true;
          }
          if (started && !next.busy && !complete.isCompleted) {
            complete.complete();
          }
        });
        try {
          await real(() async {
            // Invoke the real rendered button's form callback in the real-clock
            // zone. Gesture dispatch is covered by offline widget tests; its
            // fake-clock zone must not capture Dio's socket response futures.
            tester.widget<AppButton>(target).onPressed!();
          });
          // Keep Flutter's fake event queue moving while real socket I/O runs.
          // Completion is provider-driven; the deadline only bounds failure.
          final deadline = Stopwatch()..start();
          while (!complete.isCompleted &&
              deadline.elapsed < const Duration(seconds: 30)) {
            await tester.pump(const Duration(milliseconds: 16));
            await real(
                () => Future<void>.delayed(const Duration(milliseconds: 16)));
          }
          expect(complete.isCompleted, isTrue,
              reason: 'Auth submission did not complete');
        } finally {
          subscription.close();
        }
        await tester.pumpAndSettle();
      }

      await submit('Đăng ký tài khoản');
      expect(statuses['/api/auth/register'], 201);
      expect(registrationHasCookies, isFalse);
      expect(container.read(authControllerProvider).isAuthenticated, isFalse);
      expect(
          find.text('Đăng ký thành công. Vui lòng đăng nhập.'), findsOneWidget);
      await real(() async {
        final jar = await client.session!.cookies.access(
            (jar) => jar.loadForRequest(Uri.parse('$base/api/users/me')));
        expect(jar.isEmpty, isTrue);
        Future<void> rejected(String path, Object body, int status) async {
          int? observed;
          try {
            await client.request<dynamic>(path, method: 'POST', data: body);
          } on ServerException catch (error) {
            observed = error.status;
          }
          expect(observed, status);
        }

        await rejected(
            '/api/auth/register',
            {
              'email': email,
              'password': password,
              'fullName': 'TASK006 duplicate',
              'role': role
            },
            409);
        await rejected(
            '/api/auth/register',
            {
              'email': email,
              'password': 'short',
              'fullName': '',
              'role': 'ADMIN'
            },
            400);
        await rejected('/api/auth/login',
            {'email': email, 'password': 'invalid-$run'}, 401);
      });
      await tester.enterText(find.byType(TextFormField).at(0), email);
      await tester.enterText(find.byType(TextFormField).at(1), password);
      await submit('Đăng nhập');
      expect(statuses['/api/auth/login'], 200);
      expect(cookieHeadersValid, isTrue);
      final user = container.read(authControllerProvider).user;
      expect(user?.role.name.toUpperCase(), role);
      expect(
          container
              .read(appRouterProvider)
              .routeInformationProvider
              .value
              .uri
              .path,
          role == 'CUSTOMER' ? '/customer/home' : '/organizer/wallet');
      await real(() async {
        final jar = await client.session!.cookies.access(
            (jar) => jar.loadForRequest(Uri.parse('$base/api/auth/refresh')));
        expect(jar.any((c) => c.name == 'access_token' && c.httpOnly), isTrue);
        expect(jar.any((c) => c.name == 'refresh_token' && c.httpOnly), isTrue);
        expect(storage.values.isNotEmpty, isTrue);
        final me = await client.request<dynamic>('/api/users/me');
        expect(me.statusCode, 200);
        expect(me.data['email'] == email, isTrue);
        // Reopen the production persistent jar against the same test backend.
        final reopened = ApiClient(baseUrl: base, secureStorage: storage);
        try {
          final again = await reopened.request<dynamic>('/api/users/me');
          expect(again.statusCode, 200);
          expect(again.data['email'] == email, isTrue);
        } finally {
          reopened.close();
        }
      });
      // No logout endpoint or TASK-007 implementation. Reject stale presentation
      // publication locally after the old session has been disposed.
      client.close();
      expect(
          container
              .read(authControllerProvider.notifier)
              .acceptVerifiedUser(user!, loginSource!),
          isFalse);
      expect(loginSource!.extra[sessionEpochKey] is int, isTrue);
      debugPrint(
          'LIVE PASS $role: 201/409/400/401/200; HttpOnly cookies; reopened jar; /users/me; actual form and role route. Account: $email');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  }, skip: !enabled, timeout: const Timeout(Duration(minutes: 3)));
}

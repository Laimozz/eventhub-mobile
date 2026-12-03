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
import 'package:eventhub_mobile/features/profile/data/profile_repository_impl.dart';
import 'package:eventhub_mobile/features/profile/domain/models/user_profile.dart';
import 'package:eventhub_mobile/features/profile/presentation/controllers/profile_controller.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _Sockets extends HttpOverrides {}

void main() {
  testWidgets('TASK022 CUSTOMER real GET-only profile repository/provider/UI',
      (t) async {
    late UserProfile profile;
    final methods = <String>[];
    var cookie = false, httpOnly = false;
    await t.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
          final client = ApiClient(
              baseUrl: 'http://127.0.0.1:8080',
              secureStorage: MemorySecureBackend());
          addTearDown(client.close);
          client.dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
            methods.add('${o.method} ${o.uri.path}');
            if (!(o.method == 'GET' && o.uri.path == '/api/users/me') &&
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
            if (r.requestOptions.path == '/api/auth/login') {
              httpOnly = (r.headers['set-cookie'] ?? []).any((v) =>
                  v.contains('access_token=') &&
                  v.toLowerCase().contains('httponly'));
            }
            h.next(r);
          }));
          final c = ProviderContainer(
              overrides: [apiClientProvider.overrideWithValue(client)]);
          addTearDown(c.dispose);
          expect(
              await c.read(authControllerProvider.notifier).login(
                  email: Platform.environment['EVENTHUB_TEST_EMAIL'] ?? '',
                  password:
                      Platform.environment['EVENTHUB_TEST_PASSWORD'] ?? ''),
              isTrue);
          expect(c.read(authControllerProvider).user!.role, UserRole.customer);
          c.read(appRouterProvider).go('/common/profile');
          await t.pumpWidget(UncontrolledProviderScope(
              container: c, child: const EventHubApp()));
          await c.read(profileControllerProvider.notifier).ready;
          profile = c.read(profileControllerProvider).requireValue!.profile!;
          expect(profile.user.id, c.read(authControllerProvider).user!.id);
          final again = await c.read(profileRepositoryProvider).get();
          expect(again.editable, profile.editable);
          expect(again.status, profile.status);
        }, _Sockets()));
    await t.pumpAndSettle();
    expect(find.text(profile.user.fullName), findsOneWidget);
    expect(find.text(profile.user.email), findsOneWidget);
    expect(cookie, isTrue);
    expect(httpOnly, isTrue);
    expect(
        methods.where((v) => !v.startsWith('GET ')), ['POST /api/auth/login']);
    debugPrint(
        'TASK022 CUSTOMER GET200 profile DTO/repository/provider/UI and HttpOnly cookie reuse PASS; repeated GET stable; no PUT or other business writes.');
    await t.pumpWidget(const SizedBox());
    await t.pump();
  }, skip: Platform.environment['EVENTHUB_RUN_PROFILE_QA'] != 'true');
}

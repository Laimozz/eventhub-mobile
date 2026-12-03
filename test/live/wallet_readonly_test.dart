import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/utils/currency_formatter.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/notifications/data/notification_repository.dart';
import 'package:eventhub_mobile/features/organizer/data/organizer_wallet_repository_impl.dart';
import 'package:eventhub_mobile/features/organizer/presentation/controllers/organizer_wallet_controller.dart';
import '../support/notification_fixtures.dart';
import '../support/wallet_fixtures.dart'
    show withdrawalOperationStoreProvider, testWithdrawalStore;
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _Sockets extends HttpOverrides {}

void main() {
  testWidgets('TASK023 real ORGANIZER GET-only wallet/history/provider/UI',
      (t) async {
    OrganizerWalletState? result;
    var cookie = false, httpOnly = false;
    final requests = <String>[];
    await t.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
          final client = ApiClient(
              baseUrl: 'http://127.0.0.1:8080',
              secureStorage: MemorySecureBackend());
          addTearDown(client.close);
          client.dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
            requests.add('${o.method} ${o.uri.path}');
            if (!(o.method == 'GET' &&
                    ['/api/organizer/wallet', '/api/organizer/withdrawals']
                        .contains(o.uri.path)) &&
                !(o.method == 'POST' && o.uri.path == '/api/auth/login')) {
              h.reject(DioException(
                  requestOptions: o,
                  error: StateError('QA prohibits financial writes')));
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
          }, onError: (e, h) {
            debugPrint(
                'TASK023 request failed: HTTP ${e.response?.statusCode ?? 0}, ${e.type.name}');
            h.next(e);
          }));
          final c = ProviderContainer(overrides: [
            apiClientProvider.overrideWithValue(client),
            withdrawalOperationStoreProvider
                .overrideWithValue(testWithdrawalStore()),
            notificationRepositoryProvider
                .overrideWithValue(FakeNotifications())
          ]);
          addTearDown(c.dispose);
          expect(
              await c.read(authControllerProvider.notifier).login(
                  email: Platform.environment['EVENTHUB_TEST_EMAIL'] ?? '',
                  password:
                      Platform.environment['EVENTHUB_TEST_PASSWORD'] ?? ''),
              isTrue);
          expect(c.read(authControllerProvider).user!.role, UserRole.organizer);
          c.read(appRouterProvider).go('/organizer/wallet');
          await t.pumpWidget(UncontrolledProviderScope(
              container: c, child: const EventHubApp()));
          await c.read(organizerWalletControllerProvider.notifier).ready;
          final data = c.read(organizerWalletControllerProvider)!;
          result = data;
          expect(data.error, isNull);
          expect(data.wallet, isNotNull);
          final again =
              await c.read(organizerWalletRepositoryProvider).wallet();
          expect([
            again.pendingBalance,
            again.availableBalance,
            again.withdrawalPendingBalance,
            again.totalWithdrawn
          ], [
            data.wallet!.pendingBalance,
            data.wallet!.availableBalance,
            data.wallet!.withdrawalPendingBalance,
            data.wallet!.totalWithdrawn
          ]);
          final history =
              await c.read(organizerWalletRepositoryProvider).history();
          expect(history.map((x) => (x.id, x.status, x.amount)),
              data.history.map((x) => (x.id, x.status, x.amount)));
        }, _Sockets()));
    final data = result;
    if (data == null) return; // runAsync already reports the original failure.
    await t.pumpAndSettle();
    expect(find.text(formatVnd(data.wallet!.availableBalance)), findsWidgets);
    if (data.wallet!.events.isEmpty) {
      expect(find.text('Chưa có doanh thu sự kiện'), findsOneWidget);
    }
    expect(cookie, isTrue);
    expect(httpOnly, isTrue);
    expect(
        requests.where((v) => !v.startsWith('GET ')), ['POST /api/auth/login']);
    debugPrint(
        'TASK023 ORGANIZER GET200 wallet/history exact DTO/cookie/provider/UI PASS; events=${data.wallet!.events.length}, history=${data.history.length}; stable repeated GET; no financial mutation.');
    await t.pumpWidget(const SizedBox());
    await t.pump();
  }, skip: Platform.environment['EVENTHUB_RUN_WALLET_QA'] != 'true');
}

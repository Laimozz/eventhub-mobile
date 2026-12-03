import 'dart:convert';
import 'dart:io';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/theme/app_theme.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/utils/qr_payload_parser.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/qr_scan_controller.dart';
import 'package:eventhub_mobile/features/staff/presentation/widgets/check_in_result_modal.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/staff_event_detail_controller.dart';
import '../../unit/core/network_error_test.dart' show FakeAdapter, response;
import '../../unit/router/app_router_test.dart' show TestAuth;

void main() {
  for (final success in [true, false]) {
    testWidgets(
        'captured real ${success ? '200 success' : '400 duplicate'} replay through QR/controller/Dio/result UI; NOT live POST',
        (t) async {
      final raw = File(
              'test/fixtures/staff_captured/${success ? 'success' : 'duplicate'}.json')
          .readAsStringSync();
      final original = jsonDecode(
          File('test/fixtures/staff_captured/success.json')
              .readAsStringSync()) as Map<String, dynamic>;
      final code = original['ticketCode'] as String;
      final adapter =
          FakeAdapter((_) async => response(raw, success ? 200 : 400));
      final client = ApiClient(
          baseUrl: 'http://localhost:8080',
          cookieJar: CookieJar(),
          adapter: adapter,
          enableSession: false);
      addTearDown(client.close);
      final c = ProviderContainer(overrides: [
        staffTicketStatsProvider(2).overrideWith((ref) async => null),
        apiClientProvider.overrideWithValue(client),
        authControllerProvider.overrideWith(() => TestAuth(
            const AuthState.authenticated(User(id: 14, role: UserRole.staff))))
      ]);
      addTearDown(c.dispose);
      expect(QrPayloadParser.classify(code), QrPayloadKind.ticketCode);
      final controller = c.read(qrScanControllerProvider(2).notifier);
      controller.start();
      await t.runAsync(() async {
        final pending = controller.detect(code);
        await controller.detect(code);
        await pending;
      });
      final state = c.read(qrScanControllerProvider(2));
      expect(state.phase, success ? ScanPhase.success : ScanPhase.rejected);
      expect(adapter.requests.length, 1);
      final request = adapter.requests.single;
      expect(request.path, '/api/staff/events/2/check-in');
      expect(request.method, 'POST');
      expect(request.headers['X-CSRF-Protection'], '1');
      expect(jsonDecode(adapter.bodies.single), {'ticketCode': code});
      await t.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: SingleChildScrollView(
                  child: CheckInResultModal(state: state)))));
      if (success) {
        expect(state.result!.ticketId, 1);
        expect(state.result!.checkedInAt,
            DateTime.utc(2026, 11, 27, 16, 39, 49, 597, 316));
        expect(find.text('Check-in thành công'), findsOneWidget);
        expect(find.text('27/11/2026 23:39 (GMT+7)'), findsOneWidget);
        expect(find.text(original['ticketType'] as String), findsOneWidget);
      } else {
        expect(find.text('Check-in thành công'), findsNothing);
        expect(
            find.textContaining('HTTP 400: Vé đã được soát'), findsOneWidget);
        expect(state.result, isNull);
      }
      controller.start();
      await t.runAsync(() => controller.detect(code));
      expect(adapter.requests.length, 1);
    });
  }
}

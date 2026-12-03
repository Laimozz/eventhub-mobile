import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/scanner_camera.dart';
import '../test/support/staff_fixtures.dart';
import '../test/unit/router/app_router_test.dart' show TestAuth, signed;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'native camera starts stops resumes explicitly and disposes; no check-in POST',
      (t) async {
    final camera = NativeScannerCamera();
    final repo = FixtureStaffRepository();
    final c = ProviderContainer(overrides: [
      scannerCameraFactoryProvider.overrideWithValue(() => camera),
      staffRepositoryProvider.overrideWithValue(repo),
      authControllerProvider
          .overrideWith(() => TestAuth(signed(UserRole.staff)))
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go('/staff/events/42/scan');
    await t.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await t.pumpAndSettle();
    Future<void> waitRunning(bool expected) async {
      for (var i = 0;
          i < 100 && camera.controller.value.isRunning != expected;
          i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(camera.controller.value.isRunning, expected,
          reason:
              'Native controller error: ${camera.controller.value.error?.errorCode}');
      await t.pumpAndSettle();
    }

    await t.ensureVisible(find.text('Bật / tiếp tục camera'));
    await t.pumpAndSettle();
    await t.tap(find.text('Bật / tiếp tục camera'));
    await waitRunning(true);
    await t.ensureVisible(find.text('Tạm dừng camera'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tạm dừng camera'));
    await waitRunning(false);
    await t.tap(find.text('Bật / tiếp tục camera'));
    await waitRunning(true);
    c.read(appRouterProvider).go('/staff/events/42');
    await t.pumpAndSettle();
    expect(repo.submissions, isEmpty);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
  });
}

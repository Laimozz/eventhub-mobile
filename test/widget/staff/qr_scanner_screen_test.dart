import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_check_in_result.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/qr_scan_controller.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/scanner_camera.dart';
import '../../support/scanner_fixtures.dart';
import '../../support/staff_fixtures.dart';
import '../../unit/router/app_router_test.dart' show TestAuth, signed;

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Inter', 'assets/fonts/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf')
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  Future<ProviderContainer> mount(WidgetTester t, FakeScannerCamera camera,
      FixtureStaffRepository repo) async {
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
    return c;
  }

  Future<void> start(WidgetTester t) async {
    await t.ensureVisible(find.text('Bật / tiếp tục camera'));
    await t.pumpAndSettle();
    await t.tap(find.text('Bật / tiếp tục camera'));
    await t.pumpAndSettle();
  }

  testWidgets('camera start, burst, loading stop, success and explicit next',
      (t) async {
    final camera = FakeScannerCamera();
    final pending = Completer<StaffCheckInResult>();
    final repo = FixtureStaffRepository()..submit = (_, __) => pending.future;
    await mount(t, camera, repo);
    expect(camera.starts, 0);
    await start(t);
    expect(camera.starts, 1);
    camera.stream.add([qaCode]);
    camera.stream.add([qaCode]);
    await t.pump();
    await t.pump();
    expect(repo.submissions.length, 1);
    expect(camera.stops, greaterThan(0));
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    pending.complete(checkInResult());
    await t.pumpAndSettle();
    expect(find.text('Check-in thành công'), findsOneWidget);
    expect(find.text('QA Attendee'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Quét vé khác'), 250);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Quét vé khác'));
    await t.pumpAndSettle();
    await t.tap(find.text('Quét vé khác'));
    await t.pumpAndSettle();
    camera.stream.add([qaCode]);
    await t.pumpAndSettle();
    expect(repo.submissions.length, 1);
  });
  for (final legacy in [true, false]) {
    testWidgets(
        legacy
            ? 'legacy Web QR explains manual fallback without POST'
            : 'already-used server message is shown without success',
        (t) async {
      final camera = FakeScannerCamera();
      final repo = FixtureStaffRepository()
        ..submit = (_, __) async => throw ServerException(
            status: 400, message: 'Vé đã được soát vào cổng lúc 10:00');
      await mount(t, camera, repo);
      await start(t);
      camera.stream
          .add([legacy ? '01234567-89ab-cdef-0123-456789abcdef' : qaCode]);
      await t.pumpAndSettle();
      expect(
          find.textContaining(legacy ? 'QR Web dạng UUID' : 'Vé đã được soát'),
          findsOneWidget);
      expect(find.text('Check-in thành công'), findsNothing);
      expect(repo.submissions.length, legacy ? 0 : 1);
    });
  }
  testWidgets(
      'external route cover pauses without provider writes during build',
      (t) async {
    final camera = FakeScannerCamera();
    final repo = FixtureStaffRepository();
    final c = await mount(t, camera, repo);
    await start(t);
    unawaited(c.read(appRouterProvider).push('/staff/events/42/lookup'));
    await t.pumpAndSettle();
    expect(c.read(qrScanControllerProvider(42)).phase, ScanPhase.paused);
    expect(camera.stops, greaterThan(0));
    expect(t.takeException(), isNull);
    camera.stream.add([qaCode]);
    await t.pump();
    expect(repo.submissions, isEmpty);
  });
  for (final denied in [true, false]) {
    testWidgets(
        'camera ${denied ? 'permission denied including Settings recovery' : 'unavailable'}',
        (t) async {
      final camera = FakeScannerCamera()
        ..error = MobileScannerException(
            errorCode: denied
                ? MobileScannerErrorCode.permissionDenied
                : MobileScannerErrorCode.unsupported);
      await mount(t, camera, FixtureStaffRepository());
      await start(t);
      expect(find.textContaining(denied ? 'Settings' : 'Camera không khả dụng'),
          findsOneWidget);
    });
  }
  testWidgets(
      'background/resume is explicit; covered manual route stops camera and retains event',
      (t) async {
    final camera = FakeScannerCamera();
    final c = await mount(t, camera, FixtureStaffRepository());
    await start(t);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(camera.starts, 1);
    expect(c.read(qrScanControllerProvider(42)).phase, ScanPhase.paused);
    await start(t);
    await t.ensureVisible(find.text('Tra cứu thủ công'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tra cứu thủ công'));
    await t.pumpAndSettle();
    expect(
        c
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        '/staff/events/42/lookup');
    expect(find.text('Check-in bằng mã đầy đủ'), findsOneWidget);
    expect(c.read(qrScanControllerProvider(42)).phase, ScanPhase.paused);
    c.read(appRouterProvider).pop();
    await t.pumpAndSettle();
    expect(camera.starts, 2);
  });
  testWidgets('logout disposes camera and late response is ignored', (t) async {
    final camera = FakeScannerCamera();
    final pending = Completer<StaffCheckInResult>();
    final repo = FixtureStaffRepository()..submit = (_, __) => pending.future;
    final c = await mount(t, camera, repo);
    await start(t);
    camera.stream.add([qaCode]);
    await t.pump();
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await t.pumpAndSettle();
    pending.complete(checkInResult());
    await t.pumpAndSettle();
    expect(camera.disposals, 1);
    expect(find.text('Check-in thành công'), findsNothing);
  });
  testWidgets('pending camera start then dispose stops before disposal',
      (t) async {
    final camera = FakeScannerCamera()..starting = Completer<void>();
    await mount(t, camera, FixtureStaffRepository());
    await t.ensureVisible(find.text('Bật / tiếp tục camera'));
    await t.pumpAndSettle();
    await t.tap(find.text('Bật / tiếp tục camera'));
    await t.pump();
    await t.pumpWidget(const SizedBox());
    await t.pump();
    camera.starting!.complete();
    await t.pumpAndSettle();
    expect(camera.disposals, 1);
    expect(camera.stops, greaterThan(0));
    expect(t.takeException(), isNull);
  });
  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (430.0, 1.3)]) {
    testWidgets('scanner and UNKNOWN real fonts $width $scale', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 1000);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final camera = FakeScannerCamera();
      final repo = FixtureStaffRepository()
        ..submit = (_, __) async =>
            throw const NetworkException(NetworkFailureKind.timeout, 'timeout');
      await mount(t, camera, repo);
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/scanner_${width.toInt()}_$scale.png'));
      await start(t);
      camera.stream.add([qaCode]);
      await t.pumpAndSettle();
      expect(find.text('Chưa rõ kết quả'), findsOneWidget);
      expect(find.text('Check-in thành công'), findsNothing);
      await t.scrollUntilVisible(find.text('Quét vé khác'), 250);
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Quét vé khác'));
      await t.pumpAndSettle();
      await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile(
              'goldens/scan_unknown_${width.toInt()}_$scale.png'));
      expect(t.takeException(), isNull);
    });
  }
}

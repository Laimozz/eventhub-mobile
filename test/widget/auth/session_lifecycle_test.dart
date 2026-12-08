import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/presentation/screens/splash_screen.dart';
import 'package:eventhub_mobile/features/auth/presentation/screens/session_controls.dart';
import '../../unit/auth/session_restore_test.dart' show SessionHarness;
import '../../unit/auth/auth_flow_test.dart' show loginResponse;
import '../../unit/core/auth_interceptor_test.dart' show seed;
import '../../unit/core/network_error_test.dart' show response;

Future<void> mount(WidgetTester tester, SessionHarness h) async {
  await tester.pumpWidget(UncontrolledProviderScope(
      container: h.container, child: const EventHubApp()));
  await tester.pump();
}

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
  testWidgets(
      'startup holds intended route on splash until verified, then restores it',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Completer<void> entered;
    late Completer<ResponseBody> gate;
    late SessionHarness h;
    late Future<void> restoring;
    await tester.runAsync(() async {
      entered = Completer<void>();
      gate = Completer<ResponseBody>();
      h = SessionHarness(refresh: (_) {
        entered.complete();
        return gate.future;
      });
      await seed(h.client);
      restoring = h.controller.restoreSession();
      await entered.future;
    });
    h.container.read(appRouterProvider).go('/customer/my-tickets');
    await mount(tester, h);
    expect(find.byType(SplashScreen), findsOneWidget);
    await expectLater(find.byType(EventHubApp),
        matchesGoldenFile('goldens/session_splash_390.png'));
    expect(
        h.container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/');
    await tester.runAsync(() async {
      gate.complete(loginResponse());
      await restoring;
    });
    await tester.pumpAndSettle();
    expect(
        h.container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/customer/my-tickets');
  });
  testWidgets(
      'recovery retains intended route; Retry uses controller and resolves without login flicker',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late SessionHarness h;
    var fail = true;
    await tester.runAsync(() async {
      h = SessionHarness(
          refresh: (_) async => fail ? response('{}', 500) : loginResponse());
      await seed(h.client);
      await h.controller.restoreSession();
    });
    h.container.read(appRouterProvider).go('/customer/my-tickets');
    await mount(tester, h);
    await tester.pumpAndSettle();
    expect(find.byType(SessionRecoveryScreen), findsOneWidget);
    await expectLater(find.byType(EventHubApp),
        matchesGoldenFile('goldens/session_recovery_390.png'));
    expect(h.state.status, AuthStatus.recoveryRequired);
    fail = false;
    await tester.runAsync(() async {
      tester
          .widget<AppButton>(find.widgetWithText(AppButton, 'Thử lại'))
          .onPressed!();
      await h.controller.restoreSession();
    });
    await tester.pumpAndSettle();
    expect(
        h.container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/customer/my-tickets');
    expect(h.refresher.requests.length, 2);
  });
  testWidgets(
      'offline logout removes private route and shows uncertainty across navigation',
      (tester) async {
    late SessionHarness h;
    await tester.runAsync(() async {
      h = SessionHarness(
          send: (o) async => throw DioException(
              requestOptions: o, type: DioExceptionType.connectionError));
      await seed(h.client);
      await h.controller.restoreSession();
    });
    h.container.read(appRouterProvider).go('/customer/profile');
    await mount(tester, h);
    await tester.pumpAndSettle();
    expect(find.byType(LogoutButton), findsOneWidget);
    await tester.runAsync(() async {
      tester
          .widget<AppButton>(find.widgetWithText(AppButton, 'Đăng xuất'))
          .onPressed!();
      await h.controller.logout();
    });
    await tester.pumpAndSettle();
    expect(h.state.isAuthenticated, isFalse);
    expect(find.textContaining('Chưa xác nhận được'), findsOneWidget);
    expect(
        h.container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/customer/home');
    h.container.read(appRouterProvider).go('/customer/my-tickets');
    await tester.pumpAndSettle();
    expect(
        h.container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/login');
  });
  testWidgets('restored Admin has a working logout action in More',
      (tester) async {
    late SessionHarness h;
    await tester.runAsync(() async {
      h = SessionHarness(refresh: (_) async => loginResponse('ADMIN'));
      await seed(h.client);
      await h.controller.restoreSession();
    });
    await mount(tester, h);
    await tester.pumpAndSettle();
    h.container.read(appRouterProvider).go('/admin/more');
    await tester.pumpAndSettle();
    expect(find.byType(LogoutButton), findsOneWidget);
    await tester.runAsync(() async {
      await h.controller.logout();
    });
    await tester.pumpAndSettle();
    expect(h.state.isAuthenticated, isFalse);
    // Unsupported is safe for guests too; an explicit public route is allowed.
    h.container.read(appRouterProvider).go('/customer/home');
    await tester.pumpAndSettle();
    expect(find.text('EventHub Mobile'), findsOneWidget);
  });
  testWidgets('recovery controls fit narrow width and large text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    late SessionHarness h;
    await tester.runAsync(() async {
      h = SessionHarness(refresh: (_) async => response('{}', 500));
      await seed(h.client);
      await h.controller.restoreSession();
    });
    await mount(tester, h);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(LogoutButton));
    expect(tester.takeException(), isNull);
  });
}

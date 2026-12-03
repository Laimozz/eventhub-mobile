import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import '../../support/booking_fixtures.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/core/widgets/loading_indicator.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_detail.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/event_detail_controller.dart';
import 'package:eventhub_mobile/features/events/presentation/widgets/event_card.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/auth/presentation/screens/login_screen.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import '../../support/detail_fixtures.dart';
import '../../unit/router/app_router_test.dart' show TestAuth;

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
  Future<ProviderContainer> mount(WidgetTester tester, DetailRepository repo,
      {String id = '42',
      bool customer = false,
      DateTime Function()? clock}) async {
    final c = ProviderContainer(overrides: [
      bookingRepositoryProvider.overrideWithValue(FixtureBookingRepository()),
      eventRepositoryProvider.overrideWithValue(repo),
      eventClockProvider.overrideWithValue(clock ?? () => detailNow),
      if (customer)
        authControllerProvider.overrideWith(() => TestAuth(
            const AuthState.authenticated(
                User(id: 1, role: UserRole.customer))))
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go('/customer/events/$id');
    await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    return c;
  }

  for (final customer in [false, true]) {
    testWidgets('F-01 mixed windows render and navigate, customer=$customer',
        (tester) async {
      final repo = DetailRepository()
        ..detail =
            (id) async => EventDetail.fromJson(mixedWindowDetailMap(id: id));
      final c = await mount(tester, repo, id: '57', customer: customer);
      await tester.pumpAndSettle();
      expect(find.text('Sự kiện 57'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Zero-duration ticket'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Vé phổ thông'), findsOneWidget);
      expect(find.text('Zero-duration ticket'), findsOneWidget);
      final zeroCard = find.ancestor(
          of: find.text('Zero-duration ticket'), matching: find.byType(Card));
      expect(
          find.descendant(of: zeroCard, matching: find.text('Đã đóng bán vé')),
          findsOneWidget);
      expect(tester.widget<AppButton>(find.byType(AppButton)).onPressed,
          isNotNull);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(AppButton));
      await tester.pumpAndSettle();
      expect(
          c
              .read(appRouterProvider)
              .routerDelegate
              .currentConfiguration
              .last
              .matchedLocation,
          customer ? '/customer/events/57/select-tickets' : '/login');
      if (!customer) {
        expect(tester.widget<LoginScreen>(find.byType(LoginScreen)).from,
            '/customer/events/57/select-tickets');
      }
      expect(repo.detailCalls, [57]);
    });
  }
  testWidgets('F-01 zero-duration ticket alone renders with disabled CTA',
      (tester) async {
    final data = mixedWindowDetailMap();
    data['ticketTypes'] = [(data['ticketTypes'] as List).last];
    final repo = DetailRepository()
      ..detail = (_) async => EventDetail.fromJson(data);
    await mount(tester, repo);
    await tester.pumpAndSettle();
    expect(tester.widget<AppButton>(find.byType(AppButton)).onPressed, isNull);
    await tester.scrollUntilVisible(find.text('Zero-duration ticket'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Zero-duration ticket'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loading, failure retry and complete real DTO rendering',
      (tester) async {
    final gate = Completer<EventDetail>();
    final repo = DetailRepository()..detail = (_) => gate.future;
    await mount(tester, repo);
    await tester.pump();
    expect(find.byType(LoadingIndicator), findsOneWidget);
    gate.completeError(const FormatException('secret'));
    await tester.pumpAndSettle();
    repo.detail = (id) async => EventDetail.fromJson(detailMap(id: id));
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Sự kiện 42'), findsOneWidget);
    expect(find.byIcon(Icons.image_outlined), findsWidgets);
    expect(find.text('Từ 150.000,25 đ'), findsOneWidget);
    expect(find.textContaining('02/12/2026 01:30'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('Vé phổ thông'), findsOneWidget);
    expect(repo.detailCalls, [42, 42]);
  });
  testWidgets(
      'invalid ID performs no request;404 is unavailable not cancelled claim',
      (tester) async {
    final repo = DetailRepository();
    final c = await mount(tester, repo, id: 'bad');
    await tester.pumpAndSettle();
    expect(find.text('Mã sự kiện không hợp lệ'), findsOneWidget);
    expect(repo.detailCalls, isEmpty);
    repo.detail = (_) async =>
        throw ServerException(status: 404, message: 'Event not available');
    c.read(appRouterProvider).go('/customer/events/42');
    await tester.pumpAndSettle();
    expect(find.text('Sự kiện không tồn tại hoặc không còn công khai'),
        findsOneWidget);
  });
  for (final customer in [false, true]) {
    testWidgets('booking CTA only navigates, customer=$customer',
        (tester) async {
      final repo = DetailRepository();
      final c = await mount(tester, repo, customer: customer);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AppButton));
      await tester.pumpAndSettle();
      final route =
          c.read(appRouterProvider).routerDelegate.currentConfiguration.last;
      expect(route.matchedLocation,
          customer ? '/customer/events/42/select-tickets' : '/login');
      if (!customer) {
        expect(tester.widget<LoginScreen>(find.byType(LoginScreen)).from,
            '/customer/events/42/select-tickets');
        expect(
            c
                .read(appRouterProvider)
                .routerDelegate
                .currentConfiguration
                .last
                .route
                .path,
            '/login');
      }
      expect(repo.detailCalls, [42]);
    });
  }
  testWidgets('sold out, future sale, ended and empty ticket CTA disabled',
      (tester) async {
    for (final status in [
      'SOLD_OUT',
      'NOT_ON_SALE',
      'SALES_ENDED',
      'UNAVAILABLE'
    ]) {
      final repo = DetailRepository()
        ..detail = (_) async =>
            EventDetail.fromJson({...detailMap(), 'salesStatus': status});
      await mount(tester, repo);
      await tester.pumpAndSettle();
      expect(
          tester.widget<AppButton>(find.byType(AppButton)).onPressed, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
  testWidgets('CTA disables at sale boundary without another request',
      (tester) async {
    var now = DateTime.utc(2026, 12, 1, 17, 59, 59);
    final repo = DetailRepository();
    await mount(tester, repo, clock: () => now);
    await tester.pumpAndSettle();
    expect(
        tester.widget<AppButton>(find.byType(AppButton)).onPressed, isNotNull);
    now = DateTime.utc(2026, 12, 1, 18);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(tester.widget<AppButton>(find.byType(AppButton)).onPressed, isNull);
    expect(repo.detailCalls, [42]);
  });

  testWidgets(
      'missing metadata and no ticket types render honest empty details',
      (tester) async {
    final repo = DetailRepository()
      ..detail = (_) async => EventDetail.fromJson({
            ...detailMap(),
            'venue': null,
            'organizerName': null,
            'description': null,
            'categoryName': null,
            'startingPrice': null,
            'ticketTypes': [],
            'suggestedEvents': []
          });
    await mount(tester, repo);
    await tester.pumpAndSettle();
    expect(find.text('Chưa có giá vé'), findsOneWidget);
    expect(tester.widget<AppButton>(find.byType(AppButton)).onPressed, isNull);
    await tester.scrollUntilVisible(find.text('Chưa có thông tin loại vé'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Chưa có thông tin loại vé'), findsOneWidget);
    expect(find.byType(EventCard), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'rapid route changes isolate stale data and autoDispose old provider',
      (tester) async {
    final gate = Completer<EventDetail>();
    final repo = DetailRepository()
      ..detail = (id) => id == 42
          ? gate.future
          : Future.value(EventDetail.fromJson(detailMap(id: id)));
    final c = await mount(tester, repo);
    await tester.pump();
    c.read(appRouterProvider).go('/customer/events/43');
    await tester.pumpAndSettle();
    gate.complete(EventDetail.fromJson(detailMap()));
    await tester.pumpAndSettle();
    expect(find.text('Sự kiện 43'), findsOneWidget);
    expect(find.text('Sự kiện 42'), findsNothing);
    expect(c.exists(eventDetailControllerProvider(42)), isFalse);
  });
  testWidgets('suggestion pushes a new public detail and back restores origin',
      (tester) async {
    final repo = DetailRepository();
    final c = await mount(tester, repo);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byType(EventCard), 500,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Gợi ý 43'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gợi ý 43'));
    await tester.pumpAndSettle();
    expect(
        c
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        '/customer/events/43');
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/customer/events/42');
  });
  for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0)]) {
    testWidgets('detail font-backed $width $scale', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(tester, DetailRepository());
      await tester.pumpAndSettle();
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/detail_${width.toInt()}_$scale.png'));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/theme/app_theme.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/app/router/route_names.dart';
import 'package:eventhub_mobile/core/widgets/loading_indicator.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_summary.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/home_events_controller.dart';
import 'package:eventhub_mobile/features/events/presentation/widgets/event_card.dart';
import '../../support/event_fixtures.dart';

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
  Future<ProviderContainer> mount(
      WidgetTester tester, FixtureEventRepository repo,
      {double scale = 1}) async {
    final c = ProviderContainer(
        overrides: [eventRepositoryProvider.overrideWithValue(repo)]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const EventHubApp())));
    return c;
  }

  testWidgets('guest home, initial loading, empty and pull to refresh',
      (tester) async {
    final repo = FixtureEventRepository();
    final gate = Completer<PublicEventPage>();
    repo.fetch = () => gate.future;
    final c = await mount(tester, repo);
    await tester.pump();
    expect(find.byType(LoadingIndicator), findsOneWidget);
    gate.complete(eventPage(empty: true));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có sự kiện nào sắp diễn ra'), findsOneWidget);
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        AppRoute.home.path);
    repo.fetch = () async => eventPage();
    await tester.drag(find.byType(ListView), const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(repo.eventCalls, 2);
    expect(find.byType(EventCard), findsWidgets);
  });
  testWidgets(
      'failure retries explicitly, rebuild and tab return do not refetch',
      (tester) async {
    final repo = FixtureEventRepository()
      ..fetch = () async => throw const FormatException('sensitive error');
    final c = await mount(tester, repo);
    await tester.pumpAndSettle();
    expect(find.text('Không thể tải dữ liệu'), findsOneWidget);
    expect(find.text('sensitive error'), findsNothing);
    repo.fetch = () async => eventPage();
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(repo.eventCalls, 2);
    final router = c.read(appRouterProvider);
    router.goNamed(AppRoute.explore.name);
    await tester.pumpAndSettle();
    // Explore now owns its own initial fetch; returning Home must not refetch.
    expect(repo.eventCalls, 3);
    router.goNamed(AppRoute.home.name);
    await tester.pumpAndSettle();
    expect(repo.eventCalls, 3);
    expect(c.read(homeEventsControllerProvider).hasValue, isTrue);
  });
  testWidgets('card renders exact data and opens existing public detail route',
      (tester) async {
    final c = await mount(tester, FixtureEventRepository());
    await tester.pumpAndSettle();
    expect(find.text('Từ 150.000,25 đ'), findsWidgets);
    expect(find.text('02/12/2026 01:30 (GMT+7)'), findsWidgets);
    await tester.tap(find.byType(EventCard).first);
    await tester.pumpAndSettle();
    expect(
        c
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        '/customer/events/42');
  });

  testWidgets(
      'all sales badges, nullable price and failed thumbnail are honest',
      (tester) async {
    for (final (status, label) in [
      ('ON_SALE', 'Đang mở bán'),
      ('SOLD_OUT', 'Hết vé'),
      ('NOT_ON_SALE', 'Sắp mở bán'),
      ('SALES_ENDED', 'Đã kết thúc bán'),
      ('UNKNOWN', 'Chưa có vé')
    ]) {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: EventCard(
                  event: EventSummary.fromJson({
                    ...eventMap(),
                    'salesStatus': status,
                    'startingPrice': null,
                    'thumbnailImageUrl':
                        'https://images.example.test/missing.png'
                  }),
                  onTap: () {}))));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(find.text('Chưa có giá vé'), findsOneWidget);
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets(
      'search opens Explore placeholder, notifications remain protected',
      (tester) async {
    final c = await mount(tester, FixtureEventRepository(empty: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tìm sự kiện, địa điểm…'));
    await tester.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        AppRoute.explore.path);
    c.read(appRouterProvider).goNamed(AppRoute.home.name);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Thông báo'));
    await tester.pumpAndSettle();
    expect(
        c
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        AppRoute.login.path);
  });
  for (final (width, scale) in [(320.0, 1.0), (390.0, 1.3), (430.0, 2.0)]) {
    testWidgets('home real fonts width$width scale$scale', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(tester, FixtureEventRepository(), scale: scale);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/home_${width.toInt()}_$scale.png'));
      await tester.drag(find.byType(ListView), const Offset(0, -650));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

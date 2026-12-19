import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/app/router/route_names.dart';
import 'package:eventhub_mobile/core/widgets/loading_indicator.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/events/domain/models/category.dart';
import 'package:eventhub_mobile/features/events/domain/models/event_summary.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/explore_events_controller.dart';
import 'package:eventhub_mobile/features/events/presentation/widgets/event_card.dart';
import 'package:eventhub_mobile/features/events/presentation/widgets/filter_bottom_sheet.dart';
import '../../support/explore_fixtures.dart';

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
  Future<ProviderContainer> mount(WidgetTester tester, ExploreRepository repo,
      {Future<List<EventCategory>>? categories}) async {
    final c = ProviderContainer(overrides: [
      eventRepositoryProvider.overrideWithValue(repo),
      if (categories != null)
        categoriesProvider.overrideWith((_) => categories),
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).goNamed(AppRoute.explore.name);
    await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    return c;
  }

  testWidgets('event loading takes priority over pending categories',
      (tester) async {
    // Keep the pagination indicator mounted below the event card.
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final events = Completer<PublicEventPage>();
    final categories = Completer<List<EventCategory>>();
    final nextPage = Completer<PublicEventPage>();
    final repo = ExploreRepository()
      ..send = (page, _) => page == 0 ? events.future : nextPage.future;
    final c = await mount(tester, repo, categories: categories.future);
    await tester.pump();
    expect(find.byType(LoadingIndicator), findsOneWidget);
    expect(tester.widget<LoadingIndicator>(find.byType(LoadingIndicator)).label,
        'Đang tìm sự kiện');

    events.complete(explorePage(0, pages: 2));
    await tester.pump();
    await tester.pump();
    expect(find.byType(EventCard), findsOneWidget);
    expect(find.byType(LoadingIndicator), findsOneWidget);
    expect(tester.widget<LoadingIndicator>(find.byType(LoadingIndicator)).label,
        'Đang tải danh mục');

    final pending =
        c.read(exploreEventsControllerProvider.notifier).loadNextPage();
    await tester.pump();
    expect(find.byType(LoadingIndicator), findsOneWidget);
    expect(tester.widget<LoadingIndicator>(find.byType(LoadingIndicator)).label,
        'Đang tải thêm');

    categories.complete(const [EventCategory(id: 1, name: 'Âm nhạc')]);
    await tester.pump();
    await tester.pump();
    expect(find.text('Âm nhạc'), findsOneWidget);
    expect(find.byType(LoadingIndicator), findsOneWidget);
    nextPage.complete(explorePage(1, ids: [43], pages: 2));
    await pending;
    await tester.pumpAndSettle();
    expect(find.byType(LoadingIndicator), findsNothing);
    expect(find.byType(EventCard), findsNWidgets(2));
    expect(repo.calls.map((call) => call.$1), [0, 1]);
  });

  testWidgets('guest loading, error, retry and empty result', (tester) async {
    final gate = Completer<PublicEventPage>();
    final repo = ExploreRepository()..send = (p, f) => gate.future;
    await mount(tester, repo);
    await tester.pump();
    expect(find.byType(LoadingIndicator), findsWidgets);
    gate.completeError(Exception('private server content'));
    await tester.pumpAndSettle();
    expect(find.text('private server content'), findsNothing);
    expect(find.text('Thử lại'), findsOneWidget);
    repo.send = (p, f) async => explorePage(p, ids: [], pages: 0);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(
        find.text('Không tìm thấy sự kiện phù hợp với bộ lọc'), findsOneWidget);
  });
  testWidgets(
      'typing debounces, category city filters apply and persist across tabs; clear resets',
      (tester) async {
    final repo = ExploreRepository();
    final c = await mount(tester, repo);
    await tester.pumpAndSettle();
    final before = repo.calls.length;
    await tester.enterText(find.byType(TextField), 'Rock');
    await tester.pump(const Duration(milliseconds: 399));
    expect(repo.calls.length, before);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(repo.calls.last.$2.search, 'Rock');
    await tester.tap(find.text('Âm nhạc'));
    await tester.pumpAndSettle();
    expect(repo.calls.last.$2.categoryId, 1);
    await tester.tap(find.byTooltip('Bộ lọc sự kiện'));
    await tester.pumpAndSettle();
    expect(find.text('Mức giá tối đa: chưa được API hỗ trợ.'), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    await tester.tap(find.text('Hà Nội'));
    await tester.ensureVisible(find.text('Áp dụng'));
    await tester.tap(find.text('Áp dụng'));
    await tester.pumpAndSettle();
    expect(repo.calls.last.$2.city, 'Hà Nội');
    expect(repo.calls.last.$2.categoryId, 1);
    expect(repo.calls.last.$2.search, 'Rock');
    c.read(appRouterProvider).goNamed(AppRoute.home.name);
    await tester.pumpAndSettle();
    c.read(appRouterProvider).goNamed(AppRoute.explore.name);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Rock');
    await tester.tap(find.text('Xóa tất cả bộ lọc'));
    await tester.pumpAndSettle();
    expect(c.read(eventFilterStateProvider).isEmpty, isTrue);
    expect(repo.calls.last.$1, 0);
  });
  testWidgets('EventCard reused; guest opens existing detail', (tester) async {
    final c = await mount(tester, ExploreRepository());
    await tester.pumpAndSettle();
    expect(find.byType(EventCard), findsOneWidget);
    await tester.tap(find.byType(EventCard));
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
      'date picker result is draft until apply; cancel preserves filters',
      (tester) async {
    final repo = ExploreRepository();
    final c = await mount(tester, repo);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Bộ lọc sự kiện'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Chọn khoảng ngày'));
    await tester.tap(find.text('Chọn khoảng ngày'));
    await tester.pumpAndSettle();
    expect(find.byType(DateRangePickerDialog), findsOneWidget);
    // Standard Material picker is framework-owned. Supply its selected result
    // to verify this feature's calendar-to-UTC handoff and apply semantics.
    Navigator.of(tester.element(find.byType(DateRangePickerDialog))).pop(
        DateTimeRange(
            start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 2)));
    await tester.pumpAndSettle();
    expect(c.read(eventFilterStateProvider).fromDate, isNull);
    await tester.ensureVisible(find.text('Áp dụng'));
    await tester.tap(find.text('Áp dụng'));
    await tester.pumpAndSettle();
    expect(repo.calls.last.$2.fromDate, DateTime.utc(2026, 11, 30, 17));
    expect(repo.calls.last.$2.toDate,
        DateTime.utc(2026, 12, 2, 16, 59, 59, 999, 999));
    await tester.tap(find.byTooltip('Bộ lọc sự kiện'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hà Nội'));
    await tester.tap(find.byTooltip('Đóng bảng lọc'));
    await tester.pumpAndSettle();
    expect(c.read(eventFilterStateProvider).city, isNull);
  });
  testWidgets('scroll loads next page and retains previous cards',
      (tester) async {
    final repo = ExploreRepository()
      ..send = (p, f) async =>
          explorePage(p, ids: p == 0 ? [1, 2, 3] : [4], pages: 2);
    final c = await mount(tester, repo);
    await tester.pumpAndSettle();
    for (var i = 0; i < 7 && repo.calls.length < 2; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
    }
    expect(repo.calls.map((e) => e.$1), [0, 1]);
    expect(
        c
            .read(exploreEventsControllerProvider)
            .requireValue
            .page
            .items
            .map((e) => e.id),
        [1, 2, 3, 4]);
  });
  for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0)]) {
    testWidgets('Explore and filter sheet real fonts $width $scale',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(tester, ExploreRepository());
      await tester.pumpAndSettle();
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/explore_${width.toInt()}_$scale.png'));
      await tester.tap(find.byTooltip('Bộ lọc sự kiện'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(FilterBottomSheet),
          matchesGoldenFile('goldens/filter_${width.toInt()}_$scale.png'));
      await tester.ensureVisible(find.text('Áp dụng'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byTooltip('Đóng bảng lọc'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Đóng bảng lọc'));
      await tester.pumpAndSettle();
    });
  }
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/theme/app_theme.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/widgets/status_badge.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/admin/statistics/data/admin_statistics_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/statistics/domain/models/admin_statistics.dart';
import 'package:eventhub_mobile/features/admin/statistics/presentation/controllers/admin_statistics_controller.dart';
import 'package:eventhub_mobile/features/admin/statistics/presentation/screens/admin_statistics_screen.dart';
import '../../../support/admin_statistics_fixtures.dart';
import '../../../unit/router/app_router_test.dart' show TestAuth, signed;
import '../../../unit/core/auth_interceptor_test.dart' show makeClient;
import '../../../unit/core/network_error_test.dart' show FakeAdapter, response;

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
  Future<ProviderContainer> mount(WidgetTester t, FakeAdminStatistics repo,
      {double width = 390, double scale = 1, bool settle = true}) async {
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final c = ProviderContainer(overrides: [
      adminStatisticsRepositoryProvider.overrideWithValue(repo),
      apiClientProvider.overrideWithValue(
          makeClient(FakeAdapter((_) async => response('', 204)))),
      authControllerProvider
          .overrideWith(() => TestAuth(signed(UserRole.admin))),
    ]);
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          debugShowCheckedModeBanner: false,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!),
          home: const Scaffold(body: SafeArea(child: AdminStatisticsScreen())),
        )));
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
    }
    return c;
  }

  Future<void> reveal(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
  }

  testWidgets(
      'exact metrics, source definitions, four sections, period control and unknown status',
      (t) async {
    final repo = FakeAdminStatistics();
    await mount(t, repo);
    expect(find.text('Tổng người dùng'), findsOneWidget);
    expect(find.text('9.007.199.254.740.993,01 ₫'), findsOneWidget);
    expect(find.textContaining('Phí tháng (5%): 0,0005 ₫'), findsOneWidget);
    expect(find.text('9 sự kiện · 75,0%'), findsOneWidget);
    expect(find.text('Âm nhạc'), findsOneWidget);
    expect(
        t
            .widget<StatusBadge>(find.byWidgetPredicate(
                (w) => w is StatusBadge && w.label == 'Trạng thái mới'))
            .tone,
        StatusTone.neutral);
    expect(find.textContaining('14.2%'), findsNothing);
    expect(find.text('Hôm nay'), findsNothing);
    expect(find.text('7 ngày qua'), findsNothing);
    await reveal(t, find.text('12 tháng'));
    await t.tap(find.text('12 tháng'));
    await t.pumpAndSettle();
    expect(repo.calls.where((s) => s.startsWith('monthly')),
        ['monthly/6', 'monthly/12']);
    expect(repo.calls.where((s) => s == 'overview'), hasLength(1));
    expect(t.takeException(), isNull);
  });
  testWidgets('partial error and retry leave valid sections intact', (t) async {
    final repo = FakeAdminStatistics()
      ..onMonthly = (_) async =>
          throw const NetworkException(NetworkFailureKind.timeout, 'timeout');
    await mount(t, repo);
    expect(find.text('Tổng người dùng'), findsOneWidget);
    expect(find.text('Âm nhạc'), findsOneWidget);
    expect(
        find.text('Kết nối quá thời gian chờ. Hãy thử lại.'), findsOneWidget);
    await reveal(t, find.text('Thử lại'));
    repo.onMonthly = null;
    await t.tap(find.text('Thử lại'));
    await t.pumpAndSettle();
    expect(find.text('T11/26 (2026-11)'), findsOneWidget);
    expect(repo.calls.where((s) => s == 'overview'), hasLength(1));
  });
  testWidgets('unavailable financial values and empty lists never become zero',
      (t) async {
    final repo = FakeAdminStatistics();
    repo.onOverview = () async => AdminOverview.fromJson({
          'totalUsers': 0,
          'totalEvents': 0,
          'totalTicketsSold': 0,
          'revenueUnavailableReason': 'Đang đối soát'
        });
    repo.onMonthly = (_) async => [];
    repo.onStatuses = () async => [];
    repo.onCategories = () async => [];
    await mount(t, repo);
    expect(find.text('Chưa có dữ liệu'), findsNWidgets(7));
    expect(find.text('Chưa có số liệu'), findsNWidgets(3));
    expect(find.text('Doanh thu chưa khả dụng: Đang đối soát'), findsOneWidget);
    expect(find.text('0 ₫'), findsNothing);
    await expectLater(
        find.byType(Scaffold), matchesGoldenFile('goldens/unavailable.png'));
    await reveal(t, find.text('Theo danh mục'));
    await expectLater(
        find.byType(Scaffold), matchesGoldenFile('goldens/empty.png'));
  });
  testWidgets('loading independent sections and late logout hides data',
      (t) async {
    final gate = Completer<AdminOverview>();
    final repo = FakeAdminStatistics()..onOverview = () => gate.future;
    final c = await mount(t, repo, settle: false);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await expectLater(
        find.byType(Scaffold), matchesGoldenFile('goldens/loading.png'));
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await t.pumpAndSettle();
    gate.complete(overviewFixture());
    await t.pumpAndSettle();
    expect(find.text('Tổng người dùng'), findsNothing);
    expect(find.text('Âm nhạc'), findsNothing);
  });
  testWidgets('403 bounded retry error and no automatic refresh loop',
      (t) async {
    final repo = FakeAdminStatistics()
      ..onOverview = () async =>
          throw ServerException(status: 403, message: 'private detail');
    await mount(t, repo);
    expect(find.text('Tài khoản không có quyền xem thống kê.'), findsOneWidget);
    expect(find.textContaining('private detail'), findsNothing);
    await t.pump(const Duration(seconds: 30));
    expect(repo.calls, hasLength(4));
    await expectLater(
        find.byType(Scaffold), matchesGoldenFile('goldens/error.png'));
  });
  testWidgets('background pauses reads and resume refreshes all sections',
      (t) async {
    final repo = FakeAdminStatistics();
    final c = await mount(t, repo);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pumpAndSettle();
    c.invalidate(adminOverviewProvider);
    await t.pumpAndSettle();
    expect(repo.calls, hasLength(4));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(repo.calls, hasLength(8));
    await reveal(t, find.byTooltip('Tải lại thống kê'));
    await t.tap(find.byTooltip('Tải lại thống kê'));
    await t.pumpAndSettle();
    expect(repo.calls, hasLength(12));
  });
  for (final width in [320.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('responsive exact values ${width.toInt()} scale $scale',
          (t) async {
        final semantics = t.ensureSemantics();
        await mount(t, FakeAdminStatistics(), width: width, scale: scale);
        expect(t.takeException(), isNull);
        await expectLater(find.byType(Scaffold),
            matchesGoldenFile('goldens/overview_${width.toInt()}_$scale.png'));
        await reveal(t, find.text('Số dư khả dụng'));
        expect(
            find.bySemanticsLabel('Số dư khả dụng: 9.007.199.254.740.993,01 ₫'),
            findsOneWidget);
        expect(t.takeException(), isNull);
        await reveal(t, find.text('Theo tháng'));
        await expectLater(find.byType(Scaffold),
            matchesGoldenFile('goldens/monthly_${width.toInt()}_$scale.png'));
        expect(t.takeException(), isNull);
        await reveal(t, find.text('Trạng thái sự kiện'));
        await expectLater(find.byType(Scaffold),
            matchesGoldenFile('goldens/breakdown_${width.toInt()}_$scale.png'));
        await reveal(t, find.text('Âm nhạc'));
        expect(t.takeException(), isNull);
        semantics.dispose();
      });
    }
  }
}

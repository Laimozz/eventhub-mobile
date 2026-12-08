import 'package:eventhub_mobile/features/admin/events/data/admin_events_repository_impl.dart';
import '../../support/admin_event_fixtures.dart';
import 'package:eventhub_mobile/features/admin/statistics/data/admin_statistics_repository_impl.dart';
import '../../support/admin_statistics_fixtures.dart';
import 'package:eventhub_mobile/features/admin/users/data/admin_users_repository_impl.dart';
import '../../support/admin_user_fixtures.dart';
import 'package:eventhub_mobile/features/admin/categories/data/admin_categories_repository_impl.dart';
import '../../support/admin_category_fixtures.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/data/admin_withdrawals_repository_impl.dart';
import '../../support/admin_withdrawal_fixtures.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/app/router/admin_shell.dart';
import 'package:eventhub_mobile/app/theme/app_theme.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/organizer/data/organizer_wallet_repository_impl.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/profile/data/profile_repository_impl.dart';
import 'package:eventhub_mobile/features/profile/domain/models/user_profile.dart';
import 'package:eventhub_mobile/features/notifications/data/notification_repository.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import '../../support/profile_fixtures.dart';
import '../../support/notification_fixtures.dart';
import '../../support/event_fixtures.dart';
import '../../support/wallet_fixtures.dart';
import '../../unit/router/app_router_test.dart' show TestAuth, signed;
import '../../unit/core/auth_interceptor_test.dart' show makeClient;
import '../../unit/core/network_error_test.dart' show FakeAdapter, response;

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
    WidgetTester t, {
    FakeProfile? profile,
    AuthState? initial,
    double scale = 1,
    double keyboard = 0,
    FakeAdapter? adapter,
  }) async {
    final c = ProviderContainer(overrides: [
      adminWithdrawalsRepositoryProvider
          .overrideWithValue(FakeAdminWithdrawals()),
      adminEventsRepositoryProvider.overrideWithValue(FakeAdminEvents()),
      adminUsersRepositoryProvider.overrideWithValue(FakeAdminUsers()),
      adminCategoriesRepositoryProvider
          .overrideWithValue(FakeAdminCategories()),
      adminStatisticsRepositoryProvider
          .overrideWithValue(FakeAdminStatistics()),
      apiClientProvider.overrideWithValue(
          makeClient(adapter ?? FakeAdapter((_) async => response('', 204)))),
      authControllerProvider
          .overrideWith(() => TestAuth(initial ?? signed(UserRole.admin))),
      profileRepositoryProvider.overrideWithValue(profile ??
          (FakeProfile()
            ..value = UserProfile.fromJson(profileJson(role: 'ADMIN')))),
      notificationRepositoryProvider.overrideWithValue(FakeNotifications()),
      eventRepositoryProvider
          .overrideWithValue(FixtureEventRepository(empty: true)),
      organizerWalletRepositoryProvider.overrideWithValue(FakeWallet()),
      withdrawalOperationStoreProvider.overrideWithValue(testWithdrawalStore()),
    ]);
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          routerConfig: c.read(appRouterProvider),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  padding: const EdgeInsets.only(top: 24, bottom: 24),
                  viewInsets: EdgeInsets.only(bottom: keyboard)),
              child: child!),
        )));
    if (initial?.status == AuthStatus.initial) {
      await t.pump();
    } else {
      await t.pumpAndSettle();
    }
    return c;
  }

  Future<void> tap(WidgetTester t, String label) async {
    await t.ensureVisible(find.text(label).last);
    await t.tap(find.text(label).last);
    await t.pumpAndSettle();
  }

  testWidgets(
      'all tabs More placeholders shared profile notifications and logout',
      (t) async {
    final adapter = FakeAdapter((_) async => response('', 204));
    final c = await mount(t, adapter: adapter);
    final router = c.read(appRouterProvider);
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/admin/events/pending');
    expect(find.byType(AdminShell), findsOneWidget);
    for (final (label, path) in [
      ('Thống kê', '/admin/statistics'),
      ('Rút tiền', '/admin/withdrawals'),
      ('Thêm', '/admin/more')
    ]) {
      await tap(t, label);
      expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
          path);
    }
    for (final (label, path) in [
      ('Người dùng', '/admin/users'),
      ('Danh mục', '/admin/categories')
    ]) {
      await tap(t, label);
      expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
          path);
      if (path == '/admin/users') {
        expect(find.text('Quản lý người dùng'), findsOneWidget);
      } else {
        expect(find.text('Quản lý danh mục'), findsOneWidget);
      }
      await t.tap(find.byTooltip('Quay lại'));
      await t.pumpAndSettle();
    }
    await tap(t, 'Tài khoản');
    expect(find.text('Nguyễn Minh An'), findsOneWidget);
    expect(find.text('Quản trị viên'), findsOneWidget);
    await tap(t, 'Chỉnh sửa thông tin cá nhân');
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/common/profile/edit');
    router.pop();
    await t.pumpAndSettle();
    await tap(t, 'Đổi mật khẩu');
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/common/profile/password');
    router.go('/admin/events/pending');
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.notifications_outlined));
    await t.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/common/notifications');
    expect(find.text('Đặt vé thành công'), findsOneWidget);
    router.go('/admin/more');
    await t.pumpAndSettle();
    await tap(t, 'Đăng xuất');
    expect(c.read(authControllerProvider).isAuthenticated, isFalse);
    expect(find.byType(AdminShell), findsNothing);
    if (router.canPop()) {
      router.pop();
      await t.pumpAndSettle();
    }
    expect(find.text('Quản trị viên'), findsNothing);
    expect(adapter.requests.where((r) => r.path.startsWith('/api/admin')),
        isEmpty);
    expect(adapter.requests.map((r) => r.path), ['/api/auth/logout']);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'restore direct detail stable router expiration and role switches',
      (t) async {
    final c = await mount(t, initial: const AuthState.initial());
    final router = c.read(appRouterProvider);
    final auth = c.read(authControllerProvider.notifier) as TestAuth;
    router.go('/admin/events/pending/42');
    await t.pump();
    await t.pump();
    expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation, '/');
    auth.emit(signed(UserRole.admin));
    await t.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/admin/events/pending/42');
    expect(identical(router, c.read(appRouterProvider)), isTrue);
    await t.tap(find.byTooltip('Quay lại'));
    await t.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/admin/events/pending');
    c.read(sessionExpiredEventProvider.notifier).state++;
    await t.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/login');
    expect(find.byType(AdminShell), findsNothing);
    auth.emit(signed(UserRole.admin));
    await t.pumpAndSettle();
    auth.emit(signed(UserRole.customer));
    await t.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/customer/home');
    expect(find.byType(AdminShell), findsNothing);
    auth.emit(signed(UserRole.admin));
    router.go('/admin/more');
    await t.pumpAndSettle();
    auth.emit(signed(UserRole.organizer));
    await t.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/organizer/wallet');
    expect(find.byType(AdminShell), findsNothing);
  });
  testWidgets('late Admin profile cannot leak into switched Customer account',
      (t) async {
    final gate = Completer<UserProfile>();
    final repo = FakeProfile()..fetch = () => gate.future;
    final c = await mount(t, profile: repo);
    final router = c.read(appRouterProvider);
    router.go('/common/profile');
    await t.pump();
    await t.pump();
    repo.fetch = null;
    repo.value = UserProfile.fromJson(profileJson(id: 2));
    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(User(id: 2, role: UserRole.customer)));
    await t.pumpAndSettle();
    gate.complete(UserProfile.fromJson(
        profileJson(name: 'Private Admin Identity', role: 'ADMIN')));
    await t.pumpAndSettle();
    expect(find.text('Private Admin Identity'), findsNothing);
    expect(find.text('Khách hàng'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  for (final width in [320.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('font-backed Admin shell $width $scale SafeArea keyboard',
          (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 800);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);
        final c = await mount(t, scale: scale);
        expect(t.takeException(), isNull);
        await expectLater(find.byType(Scaffold),
            matchesGoldenFile('goldens/shell_${width.toInt()}_$scale.png'));
        await tap(t, 'Thêm');
        expect(t.takeException(), isNull);
        await expectLater(find.byType(Scaffold),
            matchesGoldenFile('goldens/more_${width.toInt()}_$scale.png'));
        c.read(appRouterProvider).go('/common/profile/edit');
        await t.pumpAndSettle();
        final field = find.byType(TextFormField).first;
        await t.tap(field);
        await t.pump();
        t.view.viewInsets = const FakeViewPadding(bottom: 300);
        addTearDown(t.view.resetViewInsets);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}

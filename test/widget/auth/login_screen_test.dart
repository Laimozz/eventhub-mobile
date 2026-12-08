import 'package:eventhub_mobile/features/admin/events/data/admin_events_repository_impl.dart';
import '../../support/admin_event_fixtures.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import '../../support/staff_fixtures.dart';
import '../../support/wallet_fixtures.dart'
    show withdrawalOperationStoreProvider, testWithdrawalStore;
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/app/router/route_names.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/features/auth/data/auth_repository_impl.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/domain/repositories/auth_repository.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/auth/presentation/screens/login_screen.dart';
import 'package:eventhub_mobile/features/auth/presentation/screens/register_screen.dart';
import '../../unit/core/auth_interceptor_test.dart' show makeClient;
import '../../unit/core/network_error_test.dart' show FakeAdapter, response;

class FormRepository implements AuthRepository {
  @override
  Future<LoginResult?> restore({bool retryStorage = false}) =>
      throw UnimplementedError();
  @override
  Future<void> logout() => throw UnimplementedError();
  int logins = 0, registrations = 0;
  UserRole role = UserRole.customer;
  UserRole? registeredRole;
  Object? failure;
  Completer<void>? gate;
  @override
  Future<LoginResult> login(
      {required String email, required String password}) async {
    logins++;
    await gate?.future;
    if (failure != null) throw failure!;
    return LoginResult(User(id: 1, role: role), 0);
  }

  @override
  Future<void> register(
      {required String email,
      required String password,
      required String fullName,
      required UserRole role,
      String? phone}) async {
    registrations++;
    registeredRole = role;
    await gate?.future;
    if (failure != null) throw failure!;
  }
}

Future<ProviderContainer> mount(WidgetTester tester, FormRepository repository,
    {String location = '/login', double width = 390, double scale = 1}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = makeClient(FakeAdapter((_) async => response('', 204)));
  final container = ProviderContainer(overrides: [
    adminEventsRepositoryProvider.overrideWithValue(FakeAdminEvents()),
    withdrawalOperationStoreProvider.overrideWithValue(testWithdrawalStore()),
    staffRepositoryProvider.overrideWithValue(FixtureStaffRepository()),
    apiClientProvider.overrideWithValue(client),
    authRepositoryProvider.overrideWithValue(repository)
  ]);
  addTearDown(container.dispose);
  container.read(appRouterProvider).go(location);
  await tester.pumpWidget(UncontrolledProviderScope(
      container: container, child: const EventHubApp()));
  await tester.pumpAndSettle();
  return container;
}

Finder button(String label) => find.widgetWithText(AppButton, label);
Future<void> tap(WidgetTester tester, String label) async {
  final target = button(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pump();
}

Future<void> fillLogin(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField).at(0), 'user@example.test');
  await tester.enterText(find.byType(TextFormField).at(1), '12345678');
}

Future<void> fillRegister(WidgetTester tester) async {
  final fields = find.byType(TextFormField);
  for (final entry in {
    0: 'Test User',
    1: 'user@example.test',
    3: '12345678',
    4: '12345678'
  }.entries) {
    await tester.ensureVisible(fields.at(entry.key));
    await tester.enterText(fields.at(entry.key), entry.value);
  }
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
  testWidgets('empty and malformed login stay local; password reveal works',
      (tester) async {
    final repo = FormRepository();
    await mount(tester, repo);
    await tap(tester, 'Đăng nhập');
    expect(find.text('Vui lòng nhập email'), findsOneWidget);
    expect(find.text('Vui lòng nhập mật khẩu'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'invalid');
    await tap(tester, 'Đăng nhập');
    expect(find.text('Email không hợp lệ'), findsOneWidget);
    expect(repo.logins, 0);
    await tester.tap(find.byTooltip('Hiện mật khẩu'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField).last).obscureText,
        isFalse);
  });
  testWidgets(
      'pending login disables fields and duplicate submits; safe error is visible',
      (tester) async {
    final repo = FormRepository()
      ..gate = Completer<void>()
      ..failure = ServerException(status: 401, message: 'internal secret');
    await mount(tester, repo);
    await fillLogin(tester);
    await tap(tester, 'Đăng nhập');
    expect(tester.widget<AppButton>(button('Đăng nhập')).isLoading, isTrue);
    expect(tester.widget<TextField>(find.byType(TextField).first).enabled,
        isFalse);
    await tester.tap(button('Đăng nhập'));
    expect(repo.logins, 1);
    repo.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Email hoặc mật khẩu không chính xác'), findsOneWidget);
    expect(find.textContaining('internal secret'), findsNothing);
  });
  for (final entry in {
    UserRole.customer: '/customer/home',
    UserRole.staff: '/staff/events',
    UserRole.organizer: '/organizer/wallet',
    UserRole.admin: '/admin/events/pending'
  }.entries) {
    testWidgets('login delegates ${entry.key} landing to existing router',
        (tester) async {
      final container = await mount(tester, FormRepository()..role = entry.key);
      await fillLogin(tester);
      await tap(tester, 'Đăng nhập');
      await tester.pumpAndSettle();
      expect(
          container
              .read(appRouterProvider)
              .routeInformationProvider
              .value
              .uri
              .path,
          entry.value);
      expect(container.read(authControllerProvider).user!.role, entry.key);
    });
  }
  testWidgets('login restores safe Customer target', (tester) async {
    final container = await mount(tester, FormRepository(),
        location: '/login?from=%2Fcustomer%2Fmy-tickets');
    await fillLogin(tester);
    await tap(tester, 'Đăng nhập');
    await tester.pumpAndSettle();
    expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        AppRoute.tickets.path);
  });
  testWidgets(
      'register validates password/confirmation then 201 flow returns login notice without auth',
      (tester) async {
    final repo = FormRepository();
    final container = await mount(tester, repo,
        location: '/register?from=%2Fcustomer%2Fmy-tickets');
    await tester.tap(find.text('Ban tổ chức'));
    await tester.pump();
    await fillRegister(tester);
    await tester.enterText(find.byType(TextFormField).at(3), 'short');
    await tap(tester, 'Đăng ký tài khoản');
    expect(find.text('Mật khẩu tối thiểu 8 ký tự'), findsOneWidget);
    expect(find.text('Mật khẩu xác nhận chưa khớp'), findsOneWidget);
    expect(repo.registrations, 0);
    await fillRegister(tester);
    await tap(tester, 'Đăng ký tài khoản');
    await tester.pumpAndSettle();
    expect(repo.registeredRole, UserRole.organizer);
    expect(container.read(authControllerProvider).isAuthenticated, isFalse);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(
        find.text('Đăng ký thành công. Vui lòng đăng nhập.'), findsOneWidget);
    expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .queryParameters['from'],
        '/customer/my-tickets');
  });
  testWidgets(
      'duplicate email is displayed inline; correction clears stale server error',
      (tester) async {
    final repo = FormRepository()
      ..failure = ServerException(status: 409, message: 'secret');
    await mount(tester, repo, location: '/register');
    await fillRegister(tester);
    await tap(tester, 'Đăng ký tài khoản');
    await tester.pumpAndSettle();
    expect(find.text('Email đã được sử dụng'), findsWidgets);
    await tester.ensureVisible(find.byType(TextFormField).at(1));
    await tester.enterText(
        find.byType(TextFormField).at(1), 'new@example.test');
    await tester.pump();
    expect(find.text('Email đã được sử dụng'), findsNothing);
  });
  testWidgets('login/register links preserve only safe internal destination',
      (tester) async {
    final container = await mount(tester, FormRepository(),
        location: '/login?from=https%3A%2F%2Fevil.test');
    await tap(tester, 'Chưa có tài khoản? Đăng ký ngay');
    await tester.pumpAndSettle();
    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .queryParameters,
        isEmpty);
  });
  testWidgets(
      'pending registration blocks duplicate taps and displays network failure',
      (tester) async {
    final repo = FormRepository()
      ..gate = Completer<void>()
      ..failure = const NetworkException(NetworkFailureKind.offline, 'secret');
    await mount(tester, repo, location: '/register');
    await fillRegister(tester);
    await tap(tester, 'Đăng ký tài khoản');
    expect(tester.widget<AppButton>(button('Đăng ký tài khoản')).isLoading,
        isTrue);
    await tester.tap(button('Đăng ký tài khoản'));
    expect(repo.registrations, 1);
    repo.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Không thể kết nối. Kiểm tra mạng và thử lại.'),
        findsOneWidget);
    expect(find.byType(RegisterScreen), findsOneWidget);
  });
  for (final location in ['/login', '/register']) {
    testWidgets('$location fits 320 at 2x text with keyboard and safe area',
        (tester) async {
      await mount(tester, FormRepository(),
          location: location, width: 320, scale: 2);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.view.resetPadding);
      await tester.pump();
      final fieldContext = tester.element(find.byType(TextFormField).first);
      expect(MediaQuery.textScalerOf(fieldContext).scale(10), 20);
      expect(
          MediaQuery.viewInsetsOf(tester.element(find.byType(Scaffold).first))
              .bottom,
          300);
      await tester.ensureVisible(
          button(location == '/login' ? 'Đăng nhập' : 'Đăng ký tài khoản'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
  for (final location in ['/login', '/register']) {
    testWidgets('$location real-font visual baseline', (tester) async {
      await mount(tester, FormRepository(), location: location);
      await expectLater(find.byType(EventHubApp),
          matchesGoldenFile('goldens/${location.substring(1)}_390.png'));
    });
  }
}

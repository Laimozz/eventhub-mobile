import 'package:eventhub_mobile/features/admin/events/data/admin_events_repository_impl.dart';
import '../../support/admin_event_fixtures.dart';
import 'package:eventhub_mobile/features/organizer/data/organizer_wallet_repository_impl.dart';
import '../../support/wallet_fixtures.dart';
import 'package:eventhub_mobile/features/profile/data/profile_repository_impl.dart';
import '../../support/profile_fixtures.dart';
import 'package:eventhub_mobile/features/notifications/data/notification_repository.dart';
import '../../support/notification_fixtures.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import '../../support/staff_fixtures.dart';
import 'package:eventhub_mobile/features/tickets/data/ticket_repository_impl.dart';
import 'package:eventhub_mobile/features/tickets/domain/models/electronic_ticket.dart';
import '../../support/ticket_fixtures.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import '../../support/booking_fixtures.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import '../../support/event_fixtures.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/theme/app_theme.dart';
import 'package:eventhub_mobile/app/theme/app_colors.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/app/router/route_names.dart';
import 'package:eventhub_mobile/app/router/redirect_policy.dart';
import 'package:eventhub_mobile/app/router/scaffold_with_bottom_nav.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/network/api_endpoints.dart';
import '../core/auth_interceptor_test.dart' show makeClient, rotated;
import '../core/network_error_test.dart' show FakeAdapter, response;

class TestAuth extends AuthController {
  TestAuth(this.initial);
  final AuthState initial;
  @override
  AuthState build() {
    super.build();
    return initial;
  }

  void emit(AuthState next) => state = next;
}

AuthState signed(UserRole role) =>
    AuthState.authenticated(User(id: 1, role: role));
String location(AppRoute r) =>
    r.path
        .replaceAll(':id', '42')
        .replaceAll(':eventId', '42')
        .replaceAll(':bookingId', '73')
        .replaceAll(':requestId', '42') +
    (r.isPayment ? '?bookingId=73' : '');
String settle(AuthState auth, String start) {
  var next = start;
  final seen = <String>{};
  for (var i = 0; i < 5; i++) {
    expect(seen.add(next), isTrue, reason: 'redirect cycle: $seen -> $next');
    final redirect = redirectFor(auth, Uri.parse(next));
    if (redirect == null) return next;
    next = redirect;
  }
  fail('redirect limit exceeded for $start');
}

void main() {
  test('ticket booking query accepts only one backend Integer ID', () {
    expect(safeDestination('/customer/my-tickets?bookingId=73'),
        '/customer/my-tickets?bookingId=73');
    for (final query in [
      'bookingId=2147483648',
      'bookingId=999999999999999999999',
      'bookingId=0',
      'bookingId=73&bookingId=74',
      'bookingId=73&status=VALID'
    ]) {
      expect(safeDestination('/customer/my-tickets?$query'), isNull);
    }
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, path) in [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Inter', 'assets/fonts/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf')
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  const guest = AuthState.unauthenticated();
  const customerRoutes = [
    AppRoute.selectTickets,
    AppRoute.draftCheckout,
    AppRoute.checkout,
    AppRoute.payment,
    AppRoute.paymentResult,
    AppRoute.tickets,
    AppRoute.bookings,
    AppRoute.booking,
    AppRoute.customerProfile
  ];
  const staffRoutes = [
    AppRoute.staffEvents,
    AppRoute.staffEvent,
    AppRoute.scan,
    AppRoute.lookup
  ];
  const organizerRoutes = [AppRoute.wallet, AppRoute.withdrawal];
  const sharedRoutes = [
    AppRoute.profile,
    AppRoute.editProfile,
    AppRoute.password
  ];
  const publicRoutes = [AppRoute.home, AppRoute.explore, AppRoute.event];

  test('guest exact public allowlist excludes ticket selection', () {
    for (final r in [...publicRoutes, AppRoute.login, AppRoute.register]) {
      expect(redirectFor(guest, Uri.parse(location(r))), isNull);
    }
    for (final r in [
      ...customerRoutes,
      ...sharedRoutes,
      AppRoute.notifications,
      ...staffRoutes,
      ...organizerRoutes
    ]) {
      final result = Uri.parse(settle(guest, location(r)));
      expect(result.path, '/login');
      expect(
          result.queryParameters['from'],
          [...staffRoutes, ...organizerRoutes].contains(r)
              ? null
              : location(r));
    }
  });

  for (final role in [UserRole.customer, UserRole.staff, UserRole.organizer]) {
    test('$role full approved access matrix and auth-page landing', () {
      final allowed = [
        ...publicRoutes,
        ...sharedRoutes,
        if (role == UserRole.customer) ...customerRoutes,
        if (role == UserRole.staff) ...staffRoutes,
        if (role == UserRole.organizer) ...organizerRoutes,
        if (role != UserRole.staff) AppRoute.notifications
      ];
      final auth = signed(role);
      for (final r in [
        ...publicRoutes,
        ...customerRoutes,
        ...staffRoutes,
        ...organizerRoutes,
        ...sharedRoutes,
        AppRoute.notifications
      ]) {
        expect(settle(auth, location(r)),
            allowed.contains(r) ? location(r) : landingFor(auth),
            reason: r.name);
      }
      for (final r in [AppRoute.login, AppRoute.register]) {
        expect(settle(auth, r.path), landingFor(auth));
      }
    });
  }

  test('unknown fails closed on every route including auth', () {
    expect(UserRole.fromWire('SUPERUSER'), UserRole.unknown);
    for (final role in [UserRole.unknown]) {
      for (final r in AppRoute.values) {
        expect(settle(signed(role), location(r)), AppRoute.unsupported.path);
      }
    }
    expect(Uri.parse(settle(guest, '/admin/events')).path, '/login');
  });

  test(
      'initial preserves known intended destination and recovery denies private',
      () {
    final splash =
        Uri.parse(settle(const AuthState.initial(), '/customer/checkout/73'));
    expect(splash.path, '/');
    expect(splash.queryParameters['from'], '/customer/checkout/73');
    final authLink =
        Uri(path: '/login', queryParameters: {'from': '/customer/checkout/73'})
            .toString();
    expect(
        Uri.parse(settle(const AuthState.initial(), authLink))
            .queryParameters['from'],
        '/customer/checkout/73');
    expect(settle(signed(UserRole.customer), splash.toString()),
        '/customer/checkout/73');
    expect(Uri.parse(settle(guest, splash.toString())).path, '/login');
    expect(
        Uri.parse(settle(
                const AuthState.recoveryRequired(), '/customer/checkout/73'))
            .path,
        '/recovery');
    expect(settle(const AuthState.recoveryRequired(), '/customer/home'),
        '/customer/home');
  });

  test('safe return rechecks role and preserves payment bookingId only', () {
    final login = Uri(
            path: '/login',
            queryParameters: {'from': '/customer/payment/result?bookingId=73'})
        .toString();
    expect(settle(signed(UserRole.customer), login),
        '/customer/payment/result?bookingId=73');
    expect(settle(signed(UserRole.staff), login), '/staff/events');
    final cross =
        Uri(path: '/login', queryParameters: {'from': '/organizer/wallet'})
            .toString();
    expect(settle(signed(UserRole.customer), cross), '/customer/home');
  });

  test(
      'unsafe destinations rejected instead of external or recursive redirects',
      () {
    for (final bad in [
      'https://evil.test',
      '//evil.test',
      '/\\evil.test',
      '/login',
      '/register',
      '/recovery',
      '/',
      '/missing',
      '/customer/events/42/select-tickets/extra',
      '/customer/%68ome',
      '/customer/../customer/home',
      '/customer/home#x',
      '/customer/home?from=/staff/events',
      '/customer/home?x=1',
      '/customer/payment/result',
      '/customer/payment/result?bookingId=1&bookingId=2',
      '/customer/payment/result?bookingId=1&vnp_SecureHash=secret',
      '/customer/payment/result?bookingId=-1',
      '/customer/home\n',
      '/%252f%252fevil.test',
      '/%'
    ]) {
      expect(safeDestination(bad), isNull, reason: bad);
      expect(
          settle(signed(UserRole.customer),
              Uri(path: '/login', queryParameters: {'from': bad}).toString()),
          '/customer/home');
    }
  });

  test('all states and registered routes converge without redirects to self',
      () {
    for (final auth in [
      guest,
      const AuthState.initial(),
      const AuthState.recoveryRequired(),
      ...UserRole.values.map(signed)
    ]) {
      for (final r in AppRoute.values) {
        settle(auth, location(r));
      }
      expect(settle(auth, '/not-a-route'), isNotEmpty);
    }
  });

  Future<ProviderContainer> mount(
      WidgetTester tester, AuthState initial) async {
    final container = ProviderContainer(overrides: [
      adminEventsRepositoryProvider.overrideWithValue(FakeAdminEvents()),
      organizerWalletRepositoryProvider.overrideWithValue(FakeWallet()),
      withdrawalOperationStoreProvider.overrideWithValue(testWithdrawalStore()),
      profileRepositoryProvider.overrideWithValue(FakeProfile()),
      notificationRepositoryProvider.overrideWithValue(FakeNotifications()),
      staffRepositoryProvider.overrideWithValue(FixtureStaffRepository()),
      ticketRepositoryProvider.overrideWithValue(FixtureTicketRepository()
        ..respond = (_, __) async => const TicketPage([], 0, 20, 0, 0)),
      bookingRepositoryProvider.overrideWithValue(FixtureBookingRepository()),
      eventRepositoryProvider
          .overrideWithValue(FixtureEventRepository(empty: true)),
      authControllerProvider.overrideWith(() => TestAuth(initial))
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const EventHubApp()));
    await tester.pump();
    return container;
  }

  testWidgets('guest shell tabs navigate; private tabs redirect; one scaffold',
      (tester) async {
    final c = await mount(tester, guest);
    await tester.pumpAndSettle();
    final router = c.read(appRouterProvider);
    expect(find.byType(ScaffoldWithBottomNav), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
    await tester.tap(find.text('Khám phá').last);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/customer/explore');
    await tester.tap(find.text('Vé của tôi').last);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.queryParameters['from'],
        '/customer/my-tickets');
    expect(find.byType(ScaffoldWithBottomNav), findsNothing);
    router.goNamed(AppRoute.home.name);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tài khoản').last);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/login');
  });

  testWidgets(
      'initial deep link restores without recreating router; logout and Back stay protected',
      (tester) async {
    final c = await mount(tester, const AuthState.initial());
    final router = c.read(appRouterProvider);
    router.go('/customer/events/42/select-tickets');
    await tester.pump();
    await tester.pump();
    expect(router.routeInformationProvider.value.uri.path, '/');
    final auth = c.read(authControllerProvider.notifier) as TestAuth;
    auth.emit(signed(UserRole.customer));
    await tester.pumpAndSettle();
    expect(identical(router, c.read(appRouterProvider)), isTrue);
    expect(router.routeInformationProvider.value.uri.path,
        '/customer/events/42/select-tickets');
    unawaited(router.push<void>('/customer/checkout/73'));
    await tester.pumpAndSettle();
    c.read(sessionInvalidatedEventProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/login');
    if (router.canPop()) {
      router.pop();
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('bookingId: 73'), findsNothing);
    expect(find.text('Chọn vé'), findsNothing);
    expect(c.read(authControllerProvider).isAuthenticated, isFalse);
  });

  testWidgets(
      'not-found action uses role home and malformed private IDs fail closed',
      (tester) async {
    final c = await mount(tester, signed(UserRole.staff));
    await tester.pumpAndSettle();
    final router = c.read(appRouterProvider);
    router.go('/missing');
    await tester.pumpAndSettle();
    expect(find.text('Không tìm thấy trang'), findsOneWidget);
    await tester.tap(find.text('Về trang chính'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/staff/events');
    (c.read(authControllerProvider.notifier) as TestAuth).emit(guest);
    router.go('/staff/events/%2F');
    await tester.pumpAndSettle();
    expect(find.text('Chi tiết sự kiện soát vé'), findsNothing);
  });

  testWidgets(
      'registry named paths preserve parameters and payment is not success',
      (tester) async {
    final c = await mount(tester, signed(UserRole.customer));
    await tester.pumpAndSettle();
    final router = c.read(appRouterProvider);
    for (final r in AppRoute.values) {
      final params = <String, String>{
        for (final s in r.path.split('/').where((s) => s.startsWith(':')))
          s.substring(1): '42'
      };
      expect(router.namedLocation(r.name, pathParameters: params),
          r.path.replaceAll(RegExp(r':[A-Za-z]+'), '42'));
    }
    router.goNamed(AppRoute.paymentResult.name,
        queryParameters: {'bookingId': '73'});
    await tester.pumpAndSettle();
    expect(find.text('Mã đơn: #73'), findsOneWidget);
    expect(find.text('Đặt vé thành công!'), findsNothing);
    router.go('/customer/payment/result?vnp_ResponseCode=00');
    await tester.pumpAndSettle();
    expect(find.text('Không tìm thấy trang'), findsOneWidget);
  });

  for (final role in [
    UserRole.customer,
    UserRole.staff,
    UserRole.organizer,
    UserRole.admin
  ]) {
    testWidgets('$role auth redirects execute in GoRouter', (tester) async {
      final c = await mount(tester, signed(role));
      await tester.pumpAndSettle();
      final router = c.read(appRouterProvider);
      for (final path in [
        '/login',
        '/register',
        '/staff/events',
        '/organizer/wallet',
        '/customer/checkout/73',
        '/common/notifications'
      ]) {
        router.go(path);
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.toString(),
            settle(signed(role), path));
        expect(tester.takeException(), isNull);
      }
    });
  }

  for (final width in [320.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('customer tabs selected and safe at $width / $scale',
          (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final c = ProviderContainer(overrides: [
          adminEventsRepositoryProvider.overrideWithValue(FakeAdminEvents()),
          organizerWalletRepositoryProvider.overrideWithValue(FakeWallet()),
          withdrawalOperationStoreProvider
              .overrideWithValue(testWithdrawalStore()),
          profileRepositoryProvider.overrideWithValue(FakeProfile()),
          notificationRepositoryProvider.overrideWithValue(FakeNotifications()),
          staffRepositoryProvider.overrideWithValue(FixtureStaffRepository()),
          ticketRepositoryProvider.overrideWithValue(FixtureTicketRepository()
            ..respond = (_, __) async => const TicketPage([], 0, 20, 0, 0)),
          bookingRepositoryProvider
              .overrideWithValue(FixtureBookingRepository()),
          eventRepositoryProvider
              .overrideWithValue(FixtureEventRepository(empty: true)),
          authControllerProvider
              .overrideWith(() => TestAuth(signed(UserRole.customer)))
        ]);
        addTearDown(c.dispose);
        final router = c.read(appRouterProvider);
        await tester.pumpWidget(UncontrolledProviderScope(
            container: c,
            child: MaterialApp.router(
                theme: AppTheme.lightTheme,
                routerConfig: router,
                builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(scale),
                        padding: const EdgeInsets.only(top: 24, bottom: 24)),
                    child: child!))));
        await tester.pumpAndSettle();
        for (final tab in ScaffoldWithBottomNav.tabs) {
          await tester.tap(find.text(tab.label).last);
          await tester.pumpAndSettle();
          expect(router.routeInformationProvider.value.uri.path, tab.path);
          final semantics = tester
              .widgetList<Semantics>(find.byType(Semantics))
              .where((s) => s.properties.label == tab.label)
              .single;
          expect(semantics.properties.selected, isTrue);
          final label = tester.widget<Text>(find.text(tab.label).last);
          expect(label.style!.color, AppColors.primary);
          expect(tester.getBottomRight(find.text(tab.label).last).dy,
              lessThanOrEqualTo(776));
          expect(find.byType(Scaffold), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      });
    }
  }

  testWidgets(
      'recovery event removes private content and preserves safe target',
      (tester) async {
    final c = await mount(tester, signed(UserRole.customer));
    await tester.pumpAndSettle();
    final router = c.read(appRouterProvider);
    router.go('/customer/checkout/73');
    await tester.pumpAndSettle();
    c.read(sessionRecoveryEventProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/recovery');
    expect(router.routeInformationProvider.value.uri.queryParameters['from'],
        '/customer/checkout/73');
    expect(find.text('Thanh toán đơn hàng'), findsNothing);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(signed(UserRole.customer));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path,
        '/customer/checkout/73');
  });

  testWidgets(
      'stale real session result cannot navigate back into private route',
      (tester) async {
    late ProviderContainer c;
    // Cookie/transition Future tails must be created in the real async zone,
    // as well as awaited there; otherwise they belong to the widget fake clock.
    final client = (await tester.runAsync(() async => makeClient(
        FakeAdapter((r) async =>
            r.path == ApiEndpoints.login ? rotated() : response('', 204)),
        invalidated: () =>
            c.read(sessionInvalidatedEventProvider.notifier).state++)))!;
    c = ProviderContainer(overrides: [
      adminEventsRepositoryProvider.overrideWithValue(FakeAdminEvents()),
      organizerWalletRepositoryProvider.overrideWithValue(FakeWallet()),
      withdrawalOperationStoreProvider.overrideWithValue(testWithdrawalStore()),
      profileRepositoryProvider.overrideWithValue(FakeProfile()),
      notificationRepositoryProvider.overrideWithValue(FakeNotifications()),
      staffRepositoryProvider.overrideWithValue(FixtureStaffRepository()),
      ticketRepositoryProvider.overrideWithValue(FixtureTicketRepository()
        ..respond = (_, __) async => const TicketPage([], 0, 20, 0, 0)),
      bookingRepositoryProvider.overrideWithValue(FixtureBookingRepository()),
      eventRepositoryProvider
          .overrideWithValue(FixtureEventRepository(empty: true)),
      apiClientProvider.overrideWithValue(client)
    ]);
    addTearDown(c.dispose);
    await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await tester.pumpAndSettle();
    final router = c.read(appRouterProvider),
        auth = c.read(authControllerProvider.notifier);
    final result = (await tester.runAsync(
        () => client.request<Object?>(ApiEndpoints.login, method: 'POST')))!;
    const user = User(id: 1, role: UserRole.customer);
    expect(auth.acceptVerifiedUser(user, result.requestOptions), isTrue);
    router.go('/customer/my-tickets');
    await tester.pumpAndSettle();
    await tester.runAsync(
        () => client.request<Object?>(ApiEndpoints.logout, method: 'POST'));
    await tester.pumpAndSettle();
    expect(auth.acceptVerifiedUser(user, result.requestOptions), isFalse);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/login');
    expect(find.byType(ScaffoldWithBottomNav), findsNothing);
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0)]) {
    testWidgets('shell font-backed golden $width $scale', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final c = ProviderContainer(overrides: [
        adminEventsRepositoryProvider.overrideWithValue(FakeAdminEvents()),
        organizerWalletRepositoryProvider.overrideWithValue(FakeWallet()),
        withdrawalOperationStoreProvider
            .overrideWithValue(testWithdrawalStore()),
        profileRepositoryProvider.overrideWithValue(FakeProfile()),
        notificationRepositoryProvider.overrideWithValue(FakeNotifications()),
        staffRepositoryProvider.overrideWithValue(FixtureStaffRepository()),
        ticketRepositoryProvider.overrideWithValue(FixtureTicketRepository()
          ..respond = (_, __) async => const TicketPage([], 0, 20, 0, 0)),
        bookingRepositoryProvider.overrideWithValue(FixtureBookingRepository()),
        eventRepositoryProvider
            .overrideWithValue(FixtureEventRepository(empty: true))
      ]);
      addTearDown(c.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              routerConfig: c.read(appRouterProvider),
              builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                      textScaler: TextScaler.linear(scale),
                      padding: const EdgeInsets.only(top: 24, bottom: 24)),
                  child: child!))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/shell_${width.toInt()}_$scale.png'));
    });
  }

  test('real coordinator invalidation blocks stale identity publication',
      () async {
    late ProviderContainer c;
    final client = makeClient(
        FakeAdapter((r) async => r.path == ApiEndpoints.login
            ? rotated('fixture')
            : response('', 204)),
        invalidated: () =>
            c.read(sessionInvalidatedEventProvider.notifier).state++);
    c = ProviderContainer(overrides: [
      adminEventsRepositoryProvider.overrideWithValue(FakeAdminEvents()),
      organizerWalletRepositoryProvider.overrideWithValue(FakeWallet()),
      withdrawalOperationStoreProvider.overrideWithValue(testWithdrawalStore()),
      profileRepositoryProvider.overrideWithValue(FakeProfile()),
      notificationRepositoryProvider.overrideWithValue(FakeNotifications()),
      staffRepositoryProvider.overrideWithValue(FixtureStaffRepository()),
      ticketRepositoryProvider.overrideWithValue(FixtureTicketRepository()
        ..respond = (_, __) async => const TicketPage([], 0, 20, 0, 0)),
      bookingRepositoryProvider.overrideWithValue(FixtureBookingRepository()),
      eventRepositoryProvider
          .overrideWithValue(FixtureEventRepository(empty: true)),
      apiClientProvider.overrideWithValue(client)
    ]);
    addTearDown(c.dispose);
    final auth = c.read(authControllerProvider.notifier);
    final result =
        await client.request<Object?>(ApiEndpoints.login, method: 'POST');
    const user = User(id: 1, role: UserRole.customer);
    expect(auth.acceptVerifiedUser(user, result.requestOptions), isTrue);
    final logout = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    expect(c.read(authControllerProvider).isAuthenticated, isFalse);
    expect(auth.acceptVerifiedUser(user, result.requestOptions), isFalse);
    await logout;
    expect(auth.acceptVerifiedUser(user, result.requestOptions), isFalse);
  });

  testWidgets(
      'pushed login from public base route redirects to target or role landing after auth',
      (tester) async {
    for (final (role, expectedPath) in [
      (UserRole.customer, '/customer/events/42/select-tickets'),
      (UserRole.staff, '/staff/events'),
      (UserRole.organizer, '/organizer/wallet'),
      (UserRole.admin, '/admin/events/pending'),
    ]) {
      final c = await mount(tester, guest);
      await tester.pumpAndSettle();
      final router = c.read(appRouterProvider);
      unawaited(router.push<void>('/customer/events/42'));
      await tester.pumpAndSettle();
      unawaited(router.push<void>('/customer/events/42/select-tickets'));
      await tester.pumpAndSettle();
      expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
          '/login');
      expect(router.state.uri.queryParameters['from'],
          '/customer/events/42/select-tickets');

      (c.read(authControllerProvider.notifier) as TestAuth).emit(signed(role));
      await tester.pumpAndSettle();

      expect(router.routeInformationProvider.value.uri.path, expectedPath);
      expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
          expectedPath);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
      'session expiry on pushed private route over public base immediately clears private stack',
      (tester) async {
    final c = await mount(tester, signed(UserRole.customer));
    await tester.pumpAndSettle();
    final router = c.read(appRouterProvider);
    expect(router.routeInformationProvider.value.uri.path, '/customer/home');
    unawaited(router.push<void>('/customer/events/42'));
    await tester.pumpAndSettle();
    unawaited(router.push<void>('/customer/events/42/select-tickets'));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/customer/events/42/select-tickets');

    c.read(sessionInvalidatedEventProvider.notifier).state++;
    await tester.pumpAndSettle();

    expect(router.routeInformationProvider.value.uri.path, '/login');
    expect(router.routeInformationProvider.value.uri.queryParameters['from'],
        '/customer/events/42/select-tickets');
    expect(router.canPop(), isFalse);
    expect(find.text('Chọn vé'), findsNothing);
  });

  testWidgets(
      'same-role profile identity update preserves imperative back stack',
      (tester) async {
    final c = await mount(tester, signed(UserRole.customer));
    await tester.pumpAndSettle();
    final router = c.read(appRouterProvider);
    router.go('/customer/profile');
    await tester.pumpAndSettle();
    unawaited(router.push<void>('/common/profile/edit'));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/common/profile/edit');
    expect(router.canPop(), isTrue);

    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(
            User(id: 1, role: UserRole.customer, fullName: 'Updated Name')));
    await tester.pumpAndSettle();

    expect(router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/common/profile/edit');
    expect(router.canPop(), isTrue);
  });
}

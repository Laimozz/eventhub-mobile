import 'package:eventhub_mobile/features/organizer/data/organizer_wallet_repository_impl.dart';
import '../../support/wallet_fixtures.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import '../../support/staff_fixtures.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/core/widgets/loading_indicator.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/domain/models/ticket_selection_item.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/ticket_selection_controller.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import '../../support/event_fixtures.dart';
import '../../support/booking_fixtures.dart';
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
  Future<ProviderContainer> mount(
      WidgetTester tester, FixtureBookingRepository repo,
      {String path = '/customer/events/42/select-tickets',
      AuthState auth =
          const AuthState.authenticated(User(id: 1, role: UserRole.customer)),
      DateTime Function()? clock,
      double width = 390,
      double scale = 1}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ProviderScope(overrides: [
      organizerWalletRepositoryProvider.overrideWithValue(FakeWallet()),
      withdrawalOperationStoreProvider.overrideWithValue(testWithdrawalStore()),
      staffRepositoryProvider.overrideWithValue(FixtureStaffRepository()),
      bookingRepositoryProvider.overrideWithValue(repo),
      bookingClockProvider.overrideWithValue(clock ?? () => bookingNow),
      eventRepositoryProvider.overrideWithValue(FixtureEventRepository()),
      authControllerProvider.overrideWith(() => TestAuth(auth)),
    ], child: const EventHubApp()));
    final container =
        ProviderScope.containerOf(tester.element(find.byType(EventHubApp)));
    container.read(appRouterProvider).go(path);
    await tester.pump();
    await tester.pump();
    return container;
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  Future<void> increase(WidgetTester tester) async {
    await tester.ensureVisible(find.byTooltip('Tăng Ticket 7'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tăng Ticket 7'));
    await tester.pump();
  }

  testWidgets(
      'authoritative price, quantity, fresh-read handoff and back preserve draft',
      (tester) async {
    final repo = FixtureBookingRepository()..tickets = [bookingTicket()];
    final c = await mount(tester, repo);
    await tester.pumpAndSettle();
    expect(find.textContaining('120.000'), findsWidgets);
    expect(
        tester
            .widget<AppButton>(find.widgetWithText(AppButton, 'Tiếp tục'))
            .onPressed,
        isNull);
    await increase(tester);
    expect(c.read(ticketSelectionControllerProvider).count, 1);
    await tester.tap(find.widgetWithText(AppButton, 'Tiếp tục'));
    await tester.pumpAndSettle();
    expect(find.text('Xác nhận đặt vé'), findsOneWidget);
    expect(repo.calls, [42, 42]);
    expect(
        c.read(ticketSelectionControllerProvider).draft?.items.single.quantity,
        1);
    await tester.tap(find.text('Quay lại chọn vé'));
    await tester.pumpAndSettle();
    expect(c.read(ticketSelectionControllerProvider).count, 1);
    await increase(tester);
    expect(c.read(ticketSelectionControllerProvider).count, 2);
    await dispose(tester);
  });
  testWidgets('loading and empty state never enable Continue', (tester) async {
    final pending = Completer<List<BookingTicketType>>();
    final repo = FixtureBookingRepository()..fetch = (_) => pending.future;
    await mount(tester, repo);
    expect(find.byType(LoadingIndicator), findsWidgets);
    pending.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('Chưa có loại vé khả dụng'), findsOneWidget);
    expect(
        tester
            .widget<AppButton>(find.widgetWithText(AppButton, 'Tiếp tục'))
            .onPressed,
        isNull);
    await dispose(tester);
  });
  for (final status in [401, 403, 404, 409, 500]) {
    testWidgets('HTTP $status fails closed and retry recovers', (tester) async {
      final repo = FixtureBookingRepository()
        ..fetch = (_) async =>
            throw ServerException(status: status, message: 'fixture');
      final c = await mount(tester, repo);
      await tester.pumpAndSettle();
      expect(c.read(ticketSelectionControllerProvider).phase,
          SelectionPhase.error);
      expect(
          tester
              .widget<AppButton>(find.widgetWithText(AppButton, 'Tiếp tục'))
              .onPressed,
          isNull);
      repo.fetch = null;
      await tester.tap(find.byTooltip('Tải lại loại vé'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có loại vé khả dụng'), findsOneWidget);
      await dispose(tester);
    });
  }
  testWidgets('missing deep-link draft recovers to selection', (tester) async {
    final c = await mount(tester, FixtureBookingRepository(),
        path: '/customer/checkout/draft/42');
    await tester.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/customer/events/42/select-tickets');
    expect(find.text('Chọn vé'), findsOneWidget);
    await dispose(tester);
  });
  for (final auth in [
    const AuthState.unauthenticated(),
    const AuthState.authenticated(User(id: 2, role: UserRole.staff)),
    const AuthState.authenticated(User(id: 3, role: UserRole.organizer))
  ]) {
    testWidgets('guard prevents booking read for ${auth.user?.role}',
        (tester) async {
      final repo = FixtureBookingRepository();
      final c = await mount(tester, repo, auth: auth);
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
          isNot('/customer/events/42/select-tickets'));
      await dispose(tester);
    });
  }
  testWidgets('logout immediately clears draft; stale read cannot restore it',
      (tester) async {
    final repo = FixtureBookingRepository()..tickets = [bookingTicket()];
    final c = await mount(tester, repo);
    await tester.pumpAndSettle();
    await increase(tester);
    final pending = Completer<List<BookingTicketType>>();
    repo.fetch = (_) => pending.future;
    await tester.tap(find.widgetWithText(AppButton, 'Tiếp tục'));
    await tester.pump();
    c.read(sessionInvalidatedEventProvider.notifier).state++;
    await tester.pump();
    pending.complete(repo.tickets);
    await tester.pumpAndSettle();
    expect(c.read(ticketSelectionControllerProvider).count, 0);
    expect(c.read(ticketSelectionControllerProvider).draft, isNull);
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/login');
    await dispose(tester);
  });
  testWidgets('sale deadline removes selected tickets deterministically',
      (tester) async {
    var now = bookingNow;
    final repo = FixtureBookingRepository()
      ..tickets = [
        BookingTicketType.fromJson(
            bookingTicketMap()..['saleEndTime'] = '2026-11-26T00:00:01')
      ];
    final c = await mount(tester, repo, clock: () => now);
    await tester.pump();
    await increase(tester);
    expect(c.read(ticketSelectionControllerProvider).count, 1);
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(c.read(ticketSelectionControllerProvider).count, 0);
    expect(c.read(ticketSelectionControllerProvider).draft, isNull);
    await dispose(tester);
  });
  testWidgets(
      'deadline during handoff recovers and remaining ticket can be selected',
      (tester) async {
    var now = bookingNow;
    final repo = FixtureBookingRepository()
      ..tickets = [
        BookingTicketType.fromJson(
            bookingTicketMap()..['saleEndTime'] = '2026-11-26T00:00:05'),
        bookingTicket(id: 8),
      ];
    final c = await mount(tester, repo, clock: () => now);
    await tester.pumpAndSettle();
    await increase(tester);
    await tester.tap(find.widgetWithText(AppButton, 'Tiếp tục'));
    await tester.pumpAndSettle();
    expect(c.read(ticketSelectionControllerProvider).draft, isNotNull);
    now = now.add(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/customer/events/42/select-tickets');
    final controller = c.read(ticketSelectionControllerProvider.notifier);
    controller.change(8, 1);
    expect(c.read(ticketSelectionControllerProvider).quantities, {8: 1});
    await dispose(tester);
  });
  testWidgets('account change clears all private draft fields', (tester) async {
    final repo = FixtureBookingRepository()..tickets = [bookingTicket()];
    final c = await mount(tester, repo);
    await tester.pumpAndSettle();
    await increase(tester);
    final controller = c.read(ticketSelectionControllerProvider.notifier);
    await controller.prepareCheckout();
    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(User(id: 2, role: UserRole.customer)));
    expect(c.read(ticketSelectionControllerProvider).draft, isNull);
    expect(c.read(ticketSelectionControllerProvider).tickets, isEmpty);
    expect(c.read(ticketSelectionControllerProvider).ownerId, isNull);
    await dispose(tester);
  });
  for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0)]) {
    testWidgets('selection font-backed golden $width $scale', (tester) async {
      final repo = FixtureBookingRepository()
        ..tickets = [bookingTicket(), bookingTicket(id: 8, stock: 0)];
      final c = await mount(tester, repo, width: width, scale: scale);
      await tester.pumpAndSettle();
      await increase(tester);
      await tester.pumpAndSettle();
      expect(c.read(ticketSelectionControllerProvider).count, 1);
      await expectLater(find.byType(Scaffold).last,
          matchesGoldenFile('goldens/selection_${width.toInt()}_$scale.png'));
      expect(tester.takeException(), isNull);
      await dispose(tester);
    });
  }
  testWidgets('small screen large text sold-out states have no overflow',
      (tester) async {
    final repo = FixtureBookingRepository()
      ..tickets = [bookingTicket(stock: 0)];
    await mount(tester, repo, width: 320, scale: 2);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byTooltip('Tăng Ticket 7'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(
        tester
            .widget<IconButton>(find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Tăng Ticket 7'))
            .onPressed,
        isNull);
    expect(tester.takeException(), isNull);
    await dispose(tester);
  });
}

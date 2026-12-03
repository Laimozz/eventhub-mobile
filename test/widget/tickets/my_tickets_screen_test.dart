import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/tickets/data/ticket_repository_impl.dart';
import 'package:eventhub_mobile/features/tickets/domain/models/electronic_ticket.dart';
import 'package:eventhub_mobile/features/tickets/presentation/controllers/my_tickets_controller.dart';
import 'package:eventhub_mobile/features/tickets/presentation/widgets/ticket_qr_image.dart';
import 'package:eventhub_mobile/features/tickets/presentation/widgets/ticket_qr_modal.dart';
import '../../support/ticket_fixtures.dart';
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
      WidgetTester tester, FixtureTicketRepository repo) async {
    final c = ProviderContainer(overrides: [
      authControllerProvider.overrideWith(() => TestAuth(
          const AuthState.authenticated(User(id: 1, role: UserRole.customer)))),
      ticketRepositoryProvider.overrideWithValue(repo),
      ticketClockProvider.overrideWithValue(() => ticketNow),
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go('/customer/my-tickets');
    await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await tester.pump();
    await tester.pump();
    return c;
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  testWidgets('loading, failure, retry and real empty state', (tester) async {
    final held = Completer<TicketPage>();
    final repo = FixtureTicketRepository()..respond = (_, __) => held.future;
    final c = await mount(tester, repo);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    held.completeError(StateError('private error'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Không thể tải vé.'), findsOneWidget);
    expect(find.textContaining('private error'), findsNothing);
    repo.respond = (_, __) async => const TicketPage([], 0, 20, 0, 0);
    unawaited(c.read(myTicketsControllerProvider(null).notifier).refresh());
    await tester.pumpAndSettle();
    expect(find.text('Chưa có vé trong mục này'), findsOneWidget);
    expect(repo.calls.length, 2);
    await finish(tester);
  });
  testWidgets('pagination single-flight, failure retry and filter reset',
      (tester) async {
    final held = Completer<TicketPage>();
    final repo = FixtureTicketRepository()
      ..respond =
          (p, _) => p == 0 ? Future.value(ticketPage(pages: 2)) : held.future;
    final c = await mount(tester, repo);
    final controller = c.read(myTicketsControllerProvider(null).notifier);
    final loading = controller.loadMore();
    await controller.loadMore();
    expect(repo.calls.length, 2);
    held.completeError(StateError('offline'));
    await loading;
    expect(c.read(myTicketsControllerProvider(null)).requireValue.moreError,
        isTrue);
    repo.respond = (p, f) async =>
        ticketPage(page: p, pages: 2, status: f.apiValue ?? 'VALID');
    await controller.loadMore();
    expect(
        c
            .read(myTicketsControllerProvider(null))
            .requireValue
            .page
            .items
            .map((t) => t.id),
        [1, 2]);
    unawaited(controller.changeFilter(TicketFilter.used));
    await tester.pumpAndSettle();
    expect(repo.calls.last.page, 0);
    expect(
        c
            .read(myTicketsControllerProvider(null))
            .requireValue
            .page
            .items
            .single
            .status,
        TicketStatus.used);
    expect(find.byType(QrImageView), findsNothing);
    await finish(tester);
  });
  testWidgets(
      'account switch discards held old response; logout removes private data',
      (tester) async {
    final held = Completer<TicketPage>();
    final repo = FixtureTicketRepository()..respond = (_, __) => held.future;
    final c = await mount(tester, repo);
    repo.respond = (_, __) async => const TicketPage([], 0, 20, 0, 0);
    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(User(id: 2, role: UserRole.customer)));
    await tester.pumpAndSettle();
    held.complete(ticketPage());
    await tester.pumpAndSettle();
    expect(c.read(myTicketsControllerProvider(null)).requireValue.ownerId, 2);
    expect(find.text('QA Music Festival'), findsNothing);
    expect(repo.calls.first.token!.isCancelled, isTrue);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await tester.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/login');
    expect(find.byType(QrImageView), findsNothing);
    await finish(tester);
  });
  testWidgets('enlarged QR rechecks current state and hides USED result',
      (tester) async {
    final repo = FixtureTicketRepository();
    final c = await mount(tester, repo);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Phóng to mã QR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Phóng to mã QR'));
    await tester.pumpAndSettle();
    final qr = tester.widget<QrImageView>(find.byType(QrImageView).last);
    expect(qr.size, 280);
    expect(qr.padding, const EdgeInsets.all(280 * 4 / 37));
    expect(
        tester
            .widget<TicketQrImage>(find.byType(TicketQrImage).last)
            .ticket
            .ticketCode,
        fixtureCode);
    repo.respond = (_, __) async => const TicketPage([], 0, 20, 0, 0);
    unawaited(c.read(myTicketsControllerProvider(null).notifier).refresh());
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(find.textContaining('Mã QR không còn khả dụng.'), findsOneWidget);
    await finish(tester);
  });
  testWidgets(
      'background hides QR; resume fetches; logout removes open modal payload',
      (tester) async {
    final repo = FixtureTicketRepository();
    final c = await mount(tester, repo);
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byType(QrImageView), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(repo.calls.length, 2);
    final context = tester.element(find.byType(TicketQrImage));
    unawaited(showDialog<void>(
        context: context,
        builder: (_) => const TicketQrModal(ticketId: 1, ownerId: 1)));
    await tester.pumpAndSettle();
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text(fixtureCode), findsNothing);
    await finish(tester);
  });
  testWidgets('rendered QR matrix encodes exact code, never legacy token',
      (tester) async {
    await mount(tester, FixtureTicketRepository());
    await tester.pumpAndSettle();
    final paint = tester
        .widgetList<CustomPaint>(find.descendant(
            of: find.byType(QrImageView), matching: find.byType(CustomPaint)))
        .singleWhere((p) => p.painter is QrPainter)
        .painter! as QrPainter;
    final expected = QrPainter(
        data: fixtureCode,
        version: 3,
        errorCorrectionLevel: QrErrorCorrectLevel.M,
        gapless: paint.gapless,
        eyeStyle: paint.eyeStyle,
        dataModuleStyle: paint.dataModuleStyle);
    await tester.runAsync(() async {
      final actualBytes = await paint.toImageData(290);
      final expectedBytes = await expected.toImageData(290);
      expect(actualBytes!.buffer.asUint8List(),
          expectedBytes!.buffer.asUint8List());
    });
    await finish(tester);
  });
  for (final status in ['USED', 'CANCELED', 'FUTURE']) {
    testWidgets('$status remains visible as history without active QR',
        (tester) async {
      final repo = FixtureTicketRepository();
      final c = await mount(tester, repo);
      repo.respond = (_, __) async => ticketPage(status: status);
      unawaited(c
          .read(myTicketsControllerProvider(null).notifier)
          .changeFilter(TicketFilter.all));
      await tester.pumpAndSettle();
      expect(find.text('QA Music Festival'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('Phóng to mã QR'), findsNothing);
      await finish(tester);
    });
  }
  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (430.0, 1.3)]) {
    testWidgets('ticket and modal fit $width text $scale', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 950);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(tester, FixtureTicketRepository());
      await tester.pumpAndSettle();
      expect(find.textContaining('125.000,25'), findsOneWidget);
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/tickets_${width.toInt()}_$scale.png'));
      await tester.ensureVisible(find.byType(TicketQrImage));
      expect(tester.takeException(), isNull);
      final context = tester.element(find.byType(TicketQrImage));
      unawaited(showDialog<void>(
          context: context,
          builder: (_) => const TicketQrModal(ticketId: 1, ownerId: 1)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.widget<QrImageView>(find.byType(QrImageView).last).size,
          lessThanOrEqualTo(280));
      await expectLater(find.byType(TicketQrModal),
          matchesGoldenFile('goldens/qr_${width.toInt()}_$scale.png'));
      await finish(tester);
    });
  }
}

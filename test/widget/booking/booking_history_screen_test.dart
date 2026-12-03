import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/booking_history_controller.dart';
import 'package:eventhub_mobile/features/booking/presentation/controllers/ticket_selection_controller.dart';
import 'package:eventhub_mobile/features/booking/presentation/widgets/booking_history_card.dart';
import '../../support/booking_fixtures.dart';
import '../../support/checkout_fixtures.dart';
import '../../unit/booking/booking_history_test.dart' show historyJson;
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
      {String path = '/customer/bookings'}) async {
    final c = ProviderContainer(overrides: [
      authControllerProvider.overrideWith(() => TestAuth(
          const AuthState.authenticated(User(id: 1, role: UserRole.customer)))),
      bookingRepositoryProvider.overrideWithValue(repo),
      bookingClockProvider.overrideWithValue(() => bookingNow),
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go(path);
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

  testWidgets('history loading/error/retry/empty', (tester) async {
    final gate = Completer<BookingHistoryPage>();
    final repo = FixtureBookingRepository()..history = (_) => gate.future;
    final c = await mount(tester, repo);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    gate.completeError(StateError('private raw error'));
    await tester.pumpAndSettle();
    expect(find.text('Không thể tải lịch sử đặt vé.'), findsOneWidget);
    repo.history = (_) async =>
        BookingHistoryPage.fromJson(historyJson(items: [], pages: 0));
    unawaited(c.read(bookingHistoryControllerProvider.notifier).refresh());
    await tester.pumpAndSettle();
    expect(find.text('Bạn chưa có đơn đặt vé nào'), findsOneWidget);
    expect(repo.createCalls, 0);
    await finish(tester);
  });
  testWidgets(
      'pagination deduplicates, serializes next page, refresh resets and opens correct detail',
      (tester) async {
    final gate = Completer<BookingHistoryPage>();
    final repo = FixtureBookingRepository();
    repo.history = (p) => p == 0
        ? Future.value(BookingHistoryPage.fromJson(historyJson(pages: 2)))
        : gate.future;
    repo.detail = (id) async => bookingDetail(id: id, status: 'EXPIRED');
    final c = await mount(tester, repo);
    final controller = c.read(bookingHistoryControllerProvider.notifier);
    final next = controller.loadMore();
    await controller.loadMore();
    expect(repo.historyCalls, 2);
    gate.complete(BookingHistoryPage.fromJson(historyJson(
        page: 1,
        pages: 2,
        items: [bookingDetailMap(), bookingDetailMap(id: 74)])));
    await next;
    await tester.pumpAndSettle();
    expect(
        c
            .read(bookingHistoryControllerProvider)
            .requireValue
            .items
            .map((b) => b.id),
        [73, 74]);
    await tester.ensureVisible(find.text('Chi tiết đơn #74'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chi tiết đơn #74'));
    await tester.pumpAndSettle();
    expect(
        c
            .read(appRouterProvider)
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        '/customer/bookings/74');
    expect(find.text('Đơn #74'), findsOneWidget);
    expect(repo.createCalls, 0);
    await finish(tester);
  });
  testWidgets('account switch cancels stale history and logout removes detail',
      (tester) async {
    final gate = Completer<BookingHistoryPage>();
    final repo = FixtureBookingRepository()..history = (_) => gate.future;
    final c = await mount(tester, repo);
    repo.history = (_) async =>
        BookingHistoryPage.fromJson(historyJson(items: [], pages: 0));
    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(User(id: 2, role: UserRole.customer)));
    await tester.pumpAndSettle();
    gate.complete(BookingHistoryPage.fromJson(historyJson()));
    await tester.pumpAndSettle();
    expect(find.byType(BookingHistoryCard), findsNothing);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await tester.pumpAndSettle();
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/login');
    await finish(tester);
  });
  for (final status in [
    'PENDING',
    'PAID',
    'EXPIRED',
    'PAYMENT_CONFIRMING',
    'PAYMENT_REVIEW',
    'CANCELLED',
    'UNKNOWN'
  ]) {
    testWidgets('detail $status actions and actual total', (tester) async {
      final repo = FixtureBookingRepository()
        ..detail =
            (_) async => bookingDetail(status: status, total: '125000.25');
      await mount(tester, repo, path: '/customer/bookings/73');
      await tester.pumpAndSettle();
      expect(find.textContaining('125.000,25'), findsWidgets);
      expect(find.text('Tiếp tục thanh toán'),
          status == 'PENDING' ? findsOneWidget : findsNothing);
      expect(find.text('Xem vé điện tử'),
          status == 'PAID' ? findsOneWidget : findsNothing);
      expect(find.text('Chưa có giao dịch thanh toán.'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      expect(repo.createCalls, 0);
      await finish(tester);
    });
  }
  for (final path in [
    '/customer/bookings/0',
    '/customer/bookings/invalid',
    '/customer/bookings/2147483648'
  ]) {
    testWidgets('invalid ID $path never fetches', (tester) async {
      final repo = FixtureBookingRepository();
      await mount(tester, repo, path: path);
      await tester.pumpAndSettle();
      expect(find.text('Mã đơn hàng không hợp lệ.'), findsOneWidget);
      expect(repo.detailCalls, 0);
      await finish(tester);
    });
  }
  for (final status in [403, 404]) {
    testWidgets('private/missing booking $status safe error', (tester) async {
      final repo = FixtureBookingRepository()
        ..detail = (_) async =>
            throw ServerException(status: status, message: 'private');
      await mount(tester, repo, path: '/customer/bookings/73');
      await tester.pumpAndSettle();
      expect(find.text('Không tìm thấy đơn hoặc bạn không có quyền xem.'),
          findsOneWidget);
      expect(find.text('Tiếp tục thanh toán'), findsNothing);
      await finish(tester);
    });
  }
  testWidgets(
      'continue rechecks GET; expired response prevents checkout and POST',
      (tester) async {
    final repo = FixtureBookingRepository()
      ..detail = (_) async => bookingDetail();
    final c = await mount(tester, repo, path: '/customer/bookings/73');
    await tester.pumpAndSettle();
    repo.detail = (_) async => bookingDetail(status: 'EXPIRED');
    await tester.ensureVisible(find.text('Tiếp tục thanh toán'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tiếp tục thanh toán'));
    await tester.pumpAndSettle();
    expect(repo.detailCalls, 2);
    expect(repo.createCalls, 0);
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/customer/bookings/73');
    expect(find.text('Tiếp tục thanh toán'), findsNothing);
    await finish(tester);
  });
  testWidgets('detail late completion after logout cannot restore private view',
      (tester) async {
    final gate = Completer<BookingDetail>();
    final repo = FixtureBookingRepository()..detail = (_) => gate.future;
    final c = await mount(tester, repo, path: '/customer/bookings/73');
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await tester.pumpAndSettle();
    gate.complete(bookingDetail(status: 'PAID'));
    await tester.pumpAndSettle();
    expect(find.text('Đơn #73'), findsNothing);
    expect(find.text('Xem vé điện tử'), findsNothing);
    expect(c.read(appRouterProvider).routeInformationProvider.value.uri.path,
        '/login');
    await finish(tester);
  });
  testWidgets(
      'history next-page failure retains data; retry and refresh reset pages',
      (tester) async {
    final repo = FixtureBookingRepository()
      ..history = (p) async {
        if (p == 1) throw StateError('offline');
        return BookingHistoryPage.fromJson(historyJson(pages: 2));
      };
    final c = await mount(tester, repo);
    final controller = c.read(bookingHistoryControllerProvider.notifier);
    await controller.loadMore();
    await tester.pumpAndSettle();
    expect(find.byType(BookingHistoryCard), findsOneWidget);
    expect(c.read(bookingHistoryControllerProvider).requireValue.moreError,
        isTrue);
    repo.history = (p) async => BookingHistoryPage.fromJson(
        historyJson(page: p, pages: 2, items: [bookingDetailMap(id: 73 + p)]));
    await controller.loadMore();
    await tester.pumpAndSettle();
    expect(
        c.read(bookingHistoryControllerProvider).requireValue.items.length, 2);
    unawaited(controller.refresh());
    await tester.pumpAndSettle();
    expect(c.read(bookingHistoryControllerProvider).requireValue.page, 0);
    expect(
        c.read(bookingHistoryControllerProvider).requireValue.items.length, 1);
    await finish(tester);
  });
  testWidgets(
      'server deadline triggers one GET and never assigns local EXPIRED',
      (tester) async {
    final repo = FixtureBookingRepository()
      ..detail = (_) async => bookingDetail(
          expiry: bookingNow.subtract(const Duration(seconds: 1)));
    await mount(tester, repo, path: '/customer/bookings/73');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(repo.detailCalls, 2);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(repo.detailCalls, 2);
    expect(find.text('Chờ thanh toán'), findsOneWidget);
    expect(find.text('Tiếp tục thanh toán'), findsNothing);
    await finish(tester);
  });
  testWidgets(
      'issued tickets display only server codes and never QR from booking DTO',
      (tester) async {
    final json = bookingDetailMap(status: 'PAID');
    (json['items'] as List).first['tickets'] = [
      {
        'id': 1,
        'ticketCode': 'EH-history-fixture',
        'status': 'USED',
        'checkedInAt': null
      }
    ];
    final repo = FixtureBookingRepository()
      ..detail = (_) async => BookingDetail.fromJson(json);
    await mount(tester, repo, path: '/customer/bookings/73');
    await tester.pumpAndSettle();
    expect(find.text('EH-history-fixture'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Máy chủ chưa trả về vé đã phát hành.'), findsNothing);
    await finish(tester);
  });
  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (430.0, 1.3)]) {
    testWidgets('CUS08/09 real fonts $width $scale', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 950);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repo = FixtureBookingRepository();
      repo.history = (_) async => BookingHistoryPage.fromJson(historyJson());
      repo.detail =
          (_) async => bookingDetail(status: 'PAID', total: '125000.25');
      final c = await mount(tester, repo);
      await tester.pumpAndSettle();
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/history_${width.toInt()}_$scale.png'));
      c.read(appRouterProvider).go('/customer/bookings/73');
      await tester.pumpAndSettle();
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/detail_${width.toInt()}_$scale.png'));
      await tester.ensureVisible(find.text('Kiểm tra lại trạng thái'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await finish(tester);
    });
  }
}

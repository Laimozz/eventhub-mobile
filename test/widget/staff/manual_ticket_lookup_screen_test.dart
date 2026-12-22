import 'package:eventhub_mobile/core/widgets/loading_indicator.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_ticket_item.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:flutter/services.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import '../../support/event_fixtures.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_check_in_result.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/manual_lookup_controller.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/qr_scan_controller.dart';
import '../../support/manual_lookup_fixtures.dart';
import '../../support/scanner_fixtures.dart';
import '../../unit/router/app_router_test.dart' show TestAuth, signed;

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
  Future<ProviderContainer> mount(WidgetTester t, LookupRepo repo,
      {UserRole role = UserRole.staff}) async {
    final c = ProviderContainer(overrides: [
      staffRepositoryProvider.overrideWithValue(repo),
      eventRepositoryProvider.overrideWithValue(FixtureEventRepository()),
      authControllerProvider.overrideWith(() => TestAuth(signed(role)))
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go('/staff/events/2/lookup');
    await t.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await t.pumpAndSettle();
    return c;
  }

  Future<void> codeConfirm(WidgetTester t) async {
    await t.enterText(find.byType(TextFormField).first, qaCode);
    await t.tap(find.text('Tiếp tục check-in'));
    await t.pumpAndSettle();
  }

  Future<void> selectCustomer(WidgetTester t,
      {bool expandTicket = true}) async {
    await t.tap(find.text('Tìm theo khách'));
    await t.pumpAndSettle();
    expect(find.text('QA Standard'), findsNothing);
    await t.enterText(find.byType(TextField), 'qa@example.test');
    await t.pumpAndSettle();
    await t.tap(find.text('QA Customer'));
    await t.pumpAndSettle();
    if (expandTicket) {
      await t.ensureVisible(find.text('Xem chi tiết vé'));
      await t.tap(find.text('Xem chi tiết vé'));
      await t.pumpAndSettle();
    }
  }

  testWidgets('invalid code has feedback; confirmation cancel never POST',
      (t) async {
    final repo = LookupRepo();
    await mount(t, repo);
    await t.enterText(find.byType(TextFormField).first, '123456');
    await t.tap(find.text('Tiếp tục check-in'));
    await t.pumpAndSettle();
    expect(find.textContaining('Nhập đúng mã EH đầy đủ'), findsOneWidget);
    expect(repo.submissions, isEmpty);
    await codeConfirm(t);
    expect(find.text('Xác nhận check-in'), findsOneWidget);
    expect(repo.submissions, isEmpty);
    await t.tap(find.text('Hủy'));
    await t.pumpAndSettle();
    expect(repo.submissions, isEmpty);
  });
  testWidgets(
      'confirmed code exactly one submission; success refreshes server list',
      (t) async {
    final pending = Completer<StaffCheckInResult>();
    final repo = LookupRepo()..submit = (_, __) => pending.future;
    final c = await mount(t, repo);
    await codeConfirm(t);
    await t.tap(find.text('Xác nhận gửi'));
    await t.pump();
    expect(repo.submissions, [(2, qaCode)]);
    expect(c.read(qrScanControllerProvider(2)).phase, ScanPhase.submitting);
    pending.complete(checkInResult());
    await t.pumpAndSettle();
    expect(c.read(qrScanControllerProvider(2)).phase, ScanPhase.success);
    expect(repo.queries.length, 2);
    await codeConfirm(t);
    await t.tap(find.text('Xác nhận gửi'));
    await t.pumpAndSettle();
    expect(repo.submissions.length, 1);
  });
  for (final error in [
    ServerException(status: 400, message: 'Already used'),
    ServerException(status: 409, message: 'Conflict'),
    ServerException(status: 500, message: 'Unavailable'),
    const NetworkException(NetworkFailureKind.timeout, 'timeout')
  ]) {
    testWidgets(
        'manual ${error.runtimeType} ${error is ServerException ? error.status : 'timeout'} never auto retries',
        (t) async {
      final repo = LookupRepo()..submit = (_, __) => Future.error(error);
      final c = await mount(t, repo);
      await codeConfirm(t);
      await t.tap(find.text('Xác nhận gửi'));
      await t.pumpAndSettle();
      expect(repo.submissions.length, 1);
      expect(
          c.read(qrScanControllerProvider(2)).phase,
          error is ServerException && error.status < 500
              ? ScanPhase.rejected
              : ScanPhase.unknown);
      expect(repo.queries.length, 2);
    });
  }
  testWidgets('USED ticket disabled; empty/error/retry are GET only',
      (t) async {
    final repo = LookupRepo()
      ..getPage = (_, f) => Future.value(ticketPage(status: 'USED'));
    await mount(t, repo);
    await selectCustomer(t);
    await t.ensureVisible(find.text('Xác nhận check-in'));
    await t.pumpAndSettle();
    await t.tap(find.text('Xác nhận check-in'));
    await t.pumpAndSettle();
    expect(repo.submissions, isEmpty);
    repo.getPage = (_, __) => Future.value(ticketPage(empty: true));
    await t.ensureVisible(find.text('Tải lại danh sách'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tải lại danh sách'));
    await t.pumpAndSettle();
    expect(find.text('Không có vé phù hợp'), findsOneWidget);
  });
  testWidgets('logout with confirmation open cannot submit', (t) async {
    final repo = LookupRepo();
    final c = await mount(t, repo);
    await codeConfirm(t);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await t.pumpAndSettle();
    expect(find.text('Xác nhận gửi'), findsNothing);
    expect(repo.submissions, isEmpty);
  });
  testWidgets(
      'route leave while POST pending records UNKNOWN; late success ignored',
      (t) async {
    final pending = Completer<StaffCheckInResult>();
    final repo = LookupRepo()..submit = (_, __) => pending.future;
    final c = await mount(t, repo);
    await codeConfirm(t);
    await t.tap(find.text('Xác nhận gửi'));
    await t.pump();
    c.read(appRouterProvider).go('/staff/events/2');
    await t.pumpAndSettle();
    pending.complete(checkInResult());
    await t.pumpAndSettle();
    expect(c.read(qrScanControllerProvider(2)).phase, ScanPhase.unknown);
    expect(repo.submissions.length, 1);
  });
  testWidgets('customer cannot open manual STAFF route', (t) async {
    final repo = LookupRepo();
    await mount(t, repo, role: UserRole.customer);
    expect(find.text('Tra cứu vé thủ công'), findsNothing);
    expect(repo.queries, isEmpty);
    expect(repo.submissions, isEmpty);
  });
  testWidgets('pagination and customer/type/status filters reset page',
      (t) async {
    final repo = LookupRepo();
    final c = await mount(t, repo);
    await selectCustomer(t, expandTicket: false);
    await t.ensureVisible(find.text('Trang sau'));
    await t.pumpAndSettle();
    await t.tap(find.text('Trang sau'));
    await t.pumpAndSettle();
    expect(repo.queries.last.$2.page, 1);
    final n = c.read(manualLookupControllerProvider(2).notifier);
    await n.filters(customerId: 13, ticketTypeId: 3, status: 'CANCELLED');
    await t.pumpAndSettle();
    expect(repo.queries.last.$2.query, {
      'page': 0,
      'size': 20,
      'customerId': 13,
      'ticketTypeId': 3,
      'status': 'CANCELLED'
    });
    expect(find.textContaining('Trang 1/2'), findsOneWidget);
  });
  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (430.0, 1.3)]) {
    testWidgets('manual real fonts small width and scale $width $scale',
        (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 1000);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(t, LookupRepo());
      await expectLater(find.byType(Scaffold),
          matchesGoldenFile('goldens/manual_${width.toInt()}_$scale.png'));
      await selectCustomer(t);
      await t.ensureVisible(find.text('Xác nhận check-in'));
      await t.pumpAndSettle();
      await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile(
              'goldens/manual_ticket_${width.toInt()}_$scale.png'));
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
      'VALID list ticket requires confirmation and retains exact event/code',
      (t) async {
    final repo = LookupRepo()
      ..submit = (_, code) async => checkInResult(code: code);
    await mount(t, repo);
    await selectCustomer(t);
    await t.ensureVisible(find.text('Xác nhận check-in'));
    await t.pumpAndSettle();
    await t.tap(find.text('Xác nhận check-in'));
    await t.pumpAndSettle();
    expect(repo.submissions, isEmpty);
    expect(find.textContaining('QA Customer\nQA Standard'), findsOneWidget);
    await t.tap(find.text('Xác nhận gửi'));
    await t.pumpAndSettle();
    expect(repo.submissions, [(2, qaCode)]);
  });
  testWidgets('status dropdown sends server filter; clear All omits it',
      (t) async {
    final repo = LookupRepo();
    await mount(t, repo);
    await selectCustomer(t, expandTicket: false);
    await t.tap(find.text('Bộ lọc vé'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Tất cả trạng thái'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tất cả trạng thái'));
    await t.pumpAndSettle();
    await t.tap(find.text('Đã check-in').last);
    await t.pumpAndSettle();
    expect(repo.queries.last.$2.status, 'USED');
    expect(repo.queries.last.$2.page, 0);
    await t.ensureVisible(find.byType(DropdownButtonFormField<String>));
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Tất cả trạng thái').last);
    await t.pumpAndSettle();
    expect(repo.queries.last.$2.query.containsKey('status'), isFalse);
  });
  testWidgets('lookup loading then error and retry preserves no stale rows',
      (t) async {
    final repo = LookupRepo();
    final c = await mount(t, repo);
    await selectCustomer(t, expandTicket: false);
    final pending = Completer<StaffTicketPage>();
    repo.getPage = (_, __) => pending.future;
    final refresh =
        c.read(manualLookupControllerProvider(2).notifier).refresh();
    await t.pump();
    expect(find.byType(LoadingIndicator), findsOneWidget);
    expect(find.text('QA Customer'), findsNothing);
    pending.completeError(StateError('offline'));
    await refresh;
    await t.pumpAndSettle();
    expect(find.textContaining('Không tải được danh sách vé'), findsOneWidget);
    repo.getPage = (_, __) => Future.value(ticketPage(empty: true));
    await t.ensureVisible(find.text('Thử lại'));
    await t.pumpAndSettle();
    await t.tap(find.text('Thử lại'));
    await t.pumpAndSettle();
    expect(find.text('Không có vé phù hợp'), findsOneWidget);
    expect(repo.submissions, isEmpty);
  });
  testWidgets('account switch clears typed code and customer query', (t) async {
    final repo = LookupRepo();
    final c = await mount(t, repo);
    await t.enterText(find.byType(TextFormField).first, qaCode);
    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(User(id: 999, role: UserRole.staff)));
    await t.pumpAndSettle();
    expect(
        t
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller!
            .text,
        isEmpty);
    expect(repo.submissions, isEmpty);
  });
}

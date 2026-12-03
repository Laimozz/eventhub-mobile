import 'dart:async';
import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/staff/data/staff_api_service.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_ticket_item.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/manual_lookup_controller.dart';
import '../../support/manual_lookup_fixtures.dart';
import '../router/app_router_test.dart' show TestAuth, signed;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  ProviderContainer mount(LookupRepo repo) {
    final c = ProviderContainer(overrides: [
      staffRepositoryProvider.overrideWithValue(repo),
      authControllerProvider
          .overrideWith(() => TestAuth(signed(UserRole.staff)))
    ]);
    addTearDown(c.dispose);
    c.listen(manualLookupControllerProvider(2), (_, __) {});
    return c;
  }

  test('real Dio GET adapter exact DTO, price, query and arrays', () async {
    final adapter = FakeAdapter((r) async => response(
        r.path.endsWith('/tickets')
            ? jsonEncode({
                'items': [ticketJson(status: 'USED')],
                'page': 2,
                'size': 20,
                'totalElements': 41,
                'totalPages': 3
              }).replaceAll('125000', '125000.25')
            : r.path.endsWith('/customers')
                ? '[{"id":13,"fullName":"QA","email":null,"phone":null,"ticketCount":1}]'
                : '[{"id":3,"name":"Standard","price":125000.25,"quantity":10}]',
        200));
    final client = ApiClient(
        baseUrl: 'http://localhost:8080',
        cookieJar: CookieJar(),
        adapter: adapter,
        enableSession: false);
    addTearDown(client.close);
    final repo = StaffRepositoryImpl(StaffApiService(client));
    final page = await repo.tickets(
        2,
        const StaffTicketFilter(
            customerId: 13, ticketTypeId: 3, status: 'USED', page: 2));
    expect(page.items.single.ticketPrice.minorUnits, BigInt.from(12500025));
    expect(page.items.single.canConfirm, isFalse);
    expect(page.hasNext, isFalse);
    expect(adapter.requests.single.queryParameters, {
      'customerId': 13,
      'ticketTypeId': 3,
      'status': 'USED',
      'page': 2,
      'size': 20
    });
    expect((await repo.customers(2)).single.ticketCount, 1);
    expect((await repo.ticketTypes(2)).single.price.minorUnits,
        BigInt.from(12500025));
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });
  test('all omits status; invalid filters and malformed pages rejected', () {
    expect(const StaffTicketFilter().query, {'page': 0, 'size': 20});
    expect(() => const StaffTicketFilter(status: 'ALL').query,
        throwsFormatException);
    expect(
        () => const StaffTicketFilter(page: -1).query, throwsFormatException);
    expect(
        () => StaffTicketPage.fromJson({
              'items': [],
              'page': 0,
              'size': 201,
              'totalElements': 0,
              'totalPages': 0
            }),
        throwsFormatException);
  });
  test('customer search full list supports name email phone', () {
    final c = StaffCustomer.fromJson({
      'id': 1,
      'fullName': 'Alice',
      'email': 'qa@example.test',
      'phone': '12345',
      'ticketCount': 1
    });
    for (final q in ['alice', 'EXAMPLE', '123']) {
      expect(c.matches(q), isTrue);
    }
    expect(c.matches('missing'), isFalse);
  });
  test('filters reset page and late GET cannot replace latest state', () async {
    final repo = LookupRepo();
    final c = mount(repo);
    await c.read(manualLookupControllerProvider(2).future);
    final n = c.read(manualLookupControllerProvider(2).notifier);
    await n.page(1);
    final old = Completer<StaffTicketPage>();
    repo.getPage = (_, f) => f.status == 'VALID'
        ? old.future
        : Future.value(ticketPage(status: 'USED'));
    final pending = n.filters(customerId: 13, ticketTypeId: 3, status: 'VALID');
    await n.filters(status: 'USED');
    old.complete(ticketPage());
    await pending;
    expect(
        c
            .read(manualLookupControllerProvider(2))
            .requireValue!
            .page
            .items
            .single
            .status,
        'USED');
    expect(n.filter.page, 0);
    expect(repo.lookupTokens[2]!.isCancelled, isTrue);
  });
  test('GET error and explicit retry do not submit', () async {
    final repo = LookupRepo()
      ..getPage = (_, __) => Future.error(StateError('offline'));
    final c = mount(repo);
    await expectLater(
        c.read(manualLookupControllerProvider(2).future), throwsStateError);
    repo.getPage = (_, __) => Future.value(ticketPage(empty: true));
    await c.read(manualLookupControllerProvider(2).notifier).refresh();
    expect(c.read(manualLookupControllerProvider(2)).requireValue!.page.items,
        isEmpty);
    expect(repo.submissions, isEmpty);
  });
  for (final logout in [true, false]) {
    test(
        'late GET after ${logout ? 'logout' : 'account switch'} cannot leak old customer data',
        () async {
      final repo = LookupRepo();
      final c = mount(repo);
      await c.read(manualLookupControllerProvider(2).future);
      final old = Completer<StaffTicketPage>();
      repo.getPage = (_, __) => old.future;
      final pending =
          c.read(manualLookupControllerProvider(2).notifier).refresh();
      repo.getPage = (_, __) => Future.value(ticketPage(empty: true));
      (c.read(authControllerProvider.notifier) as TestAuth).emit(logout
          ? const AuthState.unauthenticated()
          : const AuthState.authenticated(User(id: 999, role: UserRole.staff)));
      await c.pump();
      old.complete(ticketPage());
      await pending;
      await c.pump();
      expect(
          c.read(manualLookupControllerProvider(2)).valueOrNull?.page.items ??
              [],
          isEmpty);
    });
  }
  test('event family and disposal cancel pending GET', () async {
    final repo = LookupRepo();
    final c = mount(repo);
    await c.read(manualLookupControllerProvider(2).future);
    final sub = c.listen(manualLookupControllerProvider(3), (_, __) {});
    await c.read(manualLookupControllerProvider(3).future);
    expect(repo.queries.map((e) => e.$1), [2, 3]);
    sub.close();
    await c.pump();
    expect(repo.lookupTokens.last!.isCancelled, isTrue);
  });
}

import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/utils/date_time_formatter.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/data/admin_withdrawal_uncertainty_store.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/data/admin_withdrawals_api_service.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/data/admin_withdrawals_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/domain/models/admin_withdrawal.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/presentation/controllers/admin_withdrawal_detail_controller.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/presentation/controllers/admin_withdrawal_action_controller.dart';
import '../../../support/admin_withdrawal_fixtures.dart';
import '../../core/auth_interceptor_test.dart'
    show MemorySecureBackend, makeClient, seed;
import '../../core/network_error_test.dart' show FakeAdapter, response;
import '../../router/app_router_test.dart' show TestAuth, signed;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('lossless amount, UTC midnight, hidden list, real payout semantics', () {
    final raw = jsonEncode(adminWithdrawalJson())
        .replaceFirst('1500000', '9007199254740993.27');
    final item = AdminWithdrawal.fromJson(
        decodeLosslessJson(raw) as Map<String, dynamic>);
    expect(item.amount.toDecimalString(), '9007199254740993.27');
    expect(item.requestedAt.isUtc, true);
    expect(formatGmt7(item.requestedAt), '07/12/2026 03:15');
    final list = AdminWithdrawalPage.fromJson(withdrawalPageJson());
    expect(list.items.single.accountNumber, null);
    expect(list.items.single.payouts, isEmpty);
    expect(item.recordedTransfer, false);
    expect(withdrawalFixture(status: 'APPROVED').recordedTransfer, true);
    expect(
        AdminWithdrawal.fromJson(
                {...adminWithdrawalJson(status: 'APPROVED'), 'payouts': []})
            .recordedTransfer,
        false);
  });
  for (final value in ['', '   ', 'a' * 256]) {
    test('reject invalid field length ${value.length}',
        () => expect(withdrawalFieldError(value), isNotNull));
  }
  for (final value in ['x', 'a' * 255, '  code  ']) {
    test('accept trimmed field length ${value.length}',
        () => expect(withdrawalFieldError(value), null));
  }
  for (final status in <String?>[null, ...withdrawalStatuses]) {
    test('HTTP filter $status exact query no detail prefetch', () async {
      final adapter = FakeAdapter((_) async => response(
          jsonEncode(withdrawalPageJson(page: 1, status: status ?? 'PENDING')),
          200));
      final repo = AdminWithdrawalsRepositoryImpl(
          AdminWithdrawalsApiService(makeClient(adapter)));
      await repo.list(1, status);
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.queryParameters,
          {'page': 1, 'pageSize': 20, if (status != null) 'status': status});
      expect(adapter.requests.single.path, '/api/admin/withdrawal-requests');
    });
  }
  for (final approve in [true, false]) {
    test('HTTP decision $approve exact body cookies CSRF no idempotency',
        () async {
      final adapter = FakeAdapter((_) async => response(
          jsonEncode(adminWithdrawalJson(
              status: approve ? 'APPROVED' : 'REJECTED', value: 'code')),
          200));
      final client = makeClient(adapter);
      await seed(client);
      await AdminWithdrawalsRepositoryImpl(AdminWithdrawalsApiService(client))
          .decide(8, approve: approve, value: ' code ');
      final r = adapter.requests.single;
      expect(r.method, 'POST');
      expect(r.path,
          '/api/admin/withdrawal-requests/8/${approve ? 'approve' : 'reject'}');
      expect(r.headers['X-CSRF-Protection'], '1');
      expect(r.headers.keys.any((k) => k.toLowerCase() == 'idempotency-key'),
          false);
      expect(r.headers.keys.any((k) => k.toLowerCase() == 'cookie'), true);
      expect(jsonDecode(adapter.bodies.single),
          {approve ? 'transactionCode' : 'reason': 'code'});
    });
  }
  test('401 decision never refreshes or replays POST', () async {
    final adapter =
        FakeAdapter((_) async => response('{"code":"UNAUTHORIZED"}', 401));
    final refresh = FakeAdapter((_) async => response('{}', 200));
    final client = makeClient(adapter, refresh: refresh);
    await seed(client);
    await expectLater(
        AdminWithdrawalsRepositoryImpl(AdminWithdrawalsApiService(client))
            .decide(8, approve: true, value: 'code'),
        throwsA(isA<ServerException>()));
    expect(adapter.requests, hasLength(1));
    expect(refresh.requests, isEmpty);
  });
  test('mismatched response rejected; unknown status not actionable', () async {
    final adapter = FakeAdapter(
        (_) async => response(jsonEncode(adminWithdrawalJson(id: 9)), 200));
    await expectLater(
        AdminWithdrawalsRepositoryImpl(
                AdminWithdrawalsApiService(makeClient(adapter)))
            .detail(8),
        throwsFormatException);
    expect(withdrawalFixture(status: 'FUTURE').pending, false);
    expect(withdrawalFixture(status: 'FUTURE').terminal, false);
  });

  group('secure journal', () {
    late MemorySecureBackend backend;
    late AdminWithdrawalUncertaintyStore store;
    setUp(() {
      backend = MemorySecureBackend();
      store =
          AdminWithdrawalUncertaintyStore(backend, 'https://qa.test', 'test');
    });
    test('restart isolation minimal data and CAS terminal clear', () async {
      final m = await store.prepare(1, 8, true, () => true);
      final restart =
          AdminWithdrawalUncertaintyStore(backend, 'https://qa.test', 'test');
      expect((await restart.read(1, 8))!.identity, m.identity);
      expect(await restart.read(2, 8), null);
      expect(
          await AdminWithdrawalUncertaintyStore(
                  backend, 'https://other.test', 'test')
              .read(1, 8),
          null);
      final raw = backend.values.values.single;
      expect(raw, isNot(contains('accountNumber')));
      expect(raw, isNot(contains('transactionCode')));
      await expectLater(
          store.prepare(1, 8, false, () => true), throwsStateError);
      await expectLater(
          store.resolve(const AdminWithdrawalMarker(1, 8, 'approve', 'wrong')),
          throwsStateError);
      await store.resolve(m);
      expect(await restart.read(1, 8), null);
    });
    for (final raw in ['{}', '{broken', '{"schema":1}', '{"owner":2}']) {
      test('corrupt $raw fails closed', () async {
        backend.values[store.storageKey(1, 8)] = raw;
        await expectLater(store.read(1, 8), throwsA(anything));
        await expectLater(
            store.prepare(1, 8, true, () => true), throwsA(anything));
      });
    }
    test('simultaneous prepare admits exactly one intent', () async {
      final results = await Future.wait([true, false].map((a) => store
          .prepare(1, 8, a, () => true)
          .then((_) => true, onError: (_) => false)));
      expect(results.where((v) => v), hasLength(1));
    });
  });

  group('action ownership', () {
    late ProviderContainer c;
    late FakeAdminWithdrawals repo;
    late MemorySecureBackend backend;
    late AdminWithdrawalUncertaintyStore store;
    late AdminWithdrawalActions actions;
    Future<void> setup({bool corrupt = false, bool failRead = false}) async {
      backend = MemorySecureBackend()..failRead = failRead;
      store =
          AdminWithdrawalUncertaintyStore(backend, 'https://qa.test', 'test');
      if (corrupt) backend.values[store.storageKey(1, 8)] = '{}';
      repo = FakeAdminWithdrawals();
      c = ProviderContainer(overrides: [
        apiClientProvider.overrideWithValue(
            makeClient(FakeAdapter((_) async => response('', 204)))),
        authControllerProvider
            .overrideWith(() => TestAuth(signed(UserRole.admin))),
        adminWithdrawalsRepositoryProvider.overrideWithValue(repo),
        adminWithdrawalUncertaintyStoreProvider.overrideWithValue(store),
      ]);
      addTearDown(c.dispose);
      c.listen(adminWithdrawalDetailProvider(8), (_, __) {});
      await c.read(adminWithdrawalDetailProvider(8).future);
      actions = c.read(adminWithdrawalActionProvider(8).notifier);
      await actions.ready;
    }

    AdminWithdrawal current() =>
        c.read(adminWithdrawalDetailProvider(8)).requireValue!;
    WithdrawalActionPhase phase() =>
        c.read(adminWithdrawalActionProvider(8)).phase;
    for (final approve in [true, false]) {
      test('confirmed $approve clears journal only after authoritative receipt',
          () async {
        await setup();
        repo.onDecide = (id, a, value) async {
          expect(await store.read(1, id), isNotNull);
          return withdrawalFixture(
              status: a ? 'APPROVED' : 'REJECTED', value: value);
        };
        await actions.submit(current(), approve: approve, value: 'code');
        expect(phase(), WithdrawalActionPhase.terminal);
        expect(await store.read(1, 8), null);
      });
    }
    test('duplicate approve reject one POST, route read disposal cannot unlock',
        () async {
      await setup();
      final gate = Completer<AdminWithdrawal>();
      repo.onDecide = (_, __, ___) => gate.future;
      final item = current();
      final first = actions.submit(item, approve: true, value: 'code');
      await Future<void>.delayed(Duration.zero);
      await actions.submit(item, approve: false, value: 'reason');
      c.invalidate(adminWithdrawalDetailProvider(8));
      expect(repo.writes, hasLength(1));
      expect(phase(), WithdrawalActionPhase.submitting);
      gate.complete(withdrawalFixture(status: 'APPROVED', value: 'code'));
      await first;
      expect(phase(), WithdrawalActionPhase.terminal);
    });
    test('failed secure write prevents POST', () async {
      await setup();
      backend.failWrite = true;
      await actions.submit(current(), approve: true, value: 'code');
      expect(repo.writes, isEmpty);
      expect(phase(), WithdrawalActionPhase.blocked);
    });
    for (final corrupt in [true, false]) {
      test('corrupt/unavailable storage blocks $corrupt', () async {
        await setup(corrupt: corrupt, failRead: !corrupt);
        await actions.submit(current(), approve: true, value: 'code');
        expect(repo.writes, isEmpty);
        expect(phase(), WithdrawalActionPhase.blocked);
      });
    }
    final errors = <Object>[
      const NetworkException(NetworkFailureKind.timeout, 'private'),
      const NetworkException(NetworkFailureKind.offline, 'private'),
      const NetworkException(NetworkFailureKind.cancelled, 'private'),
      ServerException(status: 500, message: 'private'),
      for (final pair in [
        (400, 'INVALID_REQUEST'),
        (403, 'FORBIDDEN'),
        (404, 'WITHDRAWAL_NOT_FOUND'),
        (409, 'WITHDRAWAL_NOT_PENDING'),
        (409, 'INSUFFICIENT_RESERVED_BALANCE'),
        (409, 'PAYOUT_REQUIRES_RECONCILIATION'),
        (409, 'TRANSACTION_CODE_IN_USE'),
        (409, 'DATA_CONFLICT')
      ])
        ServerException(status: pair.$1, code: pair.$2, message: 'private'),
    ];
    for (var i = 0; i < errors.length; i++) {
      test('error $i plus PENDING GET keeps durable UNKNOWN no replay',
          () async {
        await setup();
        repo.onDecide = (_, __, ___) async => throw errors[i];
        await actions.submit(current(), approve: true, value: 'code');
        expect(phase(), WithdrawalActionPhase.unknown);
        expect(await store.read(1, 8), isNotNull);
        expect(c.read(adminWithdrawalActionProvider(8)).message,
            isNot(contains('private')));
        await actions.reconcile();
        await actions.submit(current(), approve: false, value: 'reason');
        expect(repo.writes, hasLength(1));
        expect(phase(), WithdrawalActionPhase.unknown);
      });
    }
    for (final terminal in ['APPROVED', 'REJECTED', 'CANCELLED']) {
      test('terminal GET $terminal resolves without attribution/replay',
          () async {
        await setup();
        repo.onDecide = (_, __, ___) async =>
            throw const NetworkException(NetworkFailureKind.timeout, '');
        await actions.submit(current(), approve: true, value: 'code');
        repo.onDetail =
            (_) async => withdrawalFixture(status: terminal, owner: 99);
        await actions.reconcile();
        expect(phase(), WithdrawalActionPhase.terminal);
        expect(await store.read(1, 8), null);
        expect(repo.writes, hasLength(1));
      });
    }
    test('restart restores unknown and performs only GET', () async {
      await setup();
      await store.prepare(1, 8, true, () => true);
      c.invalidate(adminWithdrawalActionProvider(8));
      actions = c.read(adminWithdrawalActionProvider(8).notifier);
      await actions.ready;
      expect(phase(), WithdrawalActionPhase.unknown);
      expect(repo.writes, isEmpty);
      expect(repo.details.length, greaterThan(1));
    });
    test('logout/account switch isolates late receipt and preserves journal',
        () async {
      await setup();
      final gate = Completer<AdminWithdrawal>();
      repo.onDecide = (_, __, ___) => gate.future;
      final pending = actions.submit(current(), approve: true, value: 'code');
      await Future<void>.delayed(Duration.zero);
      final auth = c.read(authControllerProvider.notifier) as TestAuth;
      auth.emit(const AuthState.unauthenticated());
      c.read(adminWithdrawalActionProvider(8));
      auth.emit(
          const AuthState.authenticated(User(id: 2, role: UserRole.admin)));
      c.read(adminWithdrawalActionProvider(8));
      await actions.ready;
      gate.complete(withdrawalFixture(status: 'APPROVED', value: 'code'));
      await pending;
      expect(await store.read(1, 8), isNotNull);
      expect(await store.read(2, 8), null);
      expect(phase(), WithdrawalActionPhase.ready);
      auth.emit(signed(UserRole.admin));
      c.read(adminWithdrawalActionProvider(8));
      await actions.ready;
      expect(phase(), WithdrawalActionPhase.unknown);
      expect(repo.writes, hasLength(1));
    });
    test('late detail discarded after account switch', () async {
      await setup();
      final gate = Completer<AdminWithdrawal>();
      repo.onDetail = (_) => gate.future;
      c.invalidate(adminWithdrawalDetailProvider(8));
      final old = c.read(adminWithdrawalDetailProvider(8).future);
      final expectation = expectLater(old, completion(isNull));
      (c.read(authControllerProvider.notifier) as TestAuth)
          .emit(const AuthState.unauthenticated());
      c.read(adminWithdrawalDetailProvider(8));
      gate.complete(withdrawalFixture());
      await expectation;
      expect(await c.read(adminWithdrawalDetailProvider(8).future), null);
    });
    test('mismatched terminal reconciliation retains journal', () async {
      await setup();
      await store.prepare(1, 8, true, () => true);
      repo.onDetail = (_) async => withdrawalFixture(id: 9, status: 'APPROVED');
      await actions.reconcile();
      expect(phase(), WithdrawalActionPhase.unknown);
      expect(await store.read(1, 8), isNotNull);
    });
  });
}

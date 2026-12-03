import 'dart:async';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/utils/money.dart';
import 'package:eventhub_mobile/core/utils/currency_formatter.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/organizer/data/organizer_wallet_repository_impl.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/organizer_wallet.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/withdrawal_request.dart';
import 'package:eventhub_mobile/features/organizer/presentation/controllers/organizer_wallet_controller.dart';
import '../../support/wallet_fixtures.dart';
import '../router/app_router_test.dart' show TestAuth, signed;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  final draft =
      WithdrawalDraft(Money.parse('125000.25'), 'QA Bank', '1234567890');
  ProviderContainer mount(FakeWallet repo,
      {UserRole role = UserRole.organizer}) {
    final c = ProviderContainer(overrides: [
      organizerWalletRepositoryProvider.overrideWithValue(repo),
      withdrawalOperationStoreProvider.overrideWithValue(testWithdrawalStore()),
      authControllerProvider.overrideWith(() => TestAuth(signed(role)))
    ]);
    addTearDown(c.dispose);
    c.read(organizerWalletControllerProvider);
    return c;
  }

  test('wallet distinct exact balances/event DTO no formatted rounding', () {
    final w = OrganizerWallet.fromJson(walletJson());
    expect(w.availableBalance, Money.parse('1000000.25'));
    expect(w.pendingBalance, Money.parse('125000.25'));
    expect(w.withdrawalPendingBalance, Money.parse('50000'));
    expect(formatVnd(w.totalWithdrawn), '9.007.199.254.740.993,25 đ');
    expect(w.events.single.soldTickets, 1);
    expect(
        () => OrganizerWallet.fromJson(
            {...walletJson(), 'availableBalance': 0.1}),
        throwsFormatException);
  });
  for (final status in [
    'PENDING',
    'APPROVED',
    'COMPLETED',
    'REJECTED',
    'CANCELLED',
    'FUTURE'
  ]) {
    test('history $status UTC nullable balance and bank masking', () {
      final w = WithdrawalRequest.fromJson(withdrawalJson(status: status));
      expect(w.requestedAt, DateTime.utc(2026, 11, 29, 3));
      expect(w.availableBalanceAfter, isNull);
      expect(w.maskedAccount, '••••7890');
      expect(w.statusLabel, isNotEmpty);
      expect(maskAccount('1234'), '••••');
    });
  }
  for (final input in [
    '0',
    '-1',
    '1.001',
    '1,000,000',
    '1e3',
    'NaN',
    '1 000',
    ''
  ]) {
    test('reject invalid amount $input', () {
      final amount = WithdrawalDraft.parseAmount(input);
      expect(
          amount == null ||
              WithdrawalDraft(amount, 'QA', '123')
                  .validate(Money.parse('10000000'))
                  .containsKey('amount'),
          isTrue);
    });
  }
  test(
      'amount exact input decimal comma length requirements and balance ceiling',
      () {
    expect(WithdrawalDraft.parseAmount('125000,25'), draft.amount);
    expect(WithdrawalDraft.parseAmount('9007199254740993.25'),
        Money.parse('9007199254740993.25'));
    expect(draft.validate(draft.amount), isEmpty);
    expect(draft.validate(Money.parse('125000.24')), contains('amount'));
    expect(
        WithdrawalDraft(draft.amount, 'x' * 256, 'x' * 51)
            .validate(draft.amount)
            .keys,
        containsAll(['bankName', 'accountNumber']));
    expect(
        WithdrawalDraft(draft.amount, ' ', ' ').validate(draft.amount).length,
        2);
  });
  test(
      'repository exact3 fields JSON numeric precision CSRF keyed header no pagination or holder',
      () async {
    final adapter = FakeAdapter((r) async => response(
        encodeLosslessJson(r.method == 'POST'
            ? withdrawalJson(after: '875000.00')
            : r.path.endsWith('/wallet')
                ? walletJson()
                : [withdrawalJson(), withdrawalJson()]),
        r.method == 'POST' ? 201 : 200));
    final client = ApiClient(
        baseUrl: 'http://localhost:8080',
        cookieJar: CookieJar(),
        adapter: adapter,
        enableSession: false);
    addTearDown(client.close);
    final repo = OrganizerWalletRepositoryImpl(client);
    await repo.wallet();
    expect((await repo.history()).length, 1);
    expect(
        (await repo.submit(draft,
                idempotencyKey: '12345678-1234-4123-8123-123456789012'))
            .availableBalanceAfter,
        Money.parse('875000'));
    final r = adapter.requests.last;
    expect(r.method, 'POST');
    expect(r.path, '/api/organizer/withdrawals');
    expect(r.headers['X-CSRF-Protection'], '1');
    expect((r.data as Map).keys, ['amount', 'bankName', 'accountNumber']);
    expect(encodeLosslessJson(r.data),
        '{"amount":125000.25,"bankName":"QA Bank","accountNumber":"1234567890"}');
    expect(adapter.requests.every((r) => r.queryParameters.isEmpty), isTrue);
  });
  for (final role in UserRole.values) {
    test('wallet access $role', () async {
      final repo = FakeWallet();
      final c = mount(repo, role: role);
      await c.read(organizerWalletControllerProvider.notifier).ready;
      expect(repo.gets, role == UserRole.organizer ? 1 : 0);
    });
  }
  test(
      'one confirmed POST no optimistic debit reload authoritative wallet/history',
      () async {
    final gate = Completer<WithdrawalRequest>();
    final repo = FakeWallet()..create = (_) => gate.future;
    final c = mount(repo);
    final n = c.read(organizerWalletControllerProvider.notifier);
    await n.ready;
    final a = n.submit(draft);
    expect(await n.submit(draft), isFalse);
    expect(c.read(organizerWalletControllerProvider)!.wallet!.availableBalance,
        Money.parse('1000000.25'));
    repo.value = OrganizerWallet.fromJson(walletJson(available: '875000'));
    gate.complete(WithdrawalRequest.fromJson(withdrawalJson(after: '875000')));
    expect(await a, isTrue);
    expect(repo.posts, 1);
    expect(repo.gets, 2);
    expect(repo.lists, 2);
    expect(c.read(organizerWalletControllerProvider)!.outcome,
        WithdrawalOutcome.accepted);
    expect(c.read(organizerWalletControllerProvider)!.wallet!.availableBalance,
        Money.parse('875000'));
    expect(await n.submit(draft), isFalse);
    await n.beginAnother();
    expect(c.read(organizerWalletControllerProvider)!.canSubmit, isTrue);
  });
  test('timeout history match does not prove success or allow another POST',
      () async {
    final repo = FakeWallet()
      ..create = (_) => Future.error(
          const NetworkException(NetworkFailureKind.timeout, 'timeout'));
    final c = mount(repo);
    final n = c.read(organizerWalletControllerProvider.notifier);
    await n.ready;
    expect(await n.submit(draft), isFalse);
    expect(c.read(organizerWalletControllerProvider)!.outcome,
        WithdrawalOutcome.unknown);
    expect(repo.gets, 2);
    await n.refresh();
    await n.beginAnother();
    expect(await n.submit(draft), isFalse);
    expect(repo.posts, 1);
    expect(c.read(organizerWalletControllerProvider)!.history, isNotEmpty);
  });
  test('accepted but reload failed keeps receipt no new request until recheck',
      () async {
    final repo = FakeWallet();
    final c = mount(repo);
    final n = c.read(organizerWalletControllerProvider.notifier);
    await n.ready;
    repo.fetch = () => Future.error(StateError('offline'));
    expect(await n.submit(draft), isTrue);
    final s = c.read(organizerWalletControllerProvider)!;
    expect(s.receipt!.id, 1);
    expect(s.error, isNotNull);
    await n.beginAnother();
    expect(await n.submit(draft), isFalse);
    expect(repo.posts, 1);
  });
  for (final status in [400, 403, 409, 500]) {
    test('HTTP$status rejection vs UNKNOWN and no auto retry', () async {
      final repo = FakeWallet()
        ..create = (_) => Future.error(ServerException(
            status: status,
            message: 'sensitive',
            code: 'INSUFFICIENT_BALANCE',
            errors: {'amount': 'secret', 'notAField': 'secret'}));
      final c = mount(repo);
      final n = c.read(organizerWalletControllerProvider.notifier);
      await n.ready;
      await n.submit(draft);
      final s = c.read(organizerWalletControllerProvider)!;
      expect(
          s.outcome,
          status != 400
              ? WithdrawalOutcome.unknown
              : WithdrawalOutcome.rejected);
      expect(s.message, isNot(contains('sensitive')));
      expect(s.fields, isNot(contains('notAField')));
      expect(repo.posts, 1);
      expect(repo.gets, 2);
    });
  }
  test('stale refresh cannot overwrite newer snapshot', () async {
    final repo = FakeWallet();
    final c = mount(repo);
    final n = c.read(organizerWalletControllerProvider.notifier);
    await n.ready;
    final gate = Completer<OrganizerWallet>();
    repo.fetch = () => gate.future;
    final a = n.refresh();
    repo.fetch = null;
    repo.value = OrganizerWallet.fromJson(walletJson(available: '2.25'));
    await n.refresh();
    gate.complete(OrganizerWallet.fromJson(walletJson()));
    await a;
    expect(c.read(organizerWalletControllerProvider)!.wallet!.availableBalance,
        Money.parse('2.25'));
  });
  test(
      'account switch during POST ignores old receipt reload and private history',
      () async {
    final gate = Completer<WithdrawalRequest>();
    final repo = FakeWallet()..create = (_) => gate.future;
    final c = mount(repo);
    final n = c.read(organizerWalletControllerProvider.notifier);
    await n.ready;
    final a = n.submit(draft);
    repo.value = OrganizerWallet.fromJson(walletJson(available: '1'));
    repo.items = [];
    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(User(id: 2, role: UserRole.organizer)));
    c.read(organizerWalletControllerProvider);
    await n.ready;
    gate.complete(WithdrawalRequest.fromJson(withdrawalJson(after: '875000')));
    expect(await a, isFalse);
    expect(c.read(organizerWalletControllerProvider)!.receipt, isNull);
    expect(c.read(organizerWalletControllerProvider)!.wallet!.availableBalance,
        Money.parse('1'));
    expect(c.read(organizerWalletControllerProvider)!.history, isEmpty);
  });
  test('logout removes private data and blocks late GET', () async {
    final repo = FakeWallet();
    final c = mount(repo);
    final n = c.read(organizerWalletControllerProvider.notifier);
    await n.ready;
    final gate = Completer<OrganizerWallet>();
    repo.fetch = () => gate.future;
    final a = n.refresh();
    c.read(sessionInvalidatedEventProvider.notifier).state++;
    expect(c.read(organizerWalletControllerProvider), isNull);
    gate.complete(repo.value);
    await a;
    expect(c.read(organizerWalletControllerProvider), isNull);
    expect(await n.submit(draft), isFalse);
  });
}

import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/network/auth_interceptor.dart'
    show noAuthReplayKey;
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/utils/money.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/organizer/data/organizer_wallet_repository_impl.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/withdrawal_operation.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/withdrawal_request.dart';
import 'package:eventhub_mobile/features/organizer/presentation/controllers/organizer_wallet_controller.dart';
import '../../support/wallet_fixtures.dart';
import '../router/app_router_test.dart' show TestAuth, signed;
import '../core/network_error_test.dart' show FakeAdapter, response;

final draft =
    WithdrawalDraft(Money.parse('125000.25'), 'QA Bank', '1234567890');
WithdrawalRequest receipt() =>
    WithdrawalRequest.fromJson(withdrawalJson(after: '875000'));
const timeout = NetworkException(NetworkFailureKind.timeout, 'timeout');
void main() {
  late WalletMemoryStorage disk;
  late WithdrawalOperationStore store;
  setUp(() {
    disk = WalletMemoryStorage();
    store = WithdrawalOperationStore(disk, 'http://localhost:8080', 'test');
  });
  ProviderContainer mount(FakeWallet repo,
      {int owner = 1, WithdrawalOperationStore? journal}) {
    final c = ProviderContainer(overrides: [
      organizerWalletRepositoryProvider.overrideWithValue(repo),
      withdrawalOperationStoreProvider.overrideWithValue(journal ?? store),
      authControllerProvider.overrideWith(() => TestAuth(
          AuthState.authenticated(User(id: owner, role: UserRole.organizer))))
    ]);
    addTearDown(c.dispose);
    c.read(organizerWalletControllerProvider);
    return c;
  }

  OrganizerWalletController controller(ProviderContainer c) =>
      c.read(organizerWalletControllerProvider.notifier);
  OrganizerWalletState state(ProviderContainer c) =>
      c.read(organizerWalletControllerProvider)!;
  Future<void> unknown(FakeWallet repo, ProviderContainer c) async {
    repo.create = (_) => Future.error(timeout);
    await controller(c).ready;
    await controller(c).submit(draft);
    expect(state(c).outcome, WithdrawalOutcome.unknown);
  }

  test(
      'durable write gates POST, UUID v4, exact intent, no full beneficiary stored',
      () async {
    final entered = Completer<void>(), release = Completer<void>();
    disk.onWrite = (key, value) async {
      if (key == store.storageKey(1)) {
        if (!entered.isCompleted) entered.complete();
        await release.future;
      }
    };
    final repo = FakeWallet();
    final c = mount(repo);
    await controller(c).ready;
    final work = controller(c).submit(draft);
    await entered.future;
    expect(repo.posts, 0);
    expect(state(c).outcome, WithdrawalOutcome.preparing);
    expect(await controller(c).submit(draft), false);
    release.complete();
    expect(await work, true);
    final op = (await store.read(1))!;
    expect(withdrawalKeyPattern.hasMatch(op.key), true);
    expect(repo.lastKey, op.key);
    expect(op.amount, draft.amount);
    expect(op.state, WithdrawalOperationState.succeeded);
    expect(op.receipt!.accountNumber, '••••7890');
    expect(disk.values.values.join(), isNot(contains('1234567890')));
    expect(disk.values.values.join(), isNot(contains('access_token')));
    expect(repo.posts, 1);
  });
  for (final failSecret in [true, false]) {
    test('storage failure before POST at secret=$failSecret fails closed',
        () async {
      disk.onWrite = (key, value) async {
        if (key.endsWith('.secret') == failSecret) throw StateError('disk');
      };
      final repo = FakeWallet();
      final c = mount(repo);
      await controller(c).ready;
      expect(await controller(c).submit(draft), false);
      expect(repo.posts, 0);
      expect(state(c).canSubmit, false);
      expect(state(c).outcome, WithdrawalOutcome.unknown);
    });
  }
  test(
      'terminal write failure retains unresolved journal; GET recovers receipt',
      () async {
    disk.onWrite = (key, value) async {
      if (key == store.storageKey(1) &&
          jsonDecode(value)['record']['revision'] > 0) {
        throw StateError('disk');
      }
    };
    final repo = FakeWallet();
    final c = mount(repo);
    await controller(c).ready;
    expect(await controller(c).submit(draft), false);
    expect(repo.posts, 1);
    expect(state(c).canSubmit, false);
    expect(state(c).receipt, isNull);
    expect((await store.read(1))!.state, WithdrawalOperationState.submitting);
    disk.onWrite = null;
    repo.lookup =
        (key) async => WithdrawalOperationResult(key, receipt(), null);
    await controller(c).refresh();
    expect(state(c).outcome, WithdrawalOutcome.accepted);
    expect((await store.read(1))!.state, WithdrawalOperationState.succeeded);
    expect(repo.posts, 1);
  });
  for (final failure in <Object>[
    for (final status in [404, 401, 403, 409, 500])
      ServerException(status: status, message: 'private'),
    timeout
  ]) {
    test('restart unresolved lookup $failure never auto POST or new key',
        () async {
      final saved = await store.prepare(1, draft, () => true);
      final repo = FakeWallet()..lookup = (_) => Future.error(failure);
      final fresh =
          WithdrawalOperationStore(disk, 'http://localhost:8080', 'test');
      final c = mount(repo, journal: fresh);
      await controller(c).ready;
      expect(state(c).outcome, WithdrawalOutcome.unknown);
      expect(state(c).canSubmit, false);
      expect(state(c).operation!.key, saved.key);
      expect(repo.posts, 0);
      expect(repo.lookups, 1);
      await controller(c).beginAnother();
      expect(await controller(c).submit(draft), false);
      expect(repo.posts, 0);
    });
  }
  for (final rejected in [false, true]) {
    test(
        'restart authoritative ${rejected ? "REJECTED" : "SUCCEEDED"} original receipt',
        () async {
      final saved = await store.prepare(1, draft, () => true);
      final repo = FakeWallet()
        ..lookup = (key) async => WithdrawalOperationResult(
            key,
            rejected ? null : receipt(),
            rejected ? 'INSUFFICIENT_BALANCE' : null);
      final c = mount(repo);
      await controller(c).ready;
      expect(state(c).outcome,
          rejected ? WithdrawalOutcome.rejected : WithdrawalOutcome.accepted);
      expect(state(c).canSubmit, false);
      expect(repo.posts, 0);
      expect((await store.read(1))!.terminal, true);
      expect(state(c).operation!.key, saved.key);
      if (!rejected) {
        expect(state(c).receipt!.id, 1);
        expect(state(c).receipt!.availableBalanceAfter, Money.parse('875000'));
      }
      await controller(c).beginAnother();
      expect(state(c).canSubmit, true);
      expect(await store.read(1), isNull);
    });
  }
  test(
      'explicit replay requires matching fingerprint, reuses original key, never automatic',
      () async {
    final repo = FakeWallet();
    final c = mount(repo);
    await unknown(repo, c);
    final key = repo.lastKey;
    expect(await controller(c).submit(draft), false);
    expect(
        await controller(c).submit(
            WithdrawalDraft(draft.amount, 'QA Bank', '0000000000'),
            replayConfirmed: true),
        false);
    expect(repo.posts, 1);
    expect(state(c).message, contains('không khớp'));
    repo.create = null;
    expect(await controller(c).submit(draft, replayConfirmed: true), true);
    expect(repo.posts, 2);
    expect(repo.lastKey, key);
    expect(state(c).receipt!.id, 1);
    await controller(c).beginAnother();
    expect(await controller(c).submit(draft, replayConfirmed: true), false);
    expect(repo.posts, 2);
  });
  test('logout/login and A-B-A restore only own unresolved operation',
      () async {
    final repo = FakeWallet();
    final c = mount(repo);
    await unknown(repo, c);
    final key = repo.lastKey;
    final auth = c.read(authControllerProvider.notifier) as TestAuth;
    auth.emit(const AuthState.unauthenticated());
    expect(c.read(organizerWalletControllerProvider), isNull);
    expect((await store.read(1))!.key, key);
    auth.emit(
        const AuthState.authenticated(User(id: 2, role: UserRole.organizer)));
    c.read(organizerWalletControllerProvider);
    await controller(c).ready;
    expect(state(c).operation, isNull);
    expect(state(c).canSubmit, true);
    auth.emit(signed(UserRole.organizer));
    c.read(organizerWalletControllerProvider);
    await controller(c).ready;
    expect(state(c).operation!.key, key);
    expect(state(c).canSubmit, false);
    expect(repo.posts, 1);
  });
  test('session recovery rehydrates without POST', () async {
    final repo = FakeWallet();
    final c = mount(repo);
    await unknown(repo, c);
    final key = repo.lastKey;
    c.read(sessionRecoveryEventProvider.notifier).state++;
    expect(c.read(organizerWalletControllerProvider), isNull);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(signed(UserRole.organizer));
    c.read(organizerWalletControllerProvider);
    await controller(c).ready;
    expect(state(c).operation!.key, key);
    expect(repo.posts, 1);
  });
  test('late success after account switch cannot commit or expose A receipt',
      () async {
    final started = Completer<void>(),
        responseGate = Completer<WithdrawalRequest>();
    final repo = FakeWallet()
      ..create = (_) {
        started.complete();
        return responseGate.future;
      };
    final c = mount(repo);
    await controller(c).ready;
    final work = controller(c).submit(draft);
    await started.future;
    final key = repo.lastKey;
    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(User(id: 2, role: UserRole.organizer)));
    c.read(organizerWalletControllerProvider);
    await controller(c).ready;
    responseGate.complete(receipt());
    expect(await work, false);
    expect(state(c).receipt, isNull);
    expect(state(c).operation, isNull);
    expect((await store.read(1))!.key, key);
    expect((await store.read(1))!.terminal, false);
    expect(repo.posts, 1);
  });
  test('logout during durable write prevents POST but retains recovery record',
      () async {
    final entered = Completer<void>(), release = Completer<void>();
    disk.onWrite = (key, value) async {
      if (key == store.storageKey(1)) {
        entered.complete();
        await release.future;
      }
    };
    final repo = FakeWallet();
    final c = mount(repo);
    await controller(c).ready;
    final work = controller(c).submit(draft);
    await entered.future;
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    expect(c.read(organizerWalletControllerProvider), isNull);
    release.complete();
    expect(await work, false);
    expect(repo.posts, 0);
    expect(await store.read(1), isNotNull);
  });
  for (final corrupt in ['json', 'signature', 'version', 'secret', 'owner']) {
    test('corrupt $corrupt fails closed and cannot POST', () async {
      await store.prepare(1, draft, () => true);
      final key = store.storageKey(1);
      if (corrupt == 'json') {
        disk.values[key] = '{';
      } else if (corrupt == 'secret') {
        disk.values.remove('$key.secret');
      } else {
        final j = jsonDecode(disk.values[key]!) as Map<String, dynamic>;
        if (corrupt == 'signature') {
          j['record']['minorUnits'] = '1';
        }
        if (corrupt == 'version') {
          j['record']['schema'] = 2;
        }
        if (corrupt == 'owner') {
          j['record']['owner'] = 2;
        }
        // Exercise schema/owner validation independently of integrity validation.
        if (corrupt != 'signature') {
          j['mac'] = Hmac(sha256, base64Decode(disk.values['$key.secret']!))
              .convert(utf8.encode(jsonEncode(j['record'])))
              .toString();
        }
        disk.values[key] = jsonEncode(j);
      }
      final repo = FakeWallet();
      final c = mount(repo);
      await controller(c).ready;
      expect(state(c).canSubmit, false);
      expect(state(c).error, isNotNull);
      expect(await controller(c).submit(draft), false);
      expect(repo.posts, 0);
    });
  }
  test('origin/environment isolation and CAS cannot erase newer operation',
      () async {
    final a = await store.prepare(1, draft, () => true);
    final terminal = await store.update(
        a, WithdrawalOperationState.succeeded, () => true,
        receipt: receipt());
    expect(await store.clearMatching(a, () => true), false);
    expect(await store.clearMatching(terminal, () => false), false);
    expect(await store.clearMatching(terminal, () => true), true);
    final b = await store.prepare(1, draft, () => true);
    expect(b.key, isNot(a.key));
    expect(await store.clearMatching(terminal, () => true), false);
    await expectLater(
        store.update(a, WithdrawalOperationState.unknown, () => true),
        throwsStateError);
    expect((await store.read(1))!.key, b.key);
    expect(
        await WithdrawalOperationStore(disk, 'https://localhost:8080', 'test')
            .read(1),
        isNull);
    expect(
        await WithdrawalOperationStore(
                disk, 'http://localhost:8080', 'production')
            .read(1),
        isNull);
    expect(await store.read(2), isNull);
  });
  test('mismatched authoritative receipt/key remains unresolved', () async {
    final op = await store.prepare(1, draft, () => true);
    final repo = FakeWallet()
      ..lookup = (key) async => WithdrawalOperationResult(
          key,
          WithdrawalRequest.fromJson(withdrawalJson(amount: '1', after: '1')),
          null);
    final c = mount(repo);
    await controller(c).ready;
    expect(state(c).receipt, isNull);
    expect(state(c).canSubmit, false);
    repo.lookup =
        (_) async => WithdrawalOperationResult('wrong', receipt(), null);
    await controller(c).refresh();
    expect((await store.read(1))!.revision, op.revision);
    expect(repo.posts, 0);
  });
  test(
      'canonical UTF8 length frame matches independently constructed Java vector; exact huge money',
      () async {
    final d = WithdrawalDraft(
        Money.parse('9007199254740993.25'), ' \u2003QA Bank\t', ' 001234 ');
    final bytes = withdrawalCanonicalBytes(d);
    // Literal Java ByteBuffer big-endian framing of the four normalized UTF8 fields.
    final expected = <int>[
      0,
      0,
      0,
      13,
      ...utf8.encode('withdrawal:v1'),
      0,
      0,
      0,
      19,
      ...utf8.encode('9007199254740993.25'),
      0,
      0,
      0,
      7,
      ...utf8.encode('QA Bank'),
      0,
      0,
      0,
      6,
      ...utf8.encode('001234')
    ];
    expect(bytes, expected);
    expect(sha256.convert(bytes), sha256.convert(expected));
    final op = await store.prepare(1, d, () => true);
    expect(op.amount, d.amount);
    expect(
        await store.matches(op, WithdrawalDraft(d.amount, 'QA Bank', '001234')),
        true);
    expect(
        await store.matches(op, WithdrawalDraft(d.amount, 'QA Bank', '1234')),
        false);
    expect(stripWithdrawalField('\u00a0QA\u00a0'), '\u00a0QA\u00a0');
  });
  test(
      'repository lookup lossless receipt and financial POST header no 401 retry',
      () async {
    const key = '12345678-1234-4123-8123-123456789012';
    final adapter = FakeAdapter((r) async => r.method == 'POST'
        ? response('{"code":"UNAUTHORIZED","message":"expired"}', 401)
        : response(
            encodeLosslessJson({
              'idempotencyKey': key,
              'state': 'SUCCEEDED',
              'responseStatus': 201,
              'responseBody':
                  withdrawalJson(amount: '9007199254740993.25', after: '875000')
            }),
            200));
    final client = ApiClient(
        baseUrl: 'http://localhost:8080',
        cookieJar: CookieJar(),
        adapter: adapter,
        enableSession: false);
    addTearDown(client.close);
    final repo = OrganizerWalletRepositoryImpl(client);
    expect((await repo.operation(key)).receipt!.amount,
        Money.parse('9007199254740993.25'));
    await expectLater(repo.submit(draft, idempotencyKey: key),
        throwsA(isA<ServerException>()));
    expect(adapter.requests.where((r) => r.method == 'POST').length, 1);
    expect(adapter.requests.last.headers['Idempotency-Key'], key);
    expect(adapter.requests.last.headers['X-CSRF-Protection'], '1');
    expect(adapter.requests.last.extra[noAuthReplayKey], true);
    expect(adapter.requests.length, 2);
    expect(
        () => WithdrawalOperationResult.fromJson({
              'idempotencyKey': key,
              'state': 'REJECTED',
              'responseStatus': 400,
              'responseBody': {'code': 'INSUFFICIENT_BALANCE'}
            }, key),
        returnsNormally);
    expect(
        () => WithdrawalOperationResult.fromJson({
              'idempotencyKey': key,
              'state': 'REJECTED',
              'responseStatus': 403,
              'responseBody': {'code': 'INSUFFICIENT_BALANCE'}
            }, key),
        throwsFormatException);
  });
}

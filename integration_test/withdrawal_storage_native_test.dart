import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:eventhub_mobile/core/storage/cookie_storage.dart';
import 'package:eventhub_mobile/core/utils/money.dart';
import 'package:eventhub_mobile/features/organizer/data/withdrawal_operation_store.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/withdrawal_operation.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/withdrawal_request.dart';

// Two separate app launches, no HTTP client and no live financial requests.
// Only this explicitly named QA namespace is created or deleted.
// Run BOTH phases with flutter test --no-uninstall and the same QA_STORAGE_RUN.
// The default integration-test uninstall deletes Android app storage.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const run = String.fromEnvironment('QA_STORAGE_RUN');
  const phase = String.fromEnvironment('QA_STORAGE_PHASE');
  testWidgets('native W01 secure journal $phase across app launches',
      (_) async {
    expect(run, matches(r'^qa-[0-9]+$'));
    expect(phase, anyOf('prepare', 'restore'));
    const backend = PlatformCookieBackend();
    const native = FlutterSecureStorage();
    final environment = 'integration-$run';
    const origin = 'http://127.0.0.1:8080';
    final store = WithdrawalOperationStore(backend, origin, environment);
    const owner = 123456789;
    final key = store.storageKey(owner);
    final expectedKey = '$key.qa-expected';
    final cookies = SecureCookieStorage(
        origin: origin, environment: environment, backend: backend);
    if (phase == 'prepare') {
      expect(await store.read(owner), isNull);
      final prepared = await store.prepare(
          owner,
          WithdrawalDraft(
              Money.parse('9007199254740993.01'), 'QA Bank', '001234567890'),
          () => true);
      await store.update(
          prepared, WithdrawalOperationState.unknown, () => true);
      await backend.write(expectedKey, prepared.key);
      await cookies.resetOwnedSession();
      expect((await store.read(owner))!.key, prepared.key);
      expect((await backend.read(key))!, isNot(contains('001234567890')));
      return;
    }
    try {
      final record = await store.read(owner);
      expect(record, isNotNull,
          reason: 'Prepare and restore must retain the same app installation');
      final recovered = record!;
      expect(recovered.key, await backend.read(expectedKey));
      expect(recovered.state, WithdrawalOperationState.unknown);
      expect(recovered.amount, Money.parse('9007199254740993.01'));
      expect(await store.read(owner + 1), isNull);
      expect(
          await WithdrawalOperationStore(backend, origin, '$environment-other')
              .read(owner),
          isNull);
      expect(await store.clearMatching(recovered, () => true), isFalse);
      final raw = (await backend.read(key))!;
      await backend.write(key, raw.replaceFirst('QA Bank', 'Tampered Bank'));
      await expectLater(store.read(owner), throwsFormatException);
      await backend.write(key, raw);
      await native.delete(key: '$key.secret');
      await expectLater(store.read(owner), throwsFormatException);
    } finally {
      for (final owned in [key, '$key.secret', expectedKey, cookies.key]) {
        await native.delete(key: owned);
      }
    }
  });
}

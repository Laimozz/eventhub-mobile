import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/env_config.dart';
import '../../../core/storage/cookie_storage.dart';
import '../domain/models/withdrawal_operation.dart';
import '../domain/models/withdrawal_request.dart';

final withdrawalOperationStoreProvider = Provider((ref) =>
    WithdrawalOperationStore(
        const PlatformCookieBackend(),
        EnvConfig.apiBaseUrl,
        const String.fromEnvironment('APP_ENV', defaultValue: 'development')));

/// Single writer per ProviderContainer. Logout never deletes this financial journal.
/// All mutations compare key/revision in the same queue, including clear.
class WithdrawalOperationStore {
  WithdrawalOperationStore(this.backend, String origin, this.environment)
      : origin = Uri.parse(origin).origin;
  final SecureCookieBackend backend;
  final String origin, environment;
  Future<void> _tail = Future.value();
  String storageKey(int owner) =>
      'eventhub.withdrawal.v1.${Uri.encodeComponent(environment)}.${Uri.encodeComponent(origin)}.$owner';
  Future<T> _serial<T>(Future<T> Function() f) {
    final result = _tail.then((_) => f());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  List<int> _random(int n) {
    final r = Random.secure();
    return List.generate(n, (_) => r.nextInt(256));
  }

  String _uuid() {
    final bytes = _random(16);
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final s = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }

  String _mac(List<int> secret, List<int> bytes) =>
      Hmac(sha256, secret).convert(bytes).toString();
  bool _equal(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<List<int>> _secret(int owner, {bool create = false}) async {
    final key = '${storageKey(owner)}.secret';
    final raw = await backend.read(key);
    if (raw != null) {
      final bytes = base64Decode(raw);
      if (bytes.length == 32) return bytes;
      throw const FormatException('Invalid withdrawal recovery secret');
    }
    if (!create) {
      throw const FormatException('Missing withdrawal recovery secret');
    }
    final bytes = _random(32);
    await backend.write(key, base64Encode(bytes));
    return bytes;
  }

  Future<WithdrawalOperation?> _read(int owner) async {
    final raw = await backend.read(storageKey(owner));
    if (raw == null || raw == '{}') return null;
    final envelope = jsonDecode(raw) as Map<String, dynamic>;
    final data = envelope['record'] as Map<String, dynamic>;
    final secret = await _secret(owner);
    if (!_equal(_mac(secret, utf8.encode(jsonEncode(data))),
            envelope['mac'] as String) ||
        data['schema'] != 1 ||
        data['owner'] != owner ||
        owner <= 0 ||
        data['origin'] != origin ||
        data['environment'] != environment ||
        data['currency'] != 'VND' ||
        !withdrawalKeyPattern.hasMatch(data['key'] as String) ||
        (data['revision'] as int) < 0 ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(data['payloadHmac'] as String) ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(data['beneficiaryRef'] as String) ||
        !(data['maskedAccount'] as String).startsWith('••••')) {
      throw const FormatException('Invalid withdrawal journal');
    }
    DateTime.parse(data['createdAt'] as String);
    DateTime.parse(data['updatedAt'] as String);
    final op = WithdrawalOperation(data);
    if (op.amount.minorUnits <= BigInt.zero ||
        op.bankName.isEmpty ||
        (op.state == WithdrawalOperationState.succeeded &&
            op.receipt == null) ||
        (op.state == WithdrawalOperationState.rejected &&
            !const ['INVALID_AMOUNT', 'INSUFFICIENT_BALANCE']
                .contains(data['errorCode']))) {
      throw const FormatException('Invalid withdrawal state');
    }
    return op;
  }

  Future<WithdrawalOperation?> read(int owner) => _serial(() => _read(owner));
  Future<void> _write(WithdrawalOperation op, List<int> secret) =>
      backend.write(
          storageKey(op.owner),
          jsonEncode({
            'record': op.data,
            'mac': _mac(secret, utf8.encode(jsonEncode(op.data)))
          }));
  Future<WithdrawalOperation> prepare(
          int owner, WithdrawalDraft draft, bool Function() current) =>
      _serial(() async {
        if (owner <= 0 || await _read(owner) != null) {
          throw StateError('Existing withdrawal operation');
        }
        final secret = await _secret(owner, create: true);
        if (!current()) throw StateError('Session changed');
        final now = DateTime.now().toUtc().toIso8601String();
        final op = WithdrawalOperation({
          'schema': 1,
          'origin': origin,
          'environment': environment,
          'owner': owner,
          'key': _uuid(),
          'revision': 0,
          'minorUnits': draft.amount.minorUnits.toString(),
          'currency': 'VND',
          'bankName': stripWithdrawalField(draft.bankName),
          'maskedAccount':
              maskAccount(stripWithdrawalField(draft.accountNumber)),
          'beneficiaryRef': _mac(
              secret,
              utf8.encode(
                  'beneficiary:v1:${stripWithdrawalField(draft.accountNumber)}')),
          'payloadHmac': _mac(secret, withdrawalCanonicalBytes(draft)),
          'state': WithdrawalOperationState.submitting.name,
          'createdAt': now,
          'updatedAt': now
        });
        await _write(op, secret);
        return op;
      });
  Future<bool> matches(WithdrawalOperation op, WithdrawalDraft draft) =>
      _serial(() async {
        final saved = await _read(op.owner);
        return saved?.key == op.key &&
            saved?.revision == op.revision &&
            _equal(op.data['payloadHmac'] as String,
                _mac(await _secret(op.owner), withdrawalCanonicalBytes(draft)));
      });
  Future<WithdrawalOperation> update(WithdrawalOperation expected,
          WithdrawalOperationState state, bool Function() current,
          {WithdrawalRequest? receipt, String? errorCode}) =>
      _serial(() async {
        final saved = await _read(expected.owner);
        if (saved?.key != expected.key ||
            saved?.revision != expected.revision ||
            saved?.terminal == true ||
            !current()) {
          throw StateError('Stale withdrawal completion');
        }
        final secret = await _secret(expected.owner);
        if ((state == WithdrawalOperationState.succeeded && receipt == null) ||
            (state == WithdrawalOperationState.rejected &&
                !const ['INVALID_AMOUNT', 'INSUFFICIENT_BALANCE']
                    .contains(errorCode))) {
          throw const FormatException('Unconfirmed terminal operation');
        }
        if (receipt != null &&
            !_equal(
                expected.data['payloadHmac'] as String,
                _mac(
                    secret,
                    withdrawalCanonicalBytes(WithdrawalDraft(receipt.amount,
                        receipt.bankName, receipt.accountNumber))))) {
          throw const FormatException('Mismatched withdrawal receipt');
        }
        if (!current()) throw StateError('Session changed');
        final op = WithdrawalOperation({
          ...expected.data,
          'revision': expected.revision + 1,
          'state': state.name,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
          if (receipt != null)
            'receipt': {
              'id': receipt.id,
              'status': receipt.status,
              'requestedAt': receipt.requestedAt.toUtc().toIso8601String(),
              'balanceAfter':
                  receipt.availableBalanceAfter!.minorUnits.toString()
            },
          if (receipt != null) 'withdrawalId': receipt.id,
          if (errorCode != null) 'errorCode': errorCode
        });
        await _write(op, secret);
        return op;
      });
  Future<bool> clearMatching(
          WithdrawalOperation expected, bool Function() current) =>
      _serial(() async {
        final saved = await _read(expected.owner);
        if (saved?.key != expected.key ||
            saved?.revision != expected.revision ||
            saved?.terminal != true ||
            !current()) {
          return false;
        }
        await backend.write(storageKey(expected.owner), '{}');
        return true;
      });
}

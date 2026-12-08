import 'dart:convert';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config/env_config.dart';
import '../../../../core/storage/cookie_storage.dart';

final adminWithdrawalUncertaintyStoreProvider = Provider((ref) =>
    AdminWithdrawalUncertaintyStore(
        const PlatformCookieBackend(),
        EnvConfig.apiBaseUrl,
        const String.fromEnvironment('APP_ENV', defaultValue: 'development')));

class AdminWithdrawalMarker {
  const AdminWithdrawalMarker(
      this.owner, this.requestId, this.action, this.identity);
  final int owner, requestId;
  final String action, identity;
}

/// One serialized writer. Only identity is persisted, never the submitted code,
/// reason, amount or beneficiary. This namespace is not erased on logout.
class AdminWithdrawalUncertaintyStore {
  AdminWithdrawalUncertaintyStore(this.backend, String origin, this.environment)
      : origin = Uri.parse(origin).origin;
  final SecureCookieBackend backend;
  final String origin, environment;
  Future<void> _tail = Future.value();
  String storageKey(int owner, int id) =>
      'eventhub.admin.withdrawal.v1.${Uri.encodeComponent(environment)}.${Uri.encodeComponent(origin)}.$owner.$id';
  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<AdminWithdrawalMarker?> _read(int owner, int id) async {
    if (owner < 1 || id < 1) {
      throw const FormatException('Invalid journal owner');
    }
    final raw = await backend.read(storageKey(owner, id));
    if (raw == null) return null;
    final j = jsonDecode(raw) as Map<String, dynamic>;
    if (j['schema'] != 1 ||
        j['owner'] != owner ||
        j['requestId'] != id ||
        j['origin'] != origin ||
        j['environment'] != environment ||
        !j.containsKey('marker')) {
      throw const FormatException('Invalid withdrawal journal');
    }
    if (j['marker'] == null) return null;
    final m = j['marker'] as Map<String, dynamic>;
    if (!['approve', 'reject'].contains(m['action']) ||
        m['identity'] is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(m['identity'] as String)) {
      throw const FormatException('Invalid withdrawal marker');
    }
    return AdminWithdrawalMarker(
        owner, id, m['action'] as String, m['identity'] as String);
  }

  Future<AdminWithdrawalMarker?> read(int owner, int id) =>
      _serial(() => _read(owner, id));
  Future<void> _write(int owner, int id, AdminWithdrawalMarker? marker) =>
      backend.write(
          storageKey(owner, id),
          jsonEncode({
            'schema': 1,
            'owner': owner,
            'requestId': id,
            'origin': origin,
            'environment': environment,
            'marker': marker == null
                ? null
                : {'action': marker.action, 'identity': marker.identity},
          }));
  Future<AdminWithdrawalMarker> prepare(
          int owner, int id, bool approve, bool Function() current) =>
      _serial(() async {
        if (await _read(owner, id) != null || !current()) {
          throw StateError('Unresolved withdrawal or changed session');
        }
        final random = Random.secure();
        final marker = AdminWithdrawalMarker(
            owner,
            id,
            approve ? 'approve' : 'reject',
            List.generate(
                    32,
                    (_) =>
                        random.nextInt(256).toRadixString(16).padLeft(2, '0'))
                .join());
        await _write(owner, id, marker);
        final saved = await _read(owner, id);
        if (saved?.identity != marker.identity) {
          throw StateError('Journal write not confirmed');
        }
        return marker;
      });

  /// Caller must supply authoritative terminal evidence. CAS prevents a late
  /// completion from clearing a newer intent. No reset/acknowledge bypass.
  Future<void> resolve(AdminWithdrawalMarker marker) => _serial(() async {
        final saved = await _read(marker.owner, marker.requestId);
        if (saved?.identity != marker.identity) {
          throw StateError('Journal changed');
        }
        await _write(marker.owner, marker.requestId, null);
        if (await _read(marker.owner, marker.requestId) != null) {
          throw StateError('Journal clear not confirmed');
        }
      });
}

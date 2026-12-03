import 'dart:convert';
import '../../../core/storage/cookie_storage.dart';

/// One serialized, origin-scoped journal. No URL, raw callback or auth cookie.
class PaymentAttemptStore {
  PaymentAttemptStore(this.backend, this.origin, this.environment);
  final SecureCookieBackend backend;
  final String origin, environment;
  String get key =>
      'eventhub.payment.$environment.${Uri.encodeComponent(origin)}';
  Future<void> _tail = Future.value();
  Future<T> _serial<T>(Future<T> Function() action) {
    final work = _tail.then((_) => action());
    _tail = work.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return work;
  }

  Future<Map<String, dynamic>?> read() => _serial(() async {
        final raw = await backend.read(key);
        if (raw == null || raw == '{}') return null;
        final json = jsonDecode(raw);
        if (json is! Map<String, dynamic> ||
            json['origin'] != origin ||
            json['userId'] is! int ||
            json['bookingId'] is! int ||
            (json['userId'] as int) <= 0 ||
            (json['bookingId'] as int) <= 0) {
          throw const FormatException('Invalid payment recovery metadata');
        }
        return json;
      });
  Future<void> save(int userId, int bookingId,
          {int? paymentId, String? transactionId}) =>
      _serial(() => backend.write(
          key,
          jsonEncode({
            'origin': origin,
            'userId': userId,
            'bookingId': bookingId,
            if (paymentId != null) 'paymentId': paymentId,
            if (transactionId != null) 'transactionId': transactionId,
          })));
  Future<void> clear() => _serial(() => backend.write(key, '{}'));

  /// Compare and clear inside the same queue as save: an old result must never
  /// erase a newer attempt. The caller's epoch is checked at commit time too.
  Future<void> clearMatching(
          Map<String, dynamic> expected, bool Function() current) =>
      _serial(() async {
        final raw = await backend.read(key);
        if (raw == null || raw == '{}') return;
        final saved = jsonDecode(raw);
        if (saved is! Map || !current()) return;
        for (final field in [
          'origin',
          'userId',
          'bookingId',
          'paymentId',
          'transactionId'
        ]) {
          if (saved[field] != expected[field]) return;
        }
        await backend.write(key, '{}');
      });
}

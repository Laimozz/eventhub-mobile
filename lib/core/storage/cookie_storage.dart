import 'dart:convert';
import 'dart:math';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../errors/exceptions.dart';

/// cookie_jar 4.0.9 combines Secure/expiry with OR in _check(). Enforce both.
final class SecurePersistCookieJar extends PersistCookieJar {
  SecurePersistCookieJar({required super.storage})
      : super(ignoreExpires: false, deleteHostCookiesWhenLoadFailed: false);

  @override
  Future<void> deleteAll() async {
    // Explicit logout/login invalidation must be able to erase a corrupt owned
    // namespace without first decoding it. Normal reads still fail closed.
    final secure = storage;
    if (secure is SecureCookieStorage) {
      await secure.resetOwnedSession();
      hostCookies.clear();
      domainCookies.clear();
      // Reload the now-empty index to reset PersistCookieJar's private host set,
      // without a second secure write or touching any other namespace.
      await forceInit();
      return;
    }
    await super.deleteAll();
  }

  @override
  Future<List<Cookie>> loadForRequest(Uri uri) async {
    final cookies = await super.loadForRequest(uri);
    final valid = <Cookie>{};
    for (final host in [...hostCookies.values, ...domainCookies.values]) {
      // PersistCookieJar restores nested maps lazily; cast each leaf explicitly.
      for (final path in host.cast<String, dynamic>().values) {
        for (final saved in (path as Map).values.cast<SerializableCookie>()) {
          if (!saved.isExpired() &&
              (!saved.cookie.secure || uri.scheme == 'https')) {
            valid.add(saved.cookie);
          }
        }
      }
    }
    return cookies.where(valid.contains).toList();
  }
}

/// Narrow seam for platform storage tests. Production uses Keychain/Keystore.
abstract interface class SecureCookieBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

final class PlatformCookieBackend implements SecureCookieBackend {
  const PlatformCookieBackend();
  static const _storage = FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
}

/// One atomic secure value contains generation + jar entries. No FileStorage.
/// Keys isolate environment/origin; entries additionally isolate generation.
final class SecureCookieStorage implements Storage {
  SecureCookieStorage(
      {required String origin,
      required String environment,
      SecureCookieBackend backend = const PlatformCookieBackend()})
      : _backend = backend,
        key =
            'eventhub.cookies.v1.${Uri.encodeComponent(environment)}.${Uri.encodeComponent(origin)}';
  final SecureCookieBackend _backend;
  final String key;
  Map<String, String> _entries = {};
  String? _generation;
  bool _initialized = false;

  /// Installed only while the serialized response operation owns the jar.
  bool Function()? canWrite;

  String _newGeneration() {
    final random = Random.secure();
    return List.generate(
            16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {
    if (_initialized) return;
    try {
      final raw = await _backend.read(key);
      if (raw == null) {
        _generation = _newGeneration();
      } else {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        final generation = data['generation'] as String;
        if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(generation)) {
          throw const FormatException();
        }
        _generation = generation;
        _entries = Map<String, String>.from(data['entries'] as Map);
      }
      _initialized = true;
    } catch (_) {
      throw const SessionStorageException();
    }
  }

  String _entry(String name) => '${_generation!}:$name';

  @override
  Future<String?> read(String name) async {
    await init(true, false);
    final value = _entries[_entry(name)];
    if (value == null) return null;
    // Validate before PersistCookieJar's corruption handlers can silently delete.
    try {
      final data = jsonDecode(value);
      if (name == '.index') {
        List<String>.from(data as List);
      } else {
        void validateCookies(Map map) {
          for (final path in map.values) {
            for (final cookie in (path as Map).values) {
              SerializableCookie.fromJson(cookie as String);
            }
          }
        }

        if (name == '.domains') {
          for (final host in (data as Map).values) {
            validateCookies(host as Map);
          }
        } else {
          validateCookies(data as Map);
        }
      }
      return value;
    } catch (_) {
      throw const SessionStorageException();
    }
  }

  Future<void> _commit(Map<String, String> entries, String generation) async {
    if (canWrite?.call() == false) throw const SessionChangedException();
    try {
      await _backend.write(
          key, jsonEncode({'generation': generation, 'entries': entries}));
      _entries = entries;
      _generation = generation;
    } catch (_) {
      throw const SessionStorageException();
    }
  }

  @override
  Future<void> write(String name, String value) async {
    await init(true, false);
    await _commit({..._entries, _entry(name): value}, _generation!);
  }

  @override
  Future<void> delete(String name) async {
    await init(true, false);
    await _commit({..._entries}..remove(_entry(name)), _generation!);
  }

  @override
  Future<void> deleteAll(List<String> keys) async {
    await init(true, false);
    await _commit({}, _newGeneration());
  }

  Future<void> resetOwnedSession() async {
    await _commit({}, _newGeneration());
    _initialized = true;
  }
}

/// Serializes jar reads/writes/clears, including asynchronous secure writes.
/// The caller checks its epoch inside this lock, BEFORE cookie persistence.
final class SessionCookieStore {
  SessionCookieStore(CookieJar jar, {CookieJar Function()? reopen})
      : _jar = jar,
        _reopen = reopen;
  CookieJar _jar;
  final CookieJar Function()? _reopen;
  Future<void> _tail = Future.value();
  bool _failed = false;

  Future<T> access<T>(Future<T> Function(CookieJar jar) action,
      {bool recovery = false, bool Function()? canWrite}) {
    final result = _tail.then((_) async {
      if (_failed && !recovery) throw const SessionStorageException();
      final jar = _jar;
      final storage =
          jar is PersistCookieJar && jar.storage is SecureCookieStorage
              ? jar.storage as SecureCookieStorage
              : null;
      storage?.canWrite = canWrite;
      try {
        final result = await action(_jar);
        if (recovery) _failed = false;
        return result;
      } on SessionChangedException {
        rethrow;
      } catch (_) {
        _failed = true;
        throw const SessionStorageException();
      } finally {
        storage?.canWrite = null;
      }
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> clear() => access((jar) => jar.deleteAll(), recovery: true);

  /// Explicit recovery retries secure loading, discarding a partially mutated
  /// in-memory jar without deleting stored credentials or falling back to files.
  Future<void> recover(Uri uri) => access((_) async {
        final reopen = _reopen;
        if (reopen == null) throw const SessionStorageException();
        final replacement = reopen();
        await replacement.loadForRequest(uri);
        _jar = replacement;
      }, recovery: true);
}

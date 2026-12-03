import 'dart:async';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import '../errors/exceptions.dart';
import '../storage/cookie_storage.dart';
import 'api_endpoints.dart';
import 'error_interceptor.dart';

void checkCancelled(CancelToken? token) {
  if (token?.isCancelled == true) throw token!.cancelError!;
}

const sessionEpochKey = 'eventhub.sessionEpoch';
const tokenVersionKey = 'eventhub.tokenVersion';
const retriedKey = 'eventhub.retriedAfterRefresh';
const managedAuthKey = 'eventhub.managedAuth';
const noAuthReplayKey = 'eventhub.noAuthReplay';

String normalizedAuthPath(String path) =>
    path.endsWith('/') ? path.substring(0, path.length - 1) : path;
bool isAuthPath(String path) => const {
      ApiEndpoints.login,
      ApiEndpoints.register,
      ApiEndpoints.refresh,
      ApiEndpoints.logout
    }.contains(normalizedAuthPath(path));

/// Core-only session coordination; future feature providers subscribe to callbacks.
final class SessionCoordinator {
  SessionCoordinator(
      {required this.cookies,
      required this.origin,
      required this.refreshDio,
      this.onExpired,
      this.onInvalidated,
      this.onRecovery,
      this.settleTimeout = const Duration(seconds: 2)});
  final SessionCookieStore cookies;
  final Uri origin;
  final Dio refreshDio;
  final void Function()? onExpired;
  final void Function()? onInvalidated;
  final void Function()? onRecovery;
  final Duration settleTimeout;
  int epoch = 0;
  int tokenVersion = 0;
  bool blocked = false;
  bool _disposed = false;
  // Unlike epoch, this does not advance when a queued login starts. It records
  // session-ending intents, so older queued logins cannot mint a newer epoch.
  int _invalidationGeneration = 0;
  Future<Response<dynamic>>? _pendingRefresh;
  CancelToken? _refreshCancel;
  Future<void> _transition = Future.value();

  bool current(RequestOptions options) =>
      !_disposed && options.extra[sessionEpochKey] == epoch;
  bool canPersist(RequestOptions options) =>
      current(options) && options.extra[tokenVersionKey] == tokenVersion;

  bool _currentEpoch(int expected) => !_disposed && epoch == expected;

  void reportRecovery(int expectedEpoch) {
    if (_currentEpoch(expectedEpoch)) onRecovery?.call();
  }

  void prepare(RequestOptions options) {
    if (_disposed) throw const SessionChangedException();
    final path = normalizedAuthPath(options.uri.path);
    if (const {ApiEndpoints.login, ApiEndpoints.logout, ApiEndpoints.refresh}
            .contains(path) &&
        options.extra[managedAuthKey] != true) {
      throw const SessionChangedException(); // Auth must use ApiClient.request.
    }
    if (options.extra.containsKey(sessionEpochKey) && !current(options)) {
      throw const SessionChangedException();
    }
    final public = options.method == 'GET' &&
        (path.startsWith('/api/public/') || path == '/api/categories');
    if (blocked && !public && !isAuthPath(path)) {
      throw const SessionChangedException();
    }
    options.extra[sessionEpochKey] = epoch;
    options.extra[tokenVersionKey] = tokenVersion;
    options.headers.removeWhere((key, _) => key.toLowerCase() == 'cookie');
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = _transition.then((_) => action());
    _transition =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  void _invalidate() {
    epoch++;
    blocked = true;
    onInvalidated?.call();
  }

  Future<void> _settleRefresh() async {
    _refreshCancel?.cancel();
    final pending = _pendingRefresh;
    if (pending != null) {
      try {
        await pending.timeout(settleTimeout);
      } catch (_) {/* Epoch already invalidated. */}
    }
  }

  Future<Response<dynamic>> login(
      Future<Response<dynamic>> Function(int epoch) send) {
    final admittedGeneration = _invalidationGeneration;
    return _serialize(() async {
      if (_disposed || admittedGeneration != _invalidationGeneration) {
        throw const SessionChangedException();
      }
      _invalidate();
      final started = epoch;
      await _settleRefresh();
      try {
        if (!_currentEpoch(started)) throw const SessionChangedException();
        await cookies.clear();
        if (!_currentEpoch(started)) throw const SessionChangedException();
        final response = await send(started);
        if (!_currentEpoch(started)) throw const SessionChangedException();
        tokenVersion++;
        blocked = false;
        return response;
      } on SessionStorageException {
        reportRecovery(started);
        rethrow;
      }
    });
  }

  Future<Response<dynamic>> logout(
      Future<Response<dynamic>> Function(int epoch) send) {
    // Synchronous invalidation: old requests cannot update cookies or private data.
    _invalidationGeneration++;
    _invalidate();
    return _serialize(() async {
      final started = epoch;
      await _settleRefresh();
      try {
        return await send(epoch);
      } finally {
        try {
          await cookies.clear();
        } on SessionStorageException {
          reportRecovery(started);
          rethrow;
        }
      }
    });
  }

  Future<void> expire(int expectedEpoch) async {
    if (!_currentEpoch(expectedEpoch) || blocked) return;
    _invalidationGeneration++;
    _invalidate();
    final started = epoch;
    try {
      await cookies.clear();
    } on SessionStorageException {
      reportRecovery(started);
      rethrow;
    } finally {
      if (_currentEpoch(started)) onExpired?.call();
    }
  }

  Future<Response<dynamic>> refresh() {
    if (blocked || _disposed) {
      return Future.error(const SessionChangedException());
    }
    if (_pendingRefresh != null) return _pendingRefresh!;
    final started = epoch;
    final cancel = CancelToken();
    _refreshCancel = cancel;
    late final Future<Response<dynamic>> pending;
    pending = (() async {
      try {
        final response = await refreshDio.post<dynamic>(ApiEndpoints.refresh,
            cancelToken: cancel,
            options: Options(extra: {
              managedAuthKey: true,
              sessionEpochKey: started,
              tokenVersionKey: tokenVersion
            }));
        if (!_currentEpoch(started) || blocked) {
          throw const SessionChangedException();
        }
        tokenVersion++; // CookieManager has completed secure persistence.
        return response;
      } on DioException catch (error) {
        if (_currentEpoch(started) && !blocked) {
          if (error.response?.statusCode == 401 &&
              error.error is! SessionStorageException) {
            await expire(started);
          } else {
            onRecovery?.call();
          }
        }
        rethrow;
      } finally {
        if (identical(_pendingRefresh, pending)) {
          _pendingRefresh = null;
          _refreshCancel = null;
        }
      }
    })();
    _pendingRefresh = pending;
    return pending;
  }

  Future<void> waitRefresh(CancelToken? cancel) async {
    final future = refresh();
    if (cancel == null) {
      await future;
      return;
    }
    checkCancelled(cancel);
    await Future.any([
      future,
      cancel.whenCancel.then<Response<dynamic>>((error) => throw error)
    ]);
    checkCancelled(cancel);
  }

  void dispose() {
    _disposed = true;
    _invalidationGeneration++;
    epoch++;
    _refreshCancel?.cancel();
  }
}

/// CookieManager hook with epoch/version validation INSIDE the jar lock.
final class EpochCookieManager extends CookieManager {
  EpochCookieManager(this.session) : super(CookieJar());
  final SessionCoordinator session;

  @override
  Future<String> loadCookies(RequestOptions options) async {
    try {
      return await session.cookies.access((jar) async {
        if (!session.current(options)) throw const SessionChangedException();
        return CookieManager.getCookies(await jar.loadForRequest(options.uri));
      });
    } on SessionStorageException {
      final expected = options.extra[sessionEpochKey];
      if (expected is int) session.reportRecovery(expected);
      rethrow;
    }
  }

  @override
  Future<void> saveCookies(Response response) async {
    // Error/redirect cookies never replace a valid session. Refresh401 clears explicitly.
    if ((response.statusCode ?? 0) < 200 || (response.statusCode ?? 0) >= 300) {
      return;
    }
    try {
      await session.cookies.access((jar) async {
        if (!session.canPersist(response.requestOptions)) return;
        await CookieManager(jar).saveCookies(response);
      }, canWrite: () => session.canPersist(response.requestOptions));
    } on SessionStorageException {
      final expected = response.requestOptions.extra[sessionEpochKey];
      if (expected is int) session.reportRecovery(expected);
      rethrow;
    }
  }
}

final class AuthInterceptor extends Interceptor {
  AuthInterceptor(this.session, this.dio);
  final SessionCoordinator session;
  final Dio dio;

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (!session.current(response.requestOptions)) {
      handler.reject(
          DioException(
              requestOptions: response.requestOptions,
              error: const SessionChangedException()),
          true);
    } else {
      handler.next(response);
    }
  }

  bool _replayable(Object? data) {
    if (data == null || data is String || data is num || data is bool) {
      return true;
    }
    if (data is Map) {
      return data.keys.every((key) => key is String) &&
          data.values.every(_replayable);
    }
    if (data is List) return data.every(_replayable);
    return false; // Streams, FormData and arbitrary mutable encoders need user action.
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final error = err;
    final request = error.requestOptions;
    if (request.extra.containsKey(sessionEpochKey) &&
        !session.current(request)) {
      handler.next(error.copyWith(error: const SessionChangedException()));
      return;
    }
    if (error.response?.statusCode != 401 ||
        request.extra[noAuthReplayKey] == true ||
        isAuthPath(request.uri.path) ||
        !session.current(request) ||
        session.blocked ||
        mapDioException(error) is SessionStorageException) {
      handler.next(error);
      return;
    }
    try {
      checkCancelled(request.cancelToken);
      if (request.extra[retriedKey] == true) {
        await session.expire(request.extra[sessionEpochKey] as int);
        handler.next(error);
        return;
      }
      if (!_replayable(request.data)) throw const RequestReplayException();
      if (request.extra[tokenVersionKey] == session.tokenVersion) {
        await session.waitRefresh(request.cancelToken);
      }
      checkCancelled(request.cancelToken);
      if (!session.current(request) || session.blocked) {
        throw const SessionChangedException();
      }
      final retry = request.copyWith(
          headers: Map<String, dynamic>.from(request.headers)
            ..removeWhere((key, _) => key.toLowerCase() == 'cookie'),
          extra: {...request.extra, retriedKey: true});
      handler.resolve(await dio.fetch<dynamic>(retry));
    } on DioException catch (failure) {
      handler.next(failure);
    } catch (failure) {
      handler.next(error.copyWith(error: failure));
    }
  }
}

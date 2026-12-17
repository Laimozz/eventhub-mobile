import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/env_config.dart';
import '../errors/exceptions.dart';
import '../storage/cookie_storage.dart';
import 'api_endpoints.dart';
import 'auth_interceptor.dart';
import 'csrf_interceptor.dart';
import 'error_interceptor.dart';
import 'lossless_money_json.dart';

final sessionExpiredEventProvider = StateProvider<int>((ref) => 0);
final sessionInvalidatedEventProvider = StateProvider<int>((ref) => 0);
final sessionRecoveryEventProvider = StateProvider<int>((ref) => 0);
final apiClientProvider = Provider<ApiClient>((ref) {
  final client = ApiClient(
      baseUrl: EnvConfig.apiBaseUrl,
      onSessionExpired: () =>
          ref.read(sessionExpiredEventProvider.notifier).state++,
      onSessionInvalidated: () =>
          ref.read(sessionInvalidatedEventProvider.notifier).state++,
      onSessionRecovery: () =>
          ref.read(sessionRecoveryEventProvider.notifier).state++);
  ref.onDispose(client.close);
  return client;
});

/// All auth calls go through request() to serialize account transitions.
final class ApiClient {
  ApiClient(
      {required String baseUrl,
      CookieJar? cookieJar,
      SecureCookieBackend secureStorage = const PlatformCookieBackend(),
      String environment =
          const String.fromEnvironment('APP_ENV', defaultValue: 'development'),
      HttpClientAdapter? adapter,
      HttpClientAdapter? refreshAdapter,
      bool enableSession = true,
      void Function(String)? log,
      void Function()? onSessionExpired,
      void Function()? onSessionInvalidated,
      void Function()? onSessionRecovery}) {
    final origin = _origin(baseUrl);
    CookieJar createJar() => SecurePersistCookieJar(
        storage: SecureCookieStorage(
            origin: origin, environment: environment, backend: secureStorage));
    final jar = cookieJar ?? createJar();
    Dio create(HttpClientAdapter? transport) {
      final client = Dio(BaseOptions(
          baseUrl: origin,
          connectTimeout: const Duration(seconds: 15),
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          followRedirects: false,
          headers: {'Accept': 'application/json'}));
      if (transport != null) client.httpClientAdapter = transport;
      client.transformer = _ApiTransformer();
      return client;
    }

    dio = create(adapter);
    _refreshDio = create(refreshAdapter);
    if (enableSession) {
      session = SessionCoordinator(
          cookies: SessionCookieStore(jar,
              reopen: cookieJar == null ? createJar : null),
          origin: Uri.parse(origin),
          refreshDio: _refreshDio,
          onExpired: onSessionExpired,
          onInvalidated: onSessionInvalidated,
          onRecovery: onSessionRecovery);
    }
    void configure(Dio client, {required bool refreshing}) {
      client.interceptors
          .add(InterceptorsWrapper(onRequest: (options, handler) {
        final uri = Uri.tryParse(options.path);
        if (uri == null ||
            uri.hasScheme ||
            uri.hasAuthority ||
            uri.hasFragment ||
            !uri.path.startsWith('/api/') ||
            uri.pathSegments.any((s) => s == '..' || s == '.') ||
            options.uri.origin != origin) {
          handler.reject(
              DioException(
                  requestOptions: options,
                  error: const FormatException(
                      'Expected a same-origin /api/ endpoint')),
              true);
          return;
        }
        try {
          session?.prepare(options);
          handler.next(options);
        } catch (error) {
          handler.reject(
              DioException(requestOptions: options, error: error), true);
        }
      }));
      client.interceptors.add(CsrfInterceptor());
      client.interceptors.add(
          session == null ? CookieManager(jar) : EpochCookieManager(session!));
      if (!refreshing && session != null) {
        client.interceptors.add(AuthInterceptor(session!, client));
      }
      client.interceptors.add(ErrorInterceptor());
      if (log != null) {
        client.interceptors
            .add(InterceptorsWrapper(onResponse: (response, handler) {
          log('HTTP response ${response.statusCode}');
          handler.next(response);
        }, onError: (error, handler) {
          log('HTTP failure ${error.response?.statusCode.toString() ?? 'transport'}');
          handler.next(error);
        }));
      }
    }

    configure(dio, refreshing: false);
    configure(_refreshDio, refreshing: true);
  }

  late final Dio dio;
  late final Dio _refreshDio;
  SessionCoordinator? session;

  Future<Response<T>> request<T>(String path,
      {String method = 'GET',
      Object? data,
      Map<String, dynamic>? queryParameters,
      Map<String, dynamic>? headers,
      bool retryOnUnauthorized = true,
      ResponseType? responseType,
      Duration? receiveTimeout,
      CancelToken? cancelToken}) async {
    Future<Response<dynamic>> send([int? epoch]) => dio.request<dynamic>(path,
        data: data,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        options: Options(
            method: method,
            headers: headers,
            responseType: responseType,
            receiveTimeout: receiveTimeout,
            extra: {
              if (!retryOnUnauthorized) noAuthReplayKey: true,
              if (epoch != null) ...{
                managedAuthKey: true,
                sessionEpochKey: epoch
              },
            }));
    try {
      final uri = Uri.tryParse(path);
      if (uri == null ||
          uri.hasScheme ||
          uri.hasAuthority ||
          uri.hasFragment ||
          !uri.path.startsWith('/api/') ||
          uri.pathSegments.any((s) => s == '..' || s == '.')) {
        throw const NetworkException(
            NetworkFailureKind.invalidResponse, 'Đường dẫn API không hợp lệ');
      }
      Response<dynamic> response;
      final authPath = normalizedAuthPath(Uri.parse(path).path);
      final coordinator = session;
      if (coordinator != null && method.toUpperCase() == 'POST') {
        if (authPath == ApiEndpoints.login) {
          response = await coordinator.login(send);
        } else if (authPath == ApiEndpoints.logout) {
          response = await coordinator.logout(send);
        } else if (authPath == ApiEndpoints.refresh) {
          checkCancelled(cancelToken);
          final pending = coordinator.refresh();
          response = cancelToken == null
              ? await pending
              : await Future.any([
                  pending,
                  cancelToken.whenCancel
                      .then<Response<dynamic>>((error) => throw error)
                ]);
        } else {
          response = await send();
        }
      } else {
        response = await send();
      }
      // A session may end after Dio/coordinator completion but before this
      // continuation runs. Logout is cleanup, never an authentication result.
      if (coordinator != null && authPath != ApiEndpoints.logout) {
        final public = method.toUpperCase() == 'GET' &&
            (uri.path.startsWith('/api/public/') ||
                uri.path == '/api/categories');
        if (!coordinator.current(response.requestOptions) ||
            (coordinator.blocked &&
                !public &&
                authPath != ApiEndpoints.register)) {
          throw const SessionChangedException();
        }
      }
      return Response<T>(
          data: response.data as T?,
          headers: response.headers,
          requestOptions: response.requestOptions,
          statusCode: response.statusCode,
          statusMessage: response.statusMessage,
          isRedirect: response.isRedirect,
          redirects: response.redirects,
          extra: response.extra);
    } on DioException catch (error) {
      throw mapDioException(error);
    }
  }

  void close() {
    session?.dispose();
    dio.close(force: true);
    _refreshDio.close(force: true);
  }

  Future<void> recoverSessionStorage() async {
    final coordinator = session;
    if (coordinator != null) {
      await coordinator.cookies
          .recover(coordinator.origin.resolve(ApiEndpoints.refresh));
    }
  }

  static String _origin(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw ArgumentError(
          'API base URL must be an HTTP(S) origin without credentials or /api');
    }
    return uri.origin;
  }
}

final class _ApiTransformer extends SyncTransformer {
  _ApiTransformer()
      : super(
            jsonDecodeCallback: decodeLosslessJson,
            jsonEncodeCallback: encodeLosslessJson);

  @override
  Future<dynamic> transformResponse(
      RequestOptions options, ResponseBody responseBody) async {
    if (responseBody.statusCode < 200 || responseBody.statusCode >= 300) {
      // Preserve HTTP status even when a proxy labels HTML as application/json.
      final body = await super.transformResponse(
          options.copyWith(responseType: ResponseType.plain), responseBody);
      if (body is String) {
        try {
          return decodeLosslessJson(body);
        } on FormatException {
          return null;
        }
      }
      return body;
    }
    return super.transformResponse(options, responseBody);
  }
}

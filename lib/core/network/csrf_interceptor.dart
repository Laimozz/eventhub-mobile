import 'package:dio/dio.dart';

final class CsrfInterceptor extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (const {'POST', 'PUT', 'PATCH', 'DELETE'}
        .contains(options.method.toUpperCase())) {
      options.headers
          .removeWhere((key, _) => key.toLowerCase() == 'x-csrf-protection');
      options.headers['X-CSRF-Protection'] = '1';
    }
    handler.next(options);
  }
}

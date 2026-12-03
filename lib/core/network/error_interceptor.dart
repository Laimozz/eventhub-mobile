import 'dart:io';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import '../errors/exceptions.dart';
import 'lossless_money_json.dart';

AppException mapDioException(DioException error) {
  Object? cause = error.error;
  if (cause is CookieManagerLoadException) cause = cause.error;
  if (cause is CookieManagerSaveException) cause = cause.error;
  if (cause is AppException) return cause;
  final status = error.response?.statusCode;
  if (status != null && (status < 200 || status >= 300)) {
    Object? body = error.response?.data;
    if (body is String) {
      try {
        body = decodeLosslessJson(body);
      } on FormatException {
        body = null;
      }
    }
    final map = body is Map ? body : const {};
    String? field(String key) => map[key] is String ? map[key] as String : null;
    final errors = <String, String>{};
    if (map['errors'] is Map) {
      for (final entry in (map['errors'] as Map).entries) {
        if (entry.key is String && entry.value is String) {
          errors[entry.key as String] = entry.value as String;
        }
      }
    }
    return ServerException(
        status: status,
        envelopeStatus: map['status'] is int ? map['status'] as int : null,
        code: field('code'),
        message: field('message') ??
            (status >= 500
                ? 'Máy chủ gặp sự cố'
                : 'Không thể thực hiện yêu cầu'),
        errors: errors,
        path: field('path'),
        timestamp: field('timestamp'));
  }
  final kind = switch (error.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout =>
      NetworkFailureKind.timeout,
    DioExceptionType.connectionError => NetworkFailureKind.offline,
    DioExceptionType.cancel => NetworkFailureKind.cancelled,
    DioExceptionType.badCertificate => NetworkFailureKind.certificate,
    _ when error.error is SocketException => NetworkFailureKind.offline,
    _ when error.error is FormatException => NetworkFailureKind.invalidResponse,
    _ => NetworkFailureKind.unknown,
  };
  return NetworkException(
      kind,
      switch (kind) {
        NetworkFailureKind.offline => 'Không thể kết nối mạng',
        NetworkFailureKind.timeout =>
          'Yêu cầu hết thời gian chờ; kết quả chưa xác định',
        NetworkFailureKind.cancelled => 'Đã hủy yêu cầu',
        NetworkFailureKind.certificate => 'Không thể xác minh kết nối an toàn',
        NetworkFailureKind.invalidResponse => 'Phản hồi máy chủ không hợp lệ',
        NetworkFailureKind.unknown => 'Không thể thực hiện yêu cầu',
      });
}

final class ErrorInterceptor extends Interceptor {
  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    handler.next(err.copyWith(
        error: mapDioException(err), message: 'API request failed'));
  }
}

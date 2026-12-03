sealed class AppException implements Exception {
  const AppException(this.message);
  final String message;
  // Deliberately exclude server messages, payloads and URLs from diagnostics.
  @override
  String toString() => runtimeType.toString();
}

final class SessionStorageException extends AppException {
  const SessionStorageException()
      : super('Không thể truy cập phiên an toàn. Vui lòng thử lại.');
}

final class SessionChangedException extends AppException {
  const SessionChangedException()
      : super('Phiên đã thay đổi. Vui lòng thực hiện lại.');
}

final class RequestReplayException extends AppException {
  const RequestReplayException()
      : super('Không thể gửi lại dữ liệu này tự động. Vui lòng thực hiện lại.');
}

final class ServerException extends AppException {
  ServerException(
      {required this.status,
      required String message,
      this.code,
      this.path,
      this.timestamp,
      this.envelopeStatus,
      Map<String, String> errors = const {}})
      : errors = Map.unmodifiable(errors),
        super(message);

  /// Actual HTTP status drives behavior, even if a malformed envelope disagrees.
  final int status;
  final int? envelopeStatus;
  final String? code;
  final String? path;
  final String? timestamp;
  final Map<String, String> errors;
}

enum NetworkFailureKind {
  offline,
  timeout,
  cancelled,
  certificate,
  invalidResponse,
  unknown
}

final class NetworkException extends AppException {
  const NetworkException(this.kind, String message) : super(message);
  final NetworkFailureKind kind;
}

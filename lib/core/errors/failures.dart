import 'exceptions.dart';

/// Presentation-safe error model; preserves the typed cause for field errors.
final class Failure {
  const Failure(this.cause);
  final AppException cause;
  String get message => cause.message;
  int? get status =>
      cause is ServerException ? (cause as ServerException).status : null;
  String? get code =>
      cause is ServerException ? (cause as ServerException).code : null;
  Map<String, String> get fieldErrors =>
      cause is ServerException ? (cause as ServerException).errors : const {};
  bool get isCancelled =>
      cause is NetworkException &&
      (cause as NetworkException).kind == NetworkFailureKind.cancelled;
}

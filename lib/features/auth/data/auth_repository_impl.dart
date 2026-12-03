import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/errors/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/auth_interceptor.dart';
import '../../../core/network/api_endpoints.dart';
import 'package:dio/dio.dart';
import '../domain/models/user.dart';
import '../domain/models/user_role.dart';
import '../domain/repositories/auth_repository.dart';
import 'auth_api_service.dart';

final authRepositoryProvider = Provider<AuthRepository>(
    (ref) => AuthRepositoryImpl(AuthApiService(ref.watch(apiClientProvider))));

class AuthRepositoryImpl implements AuthRepository {
  const AuthRepositoryImpl(this.api);
  final AuthApiService api;
  @override
  Future<LoginResult?> restore({bool retryStorage = false}) async {
    final session = api.client.session;
    if (session == null || session.blocked) {
      throw const SessionChangedException();
    }
    final source =
        RequestOptions(path: '', extra: {sessionEpochKey: session.epoch});
    void check() {
      if (!session.current(source) || session.blocked) {
        throw const SessionChangedException();
      }
    }

    if (retryStorage) await api.client.recoverSessionStorage();
    check();
    final cookies = await session.cookies.access((jar) =>
        jar.loadForRequest(session.origin.resolve(ApiEndpoints.refresh)));
    check();
    final hasRefresh =
        cookies.any((c) => c.name == 'refresh_token' && c.value.isNotEmpty);
    final hasAccess =
        cookies.any((c) => c.name == 'access_token' && c.value.isNotEmpty);
    if (!hasRefresh && !hasAccess) return null;
    // Prefer the approved startup rotation path. Access-only sessions can still
    // be verified by the existing user endpoint; its401 uses bounded refresh.
    final response = await api.client.request<dynamic>(
        hasRefresh ? ApiEndpoints.refresh : '/api/users/me',
        method: hasRefresh ? 'POST' : 'GET');
    check();
    return _identity(response);
  }

  @override
  Future<void> logout() async {
    final response =
        await api.client.request<dynamic>(ApiEndpoints.logout, method: 'POST');
    if (response.statusCode != 204) {
      throw const NetworkException(
          NetworkFailureKind.invalidResponse, 'Invalid logout acknowledgement');
    }
  }

  LoginResult _identity(Response<dynamic> response) {
    try {
      if (response.statusCode != 200 ||
          response.requestOptions.extra[sessionEpochKey] is! int) {
        throw const FormatException();
      }
      return LoginResult(User.fromJson(response.data),
          response.requestOptions.extra[sessionEpochKey] as int);
    } on FormatException {
      throw const NetworkException(NetworkFailureKind.invalidResponse,
          'Phản hồi xác thực không hợp lệ. Vui lòng thử lại.');
    }
  }

  @override
  Future<LoginResult> login(
      {required String email, required String password}) async {
    final response = await api.login(email, password);
    return _identity(response);
  }

  @override
  Future<void> register(
      {required String email,
      required String password,
      required String fullName,
      required UserRole role,
      String? phone}) async {
    if (role != UserRole.customer && role != UserRole.organizer) {
      throw ArgumentError('Unsupported registration role');
    }
    final response = await api.register({
      'email': email.trim().toLowerCase(),
      'password': password,
      'fullName': fullName.trim(),
      'role': role.name.toUpperCase(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim()
    });
    // Registration is a text acknowledgement, never an authenticated identity.
    if (response.statusCode != 201 || response.data is! String) {
      throw const NetworkException(NetworkFailureKind.invalidResponse,
          'Phản hồi đăng ký không hợp lệ. Vui lòng thử lại.');
    }
  }
}

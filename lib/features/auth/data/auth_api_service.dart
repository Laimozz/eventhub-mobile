import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';

class AuthApiService {
  const AuthApiService(this.client);
  final ApiClient client;
  Future<Response<dynamic>> login(String email, String password) =>
      client.request<dynamic>(ApiEndpoints.login,
          method: 'POST',
          data: {'email': email.trim().toLowerCase(), 'password': password});
  Future<Response<dynamic>> register(Map<String, dynamic> payload) =>
      client.request<dynamic>(ApiEndpoints.register,
          method: 'POST',
          data: payload,
          // Prefer Spring's plain-text acknowledgement, retaining JSON errors.
          headers: {'Accept': 'text/plain, application/json;q=0.9'});
}

import 'package:dio/dio.dart';
import '../../../../core/network/api_client.dart';

class AdminUsersApiService {
  const AdminUsersApiService(this.client);
  final ApiClient client;
  static const base = '/api/admin/users';
  Future<Response<Object?>> list(
          String keyword, String? role, int page, CancelToken? token) =>
      client.request<Object?>(base,
          queryParameters: {
            'keyword': keyword,
            if (role != null) 'role': role,
            'page': page,
            'pageSize': 20
          },
          cancelToken: token);
  Future<Response<Object?>> create(
          Map<String, String> data, CancelToken? token) =>
      client.request<Object?>(base,
          method: 'POST',
          data: data,
          cancelToken: token,
          retryOnUnauthorized: false);
  Future<Response<Object?>> status(int id, String status, CancelToken? token) =>
      client.request<Object?>('$base/$id/status',
          method: 'PATCH',
          data: {'status': status},
          cancelToken: token,
          retryOnUnauthorized: false);
}

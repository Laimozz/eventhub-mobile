import 'package:dio/dio.dart';
import '../../../../core/network/api_client.dart';

class AdminCategoriesApiService {
  const AdminCategoriesApiService(this.client);
  final ApiClient client;
  static const base = '/api/admin/event-categories';
  Future<Response<Object?>> list(int page, CancelToken? token) =>
      client.request<Object?>(base,
          queryParameters: {'page': page, 'pageSize': 20}, cancelToken: token);
  Future<Response<Object?>> save(
          Map<String, String> body, int? id, CancelToken? token) =>
      client.request<Object?>(id == null ? base : '$base/$id',
          method: id == null ? 'POST' : 'PUT',
          data: body,
          cancelToken: token,
          retryOnUnauthorized: false);
  Future<Response<Object?>> delete(int id, CancelToken? token) =>
      client.request<Object?>('$base/$id',
          method: 'DELETE', cancelToken: token, retryOnUnauthorized: false);
}

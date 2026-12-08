import 'package:dio/dio.dart';
import '../../../../core/network/api_client.dart';

class AdminEventsApiService {
  const AdminEventsApiService(this.client);
  final ApiClient client;
  static const base = '/api/admin/events';
  Future<Response<Object?>> pending(int page, CancelToken? token) =>
      client.request<Object?>('$base/pending',
          queryParameters: {'page': page, 'pageSize': 20}, cancelToken: token);
  Future<Response<Object?>> detail(int id, CancelToken? token) =>
      client.request<Object?>('$base/pending/$id', cancelToken: token);
  Future<Response<Object?>> decide(
          int id, Map<String, Object> body, CancelToken? token) =>
      client.request<Object?>(
          '$base/$id/${body.containsKey('reason') ? 'reject' : 'approve'}',
          method: 'POST',
          data: body,
          cancelToken: token,
          retryOnUnauthorized: false);
}

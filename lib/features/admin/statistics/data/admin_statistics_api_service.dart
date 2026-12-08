import 'package:dio/dio.dart';
import '../../../../core/network/api_client.dart';

class AdminStatisticsApiService {
  const AdminStatisticsApiService(this.client);
  final ApiClient client;
  static const base = '/api/admin/statistics';
  Future<Response<Object?>> overview(CancelToken? token) =>
      client.request<Object?>(base, cancelToken: token);
  Future<Response<Object?>> monthly(int months, CancelToken? token) =>
      client.request<Object?>('$base/monthly',
          queryParameters: {'months': months}, cancelToken: token);
  Future<Response<Object?>> statuses(CancelToken? token) =>
      client.request<Object?>('$base/status-breakdown', cancelToken: token);
  Future<Response<Object?>> categories(CancelToken? token) =>
      client.request<Object?>('$base/category-breakdown', cancelToken: token);
}

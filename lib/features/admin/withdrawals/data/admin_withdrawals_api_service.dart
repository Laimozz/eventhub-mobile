import '../../../../core/network/api_client.dart';
import 'package:dio/dio.dart';

class AdminWithdrawalsApiService {
  const AdminWithdrawalsApiService(this.client);
  final ApiClient client;
  static const path = '/api/admin/withdrawal-requests';
  Future<Response<Object?>> list(int page, String? status) =>
      client.request<Object?>(path, queryParameters: {
        'page': page,
        'pageSize': 20,
        if (status != null) 'status': status
      });
  Future<Response<Object?>> detail(int id) =>
      client.request<Object?>('$path/$id');
  Future<Response<Object?>> decide(int id, bool approve, String value) =>
      client.request<Object?>('$path/$id/${approve ? 'approve' : 'reject'}',
          method: 'POST',
          retryOnUnauthorized: false,
          data: {approve ? 'transactionCode' : 'reason': value});
}

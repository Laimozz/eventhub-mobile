import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../domain/models/staff_assigned_event.dart';
import '../domain/models/staff_event_detail.dart';
import '../../../core/utils/qr_payload_parser.dart';

class StaffApiService {
  const StaffApiService(this.client);
  final ApiClient client;
  Future<Object?> lookup(int id, String resource, Map<String, dynamic> query,
      CancelToken? token) async {
    validateStaffEventId(id);
    final r = await client.request<Object?>('/api/staff/events/$id/$resource',
        queryParameters: query, cancelToken: token);
    if (r.statusCode != 200) {
      throw const FormatException('Unexpected lookup response');
    }
    return r.data;
  }

  Future<Map<String, dynamic>> checkIn(
      int id, String code, CancelToken? token) async {
    validateStaffEventId(id);
    final kind = QrPayloadParser.classify(code);
    if (kind == QrPayloadKind.invalid) {
      throw const FormatException('Unsupported QR');
    }
    final response = await client.request<Object?>(
        '/api/staff/events/$id/check-in',
        method: 'POST',
        data: {kind == QrPayloadKind.qrToken ? 'qrToken' : 'ticketCode': code},
        retryOnUnauthorized: false,
        cancelToken: token);
    if (response.statusCode != 200 || response.data is! Map<String, dynamic>) {
      throw const FormatException('Invalid check-in response');
    }
    return response.data! as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> eventDetail(int id, CancelToken? token) =>
      _object(id, '', token);
  Future<Map<String, dynamic>> ticketStats(int id, CancelToken? token) =>
      _object(id, '/stats', token);
  Future<Map<String, dynamic>> _object(
      int id, String suffix, CancelToken? token) async {
    validateStaffEventId(id);
    final response = await client
        .request<Object?>('/api/staff/events/$id$suffix', cancelToken: token);
    if (response.statusCode != 200 || response.data is! Map<String, dynamic>) {
      throw const FormatException('Invalid staff response');
    }
    return response.data! as Map<String, dynamic>;
  }

  Future<Object?> assignedEvents(
      StaffEventFilter filter, CancelToken? cancelToken) async {
    final response = await client.request<Object?>('/api/staff/events',
        queryParameters: filter.query, cancelToken: cancelToken);
    if (response.statusCode != 200) {
      throw const FormatException('Unexpected staff response');
    }
    return response.data;
  }
}

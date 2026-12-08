import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../domain/admin_events_repository.dart';
import '../domain/models/admin_event_review.dart';
import 'admin_events_api_service.dart';

final adminEventsRepositoryProvider = Provider<AdminEventsRepository>((ref) =>
    AdminEventsRepositoryImpl(
        AdminEventsApiService(ref.watch(apiClientProvider))));

class AdminEventsRepositoryImpl implements AdminEventsRepository {
  const AdminEventsRepositoryImpl(this.api);
  final AdminEventsApiService api;
  Map<String, dynamic> _body(Response<Object?> r) {
    if (r.statusCode != 200) {
      throw const FormatException('Unconfirmed review response');
    }
    return reviewObject(r.data);
  }

  void _id(int id) {
    if (id < 1 || id > 2147483647) {
      throw const FormatException('Invalid event ID');
    }
  }

  @override
  Future<AdminPendingPage> pending(int page, {CancelToken? cancelToken}) async {
    if (page < 0) throw const FormatException('Invalid page');
    final result =
        AdminPendingPage.fromJson(_body(await api.pending(page, cancelToken)));
    if (result.page != page || result.pageSize != 20) {
      throw const FormatException('Mismatched page');
    }
    return result;
  }

  @override
  Future<AdminReviewDetail> detail(int id, {CancelToken? cancelToken}) async {
    _id(id);
    final result =
        AdminReviewDetail.fromJson(_body(await api.detail(id, cancelToken)));
    if (result.id != id) throw const FormatException('Mismatched review');
    return result;
  }

  @override
  Future<AdminReviewResult> decide(int id, ReviewVersion version,
      {String? reason, CancelToken? cancelToken}) async {
    _id(id);
    if (reason != null && rejectionError(reason) != null) {
      throw const FormatException('Invalid reason');
    }
    final result = AdminReviewResult.fromJson(_body(await api.decide(
        id,
        {'version': version.wire, if (reason != null) 'reason': reason.trim()},
        cancelToken)));
    if (result.eventId != id ||
        result.status != (reason == null ? 'APPROVED' : 'REJECTED') ||
        result.version.value <= version.value ||
        result.reason != reason?.trim()) {
      throw const FormatException('Mismatched decision acknowledgement');
    }
    return result;
  }
}

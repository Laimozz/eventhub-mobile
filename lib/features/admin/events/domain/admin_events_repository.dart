import 'package:dio/dio.dart';
import 'models/admin_event_review.dart';

abstract interface class AdminEventsRepository {
  Future<AdminPendingPage> pending(int page, {CancelToken? cancelToken});
  Future<AdminReviewDetail> detail(int id, {CancelToken? cancelToken});
  Future<AdminReviewResult> decide(int id, ReviewVersion version,
      {String? reason, CancelToken? cancelToken});
}

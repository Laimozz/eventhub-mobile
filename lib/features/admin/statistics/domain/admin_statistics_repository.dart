import 'package:dio/dio.dart';
import 'models/admin_statistics.dart';

abstract interface class AdminStatisticsRepository {
  Future<AdminOverview> overview({CancelToken? cancelToken});
  Future<List<AdminMonthlyStatistic>> monthly(int months,
      {CancelToken? cancelToken});
  Future<List<AdminStatusStatistic>> statuses({CancelToken? cancelToken});
  Future<List<AdminCategoryStatistic>> categories({CancelToken? cancelToken});
}

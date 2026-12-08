import 'package:dio/dio.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/features/admin/statistics/domain/admin_statistics_repository.dart';
import 'package:eventhub_mobile/features/admin/statistics/domain/models/admin_statistics.dart';

// Source-derived deterministic fixtures, never live business evidence.
const overviewJson = '''{"totalEvents":12,"totalUsers":4,"totalTicketsSold":0,
"pendingBalance":0.00,"availableBalance":9007199254740993.01,
"withdrawalPendingBalance":10.00,"totalWithdrawn":20.00,
"grossRevenue":0.01,"netRevenue":0.00,"revenueUnavailableReason":null,
"totalRefunded":0.00}''';
const monthlyJson = '''[{"monthKey":"2026-11","monthLabel":"T11/26",
"totalTransactions":1,"grossRevenue":0.01,"netRevenue":0.0005,
"formattedGrossRevenue":"0 đ","formattedNetRevenue":"0 đ"}]''';
const statusesJson = '''[{"status":"APPROVED","statusLabel":"Đã duyệt",
"totalEvents":9,"percentage":75.0},{"status":"FUTURE_STATUS",
"statusLabel":"Trạng thái mới","totalEvents":3,"percentage":25.0}]''';
const categoriesJson = '''[{"categoryId":1,"categoryName":"Âm nhạc",
"totalEvents":12,"totalOrders":0,"grossRevenue":0.00,
"formattedGrossRevenue":"0 đ"}]''';
AdminOverview overviewFixture() =>
    AdminOverview.fromJson(statisticsObject(decodeLosslessJson(overviewJson)));
List<T> fixtureList<T>(String text, T Function(Map<String, dynamic>) parse) =>
    (decodeLosslessJson(text) as List)
        .map((e) => parse(statisticsObject(e)))
        .toList();

class FakeAdminStatistics implements AdminStatisticsRepository {
  final calls = <String>[];
  final tokens = <CancelToken?>[];
  Future<AdminOverview> Function()? onOverview;
  Future<List<AdminMonthlyStatistic>> Function(int)? onMonthly;
  Future<List<AdminStatusStatistic>> Function()? onStatuses;
  Future<List<AdminCategoryStatistic>> Function()? onCategories;
  void record(String key, CancelToken? token) {
    calls.add(key);
    tokens.add(token);
  }

  @override
  Future<AdminOverview> overview({CancelToken? cancelToken}) async {
    record('overview', cancelToken);
    return onOverview == null ? overviewFixture() : onOverview!();
  }

  @override
  Future<List<AdminMonthlyStatistic>> monthly(int months,
      {CancelToken? cancelToken}) async {
    record('monthly/$months', cancelToken);
    return onMonthly == null
        ? fixtureList(monthlyJson, AdminMonthlyStatistic.fromJson)
        : onMonthly!(months);
  }

  @override
  Future<List<AdminStatusStatistic>> statuses(
      {CancelToken? cancelToken}) async {
    record('statuses', cancelToken);
    return onStatuses == null
        ? fixtureList(statusesJson, AdminStatusStatistic.fromJson)
        : onStatuses!();
  }

  @override
  Future<List<AdminCategoryStatistic>> categories(
      {CancelToken? cancelToken}) async {
    record('categories', cancelToken);
    return onCategories == null
        ? fixtureList(categoriesJson, AdminCategoryStatistic.fromJson)
        : onCategories!();
  }
}

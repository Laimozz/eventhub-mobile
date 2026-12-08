import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../domain/admin_statistics_repository.dart';
import '../domain/models/admin_statistics.dart';
import 'admin_statistics_api_service.dart';

final adminStatisticsRepositoryProvider = Provider<AdminStatisticsRepository>(
    (ref) => AdminStatisticsRepositoryImpl(
        AdminStatisticsApiService(ref.watch(apiClientProvider))));

class AdminStatisticsRepositoryImpl implements AdminStatisticsRepository {
  const AdminStatisticsRepositoryImpl(this.api);
  final AdminStatisticsApiService api;
  Object? _body(Response<Object?> response) {
    if (response.statusCode != 200) {
      throw const FormatException('Unconfirmed statistics response');
    }
    return response.data;
  }

  List<T> _list<T>(
      Response<Object?> response, T Function(Map<String, dynamic>) parse) {
    final body = _body(response);
    if (body is! List) throw const FormatException('Expected statistics list');
    return List.unmodifiable(body.map((e) => parse(statisticsObject(e))));
  }

  @override
  Future<AdminOverview> overview({CancelToken? cancelToken}) async =>
      AdminOverview.fromJson(
          statisticsObject(_body(await api.overview(cancelToken))));
  @override
  Future<List<AdminMonthlyStatistic>> monthly(int months,
          {CancelToken? cancelToken}) async =>
      _list(await api.monthly(months, cancelToken),
          AdminMonthlyStatistic.fromJson);
  @override
  Future<List<AdminStatusStatistic>> statuses(
          {CancelToken? cancelToken}) async =>
      _list(await api.statuses(cancelToken), AdminStatusStatistic.fromJson);
  @override
  Future<List<AdminCategoryStatistic>> categories(
          {CancelToken? cancelToken}) async =>
      _list(await api.categories(cancelToken), AdminCategoryStatistic.fromJson);
}

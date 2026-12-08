import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/utils/money.dart';
import 'package:eventhub_mobile/features/admin/statistics/data/admin_statistics_api_service.dart';
import 'package:eventhub_mobile/features/admin/statistics/data/admin_statistics_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/statistics/domain/models/admin_statistics.dart';
import 'package:eventhub_mobile/features/admin/statistics/domain/models/statistic_decimal.dart';
import '../../../support/admin_statistics_fixtures.dart';
import '../../core/auth_interceptor_test.dart' show makeClient, seed;
import '../../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  test('four simultaneous 401 reads share one refresh and replay GET only',
      () async {
    var refreshed = false;
    final adapter = FakeAdapter((r) async => !refreshed
        ? response('{"message":"expired"}', 401)
        : response(
            r.path == '/api/admin/statistics' ? overviewJson : '[]', 200));
    final refresh = FakeAdapter((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      refreshed = true;
      return response('{"id":1}', 200);
    });
    final client = makeClient(adapter, refresh: refresh);
    await seed(client);
    final repo =
        AdminStatisticsRepositoryImpl(AdminStatisticsApiService(client));
    await Future.wait<Object>(
        [repo.overview(), repo.monthly(6), repo.statuses(), repo.categories()]);
    expect(refresh.requests, hasLength(1));
    expect(adapter.requests, hasLength(8));
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });
  test('terminal 401 invalidates session with bounded refresh', () async {
    var expired = 0;
    final adapter = FakeAdapter((_) async => response('{}', 401));
    final refresh = FakeAdapter((_) async => response('{}', 401));
    final client =
        makeClient(adapter, refresh: refresh, expired: () => expired++);
    await seed(client);
    final repo =
        AdminStatisticsRepositoryImpl(AdminStatisticsApiService(client));
    await expectLater(repo.overview(), throwsA(isA<ServerException>()));
    expect(adapter.requests, hasLength(1));
    expect(refresh.requests, hasLength(1));
    expect(expired, 1);
  });
  for (final (input, exact, display) in [
    ('0', '0', '0 ₫'),
    ('0.01', '0.01', '0,01 ₫'),
    ('0.0005', '0.0005', '0,0005 ₫'),
    ('1.2300', '1.2300', '1,2300 ₫'),
    ('5e-4', '0.0005', '0,0005 ₫'),
    ('1.00e3', '1000', '1.000 ₫'),
    ('1.2300e-2', '0.012300', '0,012300 ₫'),
    (
      '9007199254740993.01',
      '9007199254740993.01',
      '9.007.199.254.740.993,01 ₫'
    ),
    ('-1234.0005', '-1234.0005', '-1.234,0005 ₫'),
  ]) {
    test('lossless decimal $input', () {
      final value = StatisticDecimal.fromJson(decodeLosslessJson(input)!);
      expect(value.toDecimalString(), exact);
      expect(value.vnd, display);
    });
  }
  test('rejects rounded double, strings, invalid and unbounded exponent', () {
    for (final value in <Object>[0.0005, '0.0005', true]) {
      expect(() => StatisticDecimal.fromJson(value), throwsFormatException);
    }
    for (final value in [
      'NaN',
      '1e10001',
      '1e9999999999999999999999999',
      '01',
      '1.'
    ]) {
      expect(() => StatisticDecimal.parse(value), throwsFormatException);
    }
    expect(() => Money.parse('0.0005'), throwsFormatException);
    expect(Money.parse('0.01').toDecimalString(), '0.01');
  });
  test('every overview field, large values, no derived revenue reconciliation',
      () {
    final dto = overviewFixture();
    expect(
        [dto.totalEvents, dto.totalUsers, dto.totalTicketsSold]
            .map((v) => '$v'),
        ['12', '4', '0']);
    expect(
        [
          dto.pendingBalance,
          dto.availableBalance,
          dto.withdrawalPendingBalance,
          dto.totalWithdrawn,
          dto.grossRevenue,
          dto.netRevenue,
          dto.totalRefunded
        ].map((v) => v!.toDecimalString()),
        [
          '0.00',
          '9007199254740993.01',
          '10.00',
          '20.00',
          '0.01',
          '0.00',
          '0.00'
        ]);
    expect(dto.revenueUnavailableReason, isNull);
    expect(
        fixtureList(monthlyJson, AdminMonthlyStatistic.fromJson)
            .single
            .netRevenue!
            .toDecimalString(),
        '0.0005');
  });
  test('null and missing amounts stay unavailable; required counts never zero',
      () {
    final json = statisticsObject(decodeLosslessJson(overviewJson))
      ..['netRevenue'] = null
      ..remove('grossRevenue')
      ..['revenueUnavailableReason'] = 'Đang đối soát';
    final dto = AdminOverview.fromJson(json);
    expect(dto.netRevenue, isNull);
    expect(dto.grossRevenue, isNull);
    expect(dto.revenueUnavailableReason, 'Đang đối soát');
    json.remove('totalUsers');
    expect(() => AdminOverview.fromJson(json), throwsFormatException);
  });
  test(
      'monthly calendar labels, missing periods not synthesized, rounded strings ignored',
      () {
    final dto = fixtureList(monthlyJson, AdminMonthlyStatistic.fromJson).single;
    expect(dto.monthKey, '2026-11');
    expect(dto.monthLabel, 'T11/26');
    expect(dto.totalTransactions, BigInt.one);
    expect(dto.grossRevenue!.vnd, '0,01 ₫');
    final json =
        statisticsObject((decodeLosslessJson(monthlyJson) as List).single);
    json['monthKey'] = '2026-13';
    expect(() => AdminMonthlyStatistic.fromJson(json), throwsFormatException);
  });
  test(
      'unknown status and percentages and category counts retain server values',
      () {
    final rows = fixtureList(statusesJson, AdminStatusStatistic.fromJson);
    expect(rows.last.status, 'FUTURE_STATUS');
    expect(rows.last.label, 'Trạng thái mới');
    expect(rows.first.percentage.localized, '75,0');
    final category =
        fixtureList(categoriesJson, AdminCategoryStatistic.fromJson).single;
    expect(category.categoryName, 'Âm nhạc');
    expect(category.categoryId, BigInt.one);
    expect(category.totalEvents, BigInt.from(12));
    expect(category.totalOrders, BigInt.zero);
    expect(category.grossRevenue!.vnd, '0,00 ₫');
  });
  test('counts beyond binary integer precision remain exact', () {
    final json = statisticsObject(decodeLosslessJson(overviewJson.replaceFirst(
        '"totalUsers":4', '"totalUsers":9223372036854775807')));
    expect(AdminOverview.fromJson(json).totalUsers,
        BigInt.parse('9223372036854775807'));
  });
  test(
      'four authenticated GET routes, exact months query and raw response precision',
      () async {
    final adapter = FakeAdapter((r) async => response(
        switch (r.uri.path) {
          '/api/admin/statistics' => overviewJson,
          '/api/admin/statistics/monthly' => monthlyJson,
          '/api/admin/statistics/status-breakdown' => statusesJson,
          '/api/admin/statistics/category-breakdown' => categoriesJson,
          _ => throw StateError('Unexpected route'),
        },
        200));
    final client = makeClient(adapter);
    await seed(client);
    final repo =
        AdminStatisticsRepositoryImpl(AdminStatisticsApiService(client));
    expect((await repo.overview()).totalUsers, BigInt.from(4));
    expect((await repo.monthly(12)).single.netRevenue!.toDecimalString(),
        '0.0005');
    expect(await repo.statuses(), hasLength(2));
    expect(await repo.categories(), hasLength(1));
    expect(adapter.requests, hasLength(4));
    expect(adapter.requests.every((r) => r.method == 'GET' && r.data == null),
        isTrue);
    expect(adapter.requests[1].queryParameters, {'months': 12});
    expect(adapter.requests.first.headers.toString(), contains('access_token'));
  });
  test(
      'empty lists and nonpositive months forwarded to backend default contract',
      () async {
    final adapter = FakeAdapter((_) async => response('[]', 200));
    final repo = AdminStatisticsRepositoryImpl(
        AdminStatisticsApiService(makeClient(adapter)));
    expect(await repo.monthly(0), isEmpty);
    expect(await repo.statuses(), isEmpty);
    expect(await repo.categories(), isEmpty);
    expect(adapter.requests.first.queryParameters, {'months': 0});
  });
  for (final status in [400, 403, 500]) {
    test('HTTP $status not replayed or flattened into empty data', () async {
      final adapter =
          FakeAdapter((_) async => response('{"message":"failure"}', status));
      final refresh = FakeAdapter((_) async => response('', 500));
      final repo = AdminStatisticsRepositoryImpl(
          AdminStatisticsApiService(makeClient(adapter, refresh: refresh)));
      await expectLater(
          repo.overview(),
          throwsA(isA<ServerException>()
              .having((e) => e.status, 'status', status)));
      expect(adapter.requests, hasLength(1));
      expect(refresh.requests, isEmpty);
    });
  }
  test('malformed page envelope never accepted as empty list', () async {
    final repo = AdminStatisticsRepositoryImpl(AdminStatisticsApiService(
        makeClient(FakeAdapter((_) async => response('{"content":[]}', 200)))));
    await expectLater(repo.monthly(6), throwsFormatException);
  });
}

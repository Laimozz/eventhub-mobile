import '../../../../../core/network/lossless_money_json.dart';
import 'statistic_decimal.dart';

Map<String, dynamic> statisticsObject(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Expected statistics object');
  }
  return value;
}

BigInt _count(Object? value) {
  final text = value is int
      ? '$value'
      : value is JsonNumber
          ? value.lexeme
          : '';
  if (!RegExp(r'^\d+$').hasMatch(text)) {
    throw const FormatException('Expected statistics count');
  }
  return BigInt.parse(text);
}

String _text(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('Expected statistics label');
  }
  return value;
}

StatisticDecimal? _amount(Object? value) =>
    value == null ? null : StatisticDecimal.fromJson(value);

class AdminOverview {
  AdminOverview.fromJson(Map<String, dynamic> json)
      : totalEvents = _count(json['totalEvents']),
        totalUsers = _count(json['totalUsers']),
        totalTicketsSold = _count(json['totalTicketsSold']),
        pendingBalance = _amount(json['pendingBalance']),
        availableBalance = _amount(json['availableBalance']),
        withdrawalPendingBalance = _amount(json['withdrawalPendingBalance']),
        totalWithdrawn = _amount(json['totalWithdrawn']),
        grossRevenue = _amount(json['grossRevenue']),
        netRevenue = _amount(json['netRevenue']),
        totalRefunded = _amount(json['totalRefunded']),
        revenueUnavailableReason = json['revenueUnavailableReason'] == null
            ? null
            : _text(json['revenueUnavailableReason']);
  final BigInt totalEvents, totalUsers, totalTicketsSold;
  final StatisticDecimal? pendingBalance,
      availableBalance,
      withdrawalPendingBalance,
      totalWithdrawn,
      grossRevenue,
      netRevenue,
      totalRefunded;
  final String? revenueUnavailableReason;
}

class AdminMonthlyStatistic {
  AdminMonthlyStatistic.fromJson(Map<String, dynamic> json)
      : monthKey = _text(json['monthKey']),
        monthLabel = _text(json['monthLabel']),
        totalTransactions = _count(json['totalTransactions']),
        grossRevenue = _amount(json['grossRevenue']),
        netRevenue = _amount(json['netRevenue']) {
    if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(monthKey)) {
      throw const FormatException('Invalid statistics month');
    }
  }
  // Backend calendar grouping, not a UTC timestamp to shift to local time.
  final String monthKey, monthLabel;
  final BigInt totalTransactions;
  final StatisticDecimal? grossRevenue, netRevenue;
}

class AdminStatusStatistic {
  AdminStatusStatistic.fromJson(Map<String, dynamic> json)
      : status = _text(json['status']),
        label = _text(json['statusLabel']),
        totalEvents = _count(json['totalEvents']),
        percentage = StatisticDecimal.fromJson(json['percentage'] as Object) {
    if (percentage.coefficient.isNegative ||
        percentage.coefficient >
            BigInt.from(100) * BigInt.from(10).pow(percentage.scale)) {
      throw const FormatException('Invalid statistics percentage');
    }
  }
  final String status, label;
  final BigInt totalEvents;
  final StatisticDecimal percentage;
}

class AdminCategoryStatistic {
  AdminCategoryStatistic.fromJson(Map<String, dynamic> json)
      : categoryId = _count(json['categoryId']),
        categoryName = _text(json['categoryName']),
        totalEvents = _count(json['totalEvents']),
        totalOrders = _count(json['totalOrders']),
        grossRevenue = _amount(json['grossRevenue']);
  final BigInt categoryId, totalEvents, totalOrders;
  final String categoryName;
  final StatisticDecimal? grossRevenue;
}

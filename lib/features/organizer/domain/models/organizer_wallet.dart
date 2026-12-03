import '../../../../core/network/lossless_money_json.dart';
import '../../../../core/utils/money.dart';

class OrganizerWallet {
  const OrganizerWallet(
      {required this.pendingBalance,
      required this.availableBalance,
      required this.withdrawalPendingBalance,
      required this.totalWithdrawn,
      required this.events});
  final Money pendingBalance,
      availableBalance,
      withdrawalPendingBalance,
      totalWithdrawn;
  final List<EventRevenue> events;
  factory OrganizerWallet.fromJson(Object? value) {
    final j = value! as Map<String, dynamic>;
    return OrganizerWallet(
        pendingBalance: moneyFromJson(j['pendingBalance']),
        availableBalance: moneyFromJson(j['availableBalance']),
        withdrawalPendingBalance: moneyFromJson(j['withdrawalPendingBalance']),
        totalWithdrawn: moneyFromJson(j['totalWithdrawn']),
        events: List.unmodifiable(
            (j['eventRevenues'] as List).map(EventRevenue.fromJson)));
  }
}

class EventRevenue {
  const EventRevenue(
      this.id, this.name, this.revenue, this.soldTickets, this.totalTickets);
  final int id, soldTickets, totalTickets;
  final String name;
  final Money revenue;
  factory EventRevenue.fromJson(Object? value) {
    final j = value! as Map<String, dynamic>;
    final result = EventRevenue(
        j['eventId'] as int,
        j['eventName'] as String,
        moneyFromJson(j['revenue']),
        j['soldTickets'] as int,
        j['totalTickets'] as int);
    if (result.id <= 0 || result.soldTickets < 0 || result.totalTickets < 0) {
      throw const FormatException('Invalid event revenue');
    }
    return result;
  }
}

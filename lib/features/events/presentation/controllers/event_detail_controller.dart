import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/event_repository_impl.dart';
import '../../domain/models/event_detail.dart';

int? parseEventId(String value) {
  if (!RegExp(r'^[1-9]\d*$').hasMatch(value)) return null;
  final id = int.tryParse(value);
  return id != null && id <= 2147483647 ? id : null;
}

final eventDetailControllerProvider = FutureProvider.autoDispose
    .family<EventDetail, int>(
        (ref, id) => ref.watch(eventRepositoryProvider).getEventDetail(id));

final eventClockProvider =
    Provider<DateTime Function()>((ref) => () => DateTime.now().toUtc());

/// Re-evaluate at actual event/ticket time boundaries; never invent an ON_SALE
/// response when a sale opens. Explicit refresh retrieves current server status.
final eventDetailTimeProvider =
    Provider.autoDispose.family<DateTime, EventDetail>((ref, detail) {
  final now = ref.watch(eventClockProvider)();
  final boundaries = [
    detail.summary.startTime,
    detail.summary.endTime,
    for (final ticket in detail.ticketTypes) ...[
      ticket.saleStartTime,
      ticket.saleEndTime
    ]
  ].where((t) => t.isAfter(now)).toList()
    ..sort();
  if (boundaries.isNotEmpty) {
    final timer = Timer(boundaries.first.difference(now), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
    ref.onCancel(timer.cancel);
    ref.onResume(ref.invalidateSelf);
  }
  return now;
});

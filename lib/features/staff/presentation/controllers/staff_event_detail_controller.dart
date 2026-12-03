import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/staff_repository_impl.dart';
import '../../domain/models/staff_event_detail.dart';
import '../../domain/models/staff_ticket_stats.dart';

// Both resources share the existing auth/session authority. Disposal cancels
// transport; Riverpod ignores obsolete futures even if a transport ignores cancel.
CancelToken? _sessionToken(Ref ref, int id) {
  validateStaffEventId(id);
  final auth = ref.watch(authControllerProvider);
  ref.watch(sessionInvalidatedEventProvider);
  ref.watch(sessionExpiredEventProvider);
  ref.watch(sessionRecoveryEventProvider);
  if (!auth.isAuthenticated || auth.user?.role != UserRole.staff) {
    return null;
  }
  final token = CancelToken();
  ref.onDispose(token.cancel);
  return token;
}

final staffTicketStatsProvider =
    FutureProvider.autoDispose.family<StaffTicketStats?, int>((ref, id) async {
  final token = _sessionToken(ref, id);
  if (token == null) return null;
  final result = await ref
      .watch(staffRepositoryProvider)
      .ticketStats(id, cancelToken: token);
  if (token.isCancelled) throw const SessionChangedException();
  return result;
});

class StaffEventDashboard {
  const StaffEventDashboard(this.event, this.stats);
  final StaffEventDetail event;
  final StaffTicketStats stats;
}

final staffEventDetailControllerProvider = FutureProvider.autoDispose
    .family<StaffEventDashboard?, int>((ref, id) async {
  final token = _sessionToken(ref, id);
  if (token == null) return null;
  final repo = ref.watch(staffRepositoryProvider);
  final stats = ref.watch(staffTicketStatsProvider(id).future);
  // Install handlers on both requests immediately; reject the entire view on
  // permission loss rather than retaining stale details or actionable controls.
  final results = await Future.wait<Object?>([
    repo.eventDetail(id, cancelToken: token),
    stats,
  ], eagerError: true);
  if (token.isCancelled || results[1] == null) {
    throw const SessionChangedException();
  }
  final event = results[0] as StaffEventDetail;
  if (event.eventId != id) {
    throw const FormatException('Mismatched staff event');
  }
  return StaffEventDashboard(event, results[1] as StaffTicketStats);
});

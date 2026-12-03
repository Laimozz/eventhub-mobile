import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/staff_repository_impl.dart';
import '../../domain/models/staff_assigned_event.dart';

final staffEventsControllerProvider = AsyncNotifierProvider.autoDispose<
    StaffEventsController, List<StaffAssignedEvent>>(StaffEventsController.new);

class StaffEventsController
    extends AutoDisposeAsyncNotifier<List<StaffAssignedEvent>> {
  StaffEventFilter filter = const StaffEventFilter();
  int? _owner;
  int _epoch = 0;
  CancelToken? _token;
  @override
  Future<List<StaffAssignedEvent>> build() async {
    final auth = ref.watch(authControllerProvider);
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    final repo = ref.watch(staffRepositoryProvider);
    final owner = auth.isAuthenticated && auth.user?.role == UserRole.staff
        ? auth.user!.id
        : null;
    if (owner != _owner) {
      filter = const StaffEventFilter();
      _owner = owner;
    }
    final epoch = ++_epoch;
    final token = _token = CancelToken();
    ref.onDispose(() {
      _epoch++;
      token.cancel();
    });
    if (owner == null) return const [];
    final result =
        await repo.assignedEvents(filter: filter, cancelToken: token);
    if (epoch != _epoch ||
        token.isCancelled ||
        !identical(auth, ref.read(authControllerProvider))) {
      throw StateError('Superseded staff request');
    }
    return result;
  }

  Future<void> setFilter(StaffEventFilter next) async {
    next.query; // Validate before replacing the active filter.
    filter = next;
    await refresh();
  }

  Future<void> refresh() async {
    _epoch++;
    _token?.cancel();
    state = const AsyncLoading();
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {/* AsyncError rendered by screen. */}
  }
}

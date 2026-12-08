import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../auth/domain/models/auth_state.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/admin_events_repository_impl.dart';
import '../../domain/models/admin_event_review.dart';

bool adminEventsAllowed(AuthState auth) =>
    auth.isAuthenticated && auth.user?.role == UserRole.admin;
// Changes on decisions also refresh a queue mounted later, without keeping reads alive.
final adminQueueRevisionProvider = StateProvider<int>((_) => 0);

class AdminPendingState {
  const AdminPendingState(
      this.items, this.page, this.totalPages, this.totalElements,
      {this.loadingMore = false, this.message});
  final List<AdminPendingEvent> items;
  final int page, totalPages, totalElements;
  final bool loadingMore;
  final String? message;
  bool get hasNext => page + 1 < totalPages;
  AdminPendingState activity({bool loadingMore = false, String? message}) =>
      AdminPendingState(items, page, totalPages, totalElements,
          loadingMore: loadingMore, message: message);
}

final adminPendingEventsProvider = NotifierProvider.autoDispose<
    AdminPendingEventsController,
    AsyncValue<AdminPendingState?>>(AdminPendingEventsController.new);

class AdminPendingEventsController
    extends AutoDisposeNotifier<AsyncValue<AdminPendingState?>> {
  int _generation = 0;
  CancelToken? _token;
  Future<void> ready = Future.value();
  @override
  AsyncValue<AdminPendingState?> build() {
    final auth = ref.watch(authControllerProvider
        .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    ref.watch(adminQueueRevisionProvider);
    final gen = ++_generation;
    _token?.cancel();
    ref.onDispose(() {
      _generation++;
      _token?.cancel();
    });
    ready = Future.value();
    if (!auth.$1 || auth.$3 != UserRole.admin) return const AsyncData(null);
    ready = Future.microtask(() async {
      if (gen == _generation) await _load(0, gen);
    });
    return const AsyncLoading();
  }

  bool _current(int gen, int? owner, int? epoch) =>
      gen == _generation &&
      adminEventsAllowed(ref.read(authControllerProvider)) &&
      ref.read(authControllerProvider).user?.id == owner &&
      ref.read(apiClientProvider).session?.epoch == epoch;
  Future<void> _load(int page, int gen, [AdminPendingState? old]) async {
    final owner = ref.read(authControllerProvider).user?.id;
    final epoch = ref.read(apiClientProvider).session?.epoch;
    _token?.cancel();
    try {
      final p = await ref
          .read(adminEventsRepositoryProvider)
          .pending(page, cancelToken: _token = CancelToken());
      if (!_current(gen, owner, epoch)) return;
      final items = {
        for (final e in old?.items ?? <AdminPendingEvent>[]) e.id: e,
        for (final e in p.items) e.id: e
      };
      state = AsyncData(AdminPendingState(List.unmodifiable(items.values),
          p.page, p.totalPages, p.totalElements));
    } catch (e, st) {
      if (!_current(gen, owner, epoch)) return;
      state = old == null
          ? AsyncError(e, st)
          : AsyncData(old.activity(
              message: 'Không tải được trang tiếp theo. Hãy thử lại.'));
    }
  }

  Future<void> refresh() async {
    if (!adminEventsAllowed(ref.read(authControllerProvider))) return;
    final gen = ++_generation;
    state = const AsyncLoading();
    ready = _load(0, gen);
    await ready;
  }

  Future<void> loadMore() async {
    final old = state.asData?.value;
    if (old == null ||
        old.loadingMore ||
        !old.hasNext ||
        !adminEventsAllowed(ref.read(authControllerProvider))) {
      return;
    }
    final gen = ++_generation;
    state = AsyncData(old.activity(loadingMore: true));
    await _load(old.page + 1, gen, old);
  }
}

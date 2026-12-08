import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/domain/models/auth_state.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/notification_repository.dart';
import '../../domain/models/app_notification.dart';

bool notificationsAllowed(AuthState auth) =>
    auth.isAuthenticated &&
    [UserRole.customer, UserRole.organizer, UserRole.admin]
        .contains(auth.user?.role);
final notificationForegroundProvider = StateProvider<bool>((_) => false);
final unreadCountProvider =
    NotifierProvider.autoDispose<UnreadCountController, AsyncValue<int?>>(
        UnreadCountController.new);

class UnreadCountController extends AutoDisposeNotifier<AsyncValue<int?>> {
  int _generation = 0;
  CancelToken? _token;
  Timer? _timer;
  Future<int?> ready = Future.value(null);
  @override
  AsyncValue<int?> build() {
    final auth = ref.watch(authControllerProvider);
    final active = ref.watch(notificationForegroundProvider);
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    final generation = ++_generation;
    _token?.cancel();
    _timer?.cancel();
    ref.onCancel(() => _timer?.cancel());
    ref.onResume(() {
      if (active && notificationsAllowed(auth)) _schedule();
    });
    ref.onDispose(() {
      _generation++;
      _token?.cancel();
      _timer?.cancel();
    });
    if (!active || !notificationsAllowed(auth)) {
      ready = Future.value(null);
      return const AsyncData(null);
    }
    final token = _token = CancelToken();
    ready = Future.microtask(() async {
      if (generation != _generation) return null;
      return ref
          .read(notificationRepositoryProvider)
          .unreadCount(cancelToken: token);
    });
    unawaited(ready.then((value) {
      if (generation == _generation) {
        state = AsyncData(value);
      }
    }, onError: (Object e, StackTrace st) {
      if (generation == _generation) {
        state = AsyncError(e, st);
      }
    }));
    _schedule();
    return const AsyncLoading();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 60), ref.invalidateSelf);
  }
}

class NotificationsState {
  const NotificationsState(
      this.items, this.page, this.totalPages, this.totalElements,
      {this.busy = false,
      this.loadingMore = false,
      this.message,
      this.uncertain = false});
  final List<AppNotification> items;
  final int page, totalPages, totalElements;
  final bool busy, loadingMore, uncertain;
  final String? message;
  bool get hasNext => page + 1 < totalPages;
  NotificationsState activity(
          {bool busy = false,
          bool loadingMore = false,
          String? message,
          bool uncertain = false}) =>
      NotificationsState(items, page, totalPages, totalElements,
          busy: busy,
          loadingMore: loadingMore,
          message: message,
          uncertain: uncertain);
}

final notificationsControllerProvider = NotifierProvider.autoDispose<
    NotificationsController,
    AsyncValue<NotificationsState?>>(NotificationsController.new);

class NotificationsController
    extends AutoDisposeNotifier<AsyncValue<NotificationsState?>> {
  int _generation = 0;
  CancelToken? _token;
  bool _mutating = false;
  Future<NotificationsState?> ready = Future.value(null);
  @override
  AsyncValue<NotificationsState?> build() {
    final auth = ref.watch(authControllerProvider);
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    final generation = ++_generation;
    _token?.cancel();
    _mutating = false;
    ref.onDispose(() {
      _generation++;
      _token?.cancel();
    });
    if (!notificationsAllowed(auth)) {
      ready = Future.value(null);
      return const AsyncData(null);
    }
    ready = Future.microtask(() async {
      if (generation != _generation) return null;
      return _page(0);
    });
    unawaited(ready.then((value) {
      if (generation == _generation) {
        state = AsyncData(value);
      }
    }, onError: (Object e, StackTrace st) {
      if (generation == _generation) {
        state = AsyncError(e, st);
      }
    }));
    return const AsyncLoading();
  }

  Future<NotificationsState> _page(int page,
      {List<AppNotification> before = const []}) async {
    final token = _token = CancelToken();
    final p = await ref
        .read(notificationRepositoryProvider)
        .list(page, cancelToken: token);
    final map = {
      for (final n in before) n.id: n,
      for (final n in p.items) n.id: n
    };
    return NotificationsState(
        List.unmodifiable(map.values), p.page, p.totalPages, p.totalElements);
  }

  Future<void> refresh() async {
    if (_mutating || !notificationsAllowed(ref.read(authControllerProvider))) {
      return;
    }
    final generation = ++_generation;
    _token?.cancel();
    state = const AsyncLoading();
    final result = await AsyncValue.guard(() => _page(0));
    if (generation != _generation) return;
    state = result;
    ref.invalidate(unreadCountProvider);
  }

  Future<void> loadMore() async {
    final old = state.asData?.value;
    if (old == null ||
        !old.hasNext ||
        old.uncertain ||
        old.busy ||
        old.loadingMore ||
        _mutating) {
      return;
    }
    final generation = ++_generation;
    _token?.cancel();
    state = AsyncData(old.activity(loadingMore: true));
    try {
      final next = await _page(old.page + 1, before: old.items);
      if (generation == _generation) state = AsyncData(next);
    } catch (_) {
      if (generation == _generation) {
        state = AsyncData(old.activity(
            message: 'Không tải được trang tiếp theo. Hãy thử lại.',
            uncertain: old.uncertain));
      }
    }
  }

  Future<void> markRead(int? id) async {
    final old = state.asData?.value;
    if (old == null ||
        old.busy ||
        old.loadingMore ||
        old.uncertain ||
        _mutating ||
        !notificationsAllowed(ref.read(authControllerProvider))) {
      return;
    }
    if (id != null && !old.items.any((n) => n.id == id && !n.isRead)) return;
    _mutating = true;
    final generation = ++_generation;
    _token?.cancel();
    final token = _token = CancelToken();
    state = AsyncData(old.activity(busy: true));
    String? message;
    try {
      await ref
          .read(notificationRepositoryProvider)
          .markRead(id, cancelToken: token);
    } catch (_) {
      message =
          'Chưa xác nhận được thay đổi. Đã yêu cầu tải lại trạng thái; không tự gửi lại.';
    }
    if (generation != _generation) return;
    // Reconcile GET even after timeout; never decrement count optimistically.
    try {
      final next = await _page(0);
      if (generation != _generation) return;
      state = AsyncData(next.activity(message: message));
    } catch (_) {
      if (generation != _generation) return;
      state = AsyncData(old.activity(
          message:
              'Chưa tải lại được trạng thái. Tải lại trước khi thao tác tiếp.',
          uncertain: true));
    }
    _mutating = false;
    ref.invalidate(unreadCountProvider);
  }
}

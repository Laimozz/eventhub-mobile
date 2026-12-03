import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/booking_repository_impl.dart';
import '../../domain/models/booking_detail.dart';

final bookingHistoryControllerProvider = AsyncNotifierProvider.autoDispose<
    BookingHistoryController,
    BookingHistoryState>(BookingHistoryController.new);
final bookingDetailProvider =
    FutureProvider.autoDispose.family<BookingDetail, int>((ref, id) async {
  final auth = ref.watch(authControllerProvider);
  ref.watch(sessionInvalidatedEventProvider);
  ref.watch(sessionExpiredEventProvider);
  ref.watch(sessionRecoveryEventProvider);
  if (!auth.isAuthenticated ||
      auth.user?.role != UserRole.customer ||
      id <= 0 ||
      id > 2147483647) {
    throw StateError('Unavailable booking');
  }
  final token = CancelToken();
  ref.onDispose(token.cancel);
  final detail = await ref
      .watch(bookingRepositoryProvider)
      .getBooking(id, cancelToken: token);
  if (token.isCancelled || detail.id != id) {
    throw StateError('Superseded booking');
  }
  return detail;
});

class BookingHistoryState {
  const BookingHistoryState(
      this.items, this.page, this.totalPages, this.totalElements,
      {this.loadingMore = false, this.moreError = false});
  final List<BookingSummary> items;
  final int page, totalPages, totalElements;
  final bool loadingMore, moreError;
  bool get hasNext => page + 1 < totalPages;
}

class BookingHistoryController
    extends AutoDisposeAsyncNotifier<BookingHistoryState> {
  CancelToken? _token;
  int _epoch = 0;
  @override
  Future<BookingHistoryState> build() async {
    final auth = ref.watch(authControllerProvider);
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    final repo = ref.watch(bookingRepositoryProvider);
    final epoch = ++_epoch;
    final token = _token = CancelToken();
    ref.onDispose(() {
      _epoch++;
      token.cancel();
    });
    if (!auth.isAuthenticated || auth.user?.role != UserRole.customer) {
      return const BookingHistoryState([], 0, 0, 0);
    }
    final page = await repo.getHistory(cancelToken: token);
    if (epoch != _epoch || token.isCancelled) {
      throw StateError('Superseded history');
    }
    if (page.page != 0) throw const FormatException('Unexpected history page');
    return BookingHistoryState(
        page.items, page.page, page.totalPages, page.totalElements);
  }

  Future<void> refresh() async {
    _epoch++;
    _token?.cancel();
    state = const AsyncLoading();
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {/* Render AsyncError. */}
  }

  Future<void> loadMore() async {
    if (state.isLoading || !state.hasValue) return;
    final old = state.requireValue;
    if (!old.hasNext || old.loadingMore) return;
    final epoch = _epoch;
    final session = ref.read(authControllerProvider);
    state = AsyncData(BookingHistoryState(
        old.items, old.page, old.totalPages, old.totalElements,
        loadingMore: true));
    try {
      final next = await ref
          .read(bookingRepositoryProvider)
          .getHistory(page: old.page + 1, cancelToken: _token);
      if (epoch != _epoch ||
          !identical(session, ref.read(authControllerProvider))) {
        return;
      }
      if (next.page != old.page + 1) {
        throw const FormatException('Unexpected history page');
      }
      final items = {for (final b in old.items) b.id: b};
      for (final b in next.items) {
        items[b.id] = b;
      }
      state = AsyncData(BookingHistoryState(List.unmodifiable(items.values),
          next.page, next.totalPages, next.totalElements));
    } catch (_) {
      if (epoch == _epoch &&
          identical(session, ref.read(authControllerProvider))) {
        state = AsyncData(BookingHistoryState(
            old.items, old.page, old.totalPages, old.totalElements,
            moreError: true));
      }
    }
  }
}

import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/ticket_repository_impl.dart';
import '../../domain/models/electronic_ticket.dart';

final ticketClockProvider =
    Provider<DateTime Function()>((_) => () => DateTime.now().toUtc());
final myTicketsControllerProvider = AsyncNotifierProvider.autoDispose
    .family<MyTicketsController, MyTicketsState, int?>(MyTicketsController.new);

class MyTicketsState {
  const MyTicketsState(
      {required this.ownerId,
      required this.filter,
      required this.page,
      this.loadingMore = false,
      this.moreError = false});
  final int? ownerId;
  final TicketFilter filter;
  final TicketPage page;
  final bool loadingMore, moreError;
}

class MyTicketsController
    extends AutoDisposeFamilyAsyncNotifier<MyTicketsState, int?> {
  int _generation = 0;
  bool _disposed = false, _foreground = true;
  int? _owner, _bookingId;
  TicketFilter _filter = TicketFilter.valid;
  CancelToken? _token;
  TicketFilter get filter => _filter;
  int? _currentOwner() {
    final auth = ref.read(authControllerProvider);
    return auth.isAuthenticated && auth.user?.role == UserRole.customer
        ? auth.user!.id
        : null;
  }

  bool _current(int generation, int user) =>
      !_disposed &&
      _foreground &&
      generation == _generation &&
      _currentOwner() == user;
  @override
  Future<MyTicketsState> build(int? bookingId) async {
    _disposed = false;
    _bookingId = bookingId;
    final auth = ref.watch(authControllerProvider);
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    final repository = ref.watch(ticketRepositoryProvider);
    final generation = ++_generation;
    final token = _token = CancelToken();
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      token.cancel();
    });
    final user = auth.isAuthenticated && auth.user?.role == UserRole.customer
        ? auth.user!.id
        : null;
    if (_owner != user) {
      _filter = TicketFilter.valid;
      _owner = user;
    }
    if (user == null || !_foreground) {
      return MyTicketsState(
          ownerId: null,
          filter: _filter,
          page: const TicketPage([], 0, 20, 0, 0));
    }
    final page = await repository.list(
        filter: _filter, bookingId: bookingId, cancelToken: token);
    if (!_current(generation, user)) {
      throw StateError('Superseded ticket request');
    }
    _validatePage(page, 0);
    return MyTicketsState(ownerId: user, filter: _filter, page: page);
  }

  void _validatePage(TicketPage page, int expected) {
    if (page.page != expected ||
        page.items.any((t) =>
            (_bookingId != null && t.bookingId != _bookingId) ||
            (_filter.apiValue != null && t.rawStatus != _filter.apiValue))) {
      throw const FormatException('Unexpected ticket page');
    }
  }

  Future<void> refresh() async {
    _foreground = true;
    _generation++;
    _token?.cancel();
    // Explicitly drop old data/QR even while a refresh or account reload awaits.
    state = const AsyncLoading();
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {/* AsyncError is rendered by the screen. */}
  }

  Future<void> changeFilter(TicketFilter filter) async {
    if (_filter == filter) return;
    _filter = filter;
    await refresh();
  }

  Future<void> loadMore() async {
    if (state.isLoading || !state.hasValue || !_foreground) return;
    final current = state.requireValue;
    final user = _currentOwner();
    if (user == null ||
        current.ownerId != user ||
        current.loadingMore ||
        !current.page.hasNext) {
      return;
    }
    final generation = _generation;
    state = AsyncData(MyTicketsState(
        ownerId: user, filter: _filter, page: current.page, loadingMore: true));
    try {
      final next = await ref.read(ticketRepositoryProvider).list(
          page: current.page.page + 1,
          filter: _filter,
          bookingId: _bookingId,
          cancelToken: _token);
      if (!_current(generation, user)) return;
      _validatePage(next, current.page.page + 1);
      final byId = {for (final ticket in current.page.items) ticket.id: ticket};
      for (final ticket in next.items) {
        byId[ticket.id] = ticket;
      }
      state = AsyncData(MyTicketsState(
          ownerId: user,
          filter: _filter,
          page: TicketPage(List.unmodifiable(byId.values), next.page, next.size,
              next.totalElements, next.totalPages)));
    } catch (_) {
      if (_current(generation, user)) {
        state = AsyncData(MyTicketsState(
            ownerId: user,
            filter: _filter,
            page: current.page,
            moreError: true));
      }
    }
  }

  void suspend() {
    detach();
    state = const AsyncLoading();
  }

  void detach() {
    _foreground = false;
    _generation++;
    _token?.cancel();
  }
}

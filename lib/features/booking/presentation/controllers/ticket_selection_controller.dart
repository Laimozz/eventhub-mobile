import 'dart:async';
import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/money.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../data/booking_repository_impl.dart';
import '../../domain/repositories/booking_repository.dart';
import '../../domain/models/ticket_selection_item.dart';

final bookingClockProvider =
    Provider<DateTime Function()>((ref) => () => DateTime.now().toUtc());
final ticketSelectionControllerProvider =
    StateNotifierProvider<TicketSelectionController, TicketSelectionState>(
        (ref) {
  int? owner() {
    final auth = ref.read(authControllerProvider);
    return auth.isAuthenticated && auth.user?.role == UserRole.customer
        ? auth.user!.id
        : null;
  }

  final controller = TicketSelectionController(
      ref.watch(bookingRepositoryProvider),
      owner,
      ref.watch(bookingClockProvider));
  ref.listen(authControllerProvider, (previous, next) {
    if (previous?.user?.id != next.user?.id ||
        previous?.user?.role != next.user?.role ||
        previous?.isAuthenticated != next.isAuthenticated) {
      controller.reset();
    }
  });
  ref.listen(sessionInvalidatedEventProvider, (_, __) => controller.reset());
  ref.listen(sessionExpiredEventProvider, (_, __) => controller.reset());
  ref.listen(sessionRecoveryEventProvider, (_, __) => controller.reset());
  return controller;
});

enum SelectionPhase { initial, loading, ready, error }

final class TicketSelectionState {
  TicketSelectionState(
      {this.eventId,
      this.ownerId,
      this.phase = SelectionPhase.initial,
      List<BookingTicketType> tickets = const [],
      Map<int, int> quantities = const {},
      this.error,
      this.notice,
      this.checking = false,
      this.draft})
      : tickets = List.unmodifiable(tickets),
        quantities = Map.unmodifiable(quantities);
  final int? eventId, ownerId;
  final SelectionPhase phase;
  final List<BookingTicketType> tickets;
  final Map<int, int> quantities;
  final Object? error;
  final String? notice;
  final bool checking;
  final BookingDraft? draft;
  int get count => quantities.values.fold(0, (a, b) => a + b);
  Money get total => tickets.fold(Money.fromMinorUnits(BigInt.zero),
      (sum, t) => sum + t.price * (quantities[t.id] ?? 0));
  bool validAt(DateTime now) =>
      phase == SelectionPhase.ready &&
      count > 0 &&
      count <= 100 &&
      quantities.length <= 20 &&
      quantities.entries.every((e) =>
          e.value > 0 &&
          e.value <= 100 &&
          tickets.any((t) =>
              t.id == e.key &&
              t.availableAt(now) &&
              e.value <= t.remainingQuantity)) &&
      total.minorUnits <= BigInt.parse('9999999999999999999');
}

/// One flow owner, retained across selection/checkout navigation. No persistence
/// across users, events or session invalidation. No mutation API exists here.
class TicketSelectionController extends StateNotifier<TicketSelectionState> {
  TicketSelectionController(this.repository, this.owner, this.clock)
      : super(TicketSelectionState());
  final BookingRepository repository;
  final int? Function() owner;
  final DateTime Function() clock;
  int _generation = 0;
  int _continuation = 0;
  Future<void>? _pending;
  Timer? _timer;
  bool _continuing = false, _handedOff = false;
  void reset() {
    _generation++;
    _continuation++;
    _timer?.cancel();
    _pending = null;
    _continuing = false;
    _handedOff = false;
    state = TicketSelectionState();
  }

  bool _current(int generation, int userId) =>
      mounted && generation == _generation && owner() == userId;
  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> openEvent(int id, {bool refresh = false}) {
    final user = owner();
    if (user == null) {
      reset();
      return Future.value();
    }
    if (id <= 0 || id > 2147483647) {
      reset();
      state = TicketSelectionState(
          error: const FormatException('Invalid event ID'),
          phase: SelectionPhase.error);
      return Future.value();
    }
    if (state.eventId == id && state.ownerId == user) {
      if (_pending != null) return _pending!;
      if (!refresh && state.phase == SelectionPhase.ready) {
        _handedOff = false;
        return Future.value();
      }
    }
    final old = state.eventId == id && state.ownerId == user
        ? state
        : TicketSelectionState();
    final generation = ++_generation;
    _timer?.cancel();
    _handedOff = false;
    state = TicketSelectionState(
        eventId: id,
        ownerId: user,
        phase: SelectionPhase.loading,
        tickets: old.tickets,
        quantities: old.quantities,
        checking: _continuing);
    final work = _fetch(id, user, generation, old);
    _pending = work;
    return work.whenComplete(() {
      if (generation == _generation) {
        _pending = null;
      }
    });
  }

  Future<void> _fetch(
      int id, int user, int generation, TicketSelectionState old) async {
    try {
      final tickets = await repository.getTicketTypes(id);
      if (!_current(generation, user)) return;
      final quantities = <int, int>{};
      var remaining = 100;
      for (final ticket in tickets) {
        final desired = old.quantities[ticket.id] ?? 0;
        final q = ticket.availableAt(clock())
            ? math.min(desired,
                math.min(100, math.min(remaining, ticket.remainingQuantity)))
            : 0;
        if (q > 0 && quantities.length < 20) {
          quantities[ticket.id] = q;
          remaining -= q;
        }
      }
      final updated = TicketSelectionState(
          eventId: id,
          ownerId: user,
          phase: SelectionPhase.ready,
          tickets: tickets,
          quantities: quantities);
      final changed = old.count > 0 &&
          (old.total != updated.total ||
              !_same(old.quantities, quantities) ||
              old.tickets.where((t) => old.quantities.containsKey(t.id)).any(
                  (t) => tickets.any(
                      (next) => next.id == t.id && next.price != t.price)));
      state = TicketSelectionState(
          eventId: id,
          ownerId: user,
          phase: SelectionPhase.ready,
          tickets: tickets,
          quantities: quantities,
          notice: changed
              ? 'Giá hoặc số lượng đã thay đổi. Vui lòng kiểm tra lại lựa chọn.'
              : null);
      _arm();
    } catch (error) {
      if (_current(generation, user)) {
        state = TicketSelectionState(
            eventId: id,
            ownerId: user,
            phase: SelectionPhase.error,
            tickets: old.tickets,
            quantities: old.quantities,
            error: error);
      }
    }
  }

  bool _same(Map<int, int> a, Map<int, int> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
  bool canIncrease(BookingTicketType ticket) =>
      state.phase == SelectionPhase.ready &&
      !_continuing &&
      !_handedOff &&
      owner() == state.ownerId &&
      ticket.availableAt(clock()) &&
      state.count < 100 &&
      (state.quantities[ticket.id] ?? 0) <
          math.min(100, ticket.remainingQuantity) &&
      (state.quantities.containsKey(ticket.id) || state.quantities.length < 20);
  void change(int ticketId, int delta) {
    if (state.phase != SelectionPhase.ready ||
        _continuing ||
        _handedOff ||
        owner() != state.ownerId ||
        ![-1, 1].contains(delta)) {
      return;
    }
    final matches = state.tickets.where((t) => t.id == ticketId);
    if (matches.isEmpty) return;
    if (delta > 0 && !canIncrease(matches.first)) return;
    final quantities = Map<int, int>.from(state.quantities);
    final q = (quantities[ticketId] ?? 0) + delta;
    if (q < 0) return;
    if (q == 0) {
      quantities.remove(ticketId);
    } else {
      quantities[ticketId] = q;
    }
    state = TicketSelectionState(
        eventId: state.eventId,
        ownerId: state.ownerId,
        phase: state.phase,
        tickets: state.tickets,
        quantities: quantities);
  }

  void _arm() {
    _timer?.cancel();
    final now = clock();
    final dates = [
      for (final t in state.tickets) ...[t.saleStartTime, t.saleEndTime]
    ].where((d) => d.isAfter(now)).toList()
      ..sort();
    if (dates.isEmpty) return;
    _timer = Timer(dates.first.difference(now), () {
      if (!mounted) return;
      _handedOff = false;
      final quantities = Map<int, int>.from(state.quantities)
        ..removeWhere((id, _) =>
            !state.tickets.firstWhere((t) => t.id == id).availableAt(clock()));
      state = TicketSelectionState(
          eventId: state.eventId,
          ownerId: state.ownerId,
          phase: state.phase,
          tickets: state.tickets,
          quantities: quantities,
          notice: 'Cửa sổ bán vé đã thay đổi. Vui lòng kiểm tra lại.');
      _arm();
    });
  }

  Future<BookingDraft?> prepareCheckout() async {
    if (_continuing ||
        _handedOff ||
        !state.validAt(clock()) ||
        owner() != state.ownerId) {
      return null;
    }
    _continuing = true;
    final continuation = ++_continuation;
    final id = state.eventId!, user = state.ownerId!;
    try {
      final work = openEvent(id, refresh: true);
      final generation = _generation;
      await work;
      if (!_current(generation, user) ||
          state.eventId != id ||
          state.ownerId != user ||
          state.notice != null ||
          !state.validAt(clock())) {
        return null;
      }
      final draft = BookingDraft(
          ownerId: user,
          eventId: id,
          items: [
            for (final e in state.quantities.entries)
              TicketSelectionItem(e.key, e.value)
          ],
          estimatedTotal: state.total);
      _handedOff = true;
      state = TicketSelectionState(
          eventId: id,
          ownerId: user,
          phase: state.phase,
          tickets: state.tickets,
          quantities: state.quantities,
          draft: draft);
      return draft;
    } finally {
      if (mounted && continuation == _continuation) _continuing = false;
    }
  }

  void resumeSelection() {
    _handedOff = false;
  }
}

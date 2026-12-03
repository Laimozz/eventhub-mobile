import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/booking_repository_impl.dart';
import '../../domain/models/booking_detail.dart';
import '../../domain/repositories/booking_repository.dart';
import 'ticket_selection_controller.dart';

final checkoutControllerProvider =
    StateNotifierProvider<CheckoutController, CheckoutState>((ref) {
  int? owner() {
    final auth = ref.read(authControllerProvider);
    return auth.isAuthenticated && auth.user?.role == UserRole.customer
        ? auth.user!.id
        : null;
  }

  final controller = CheckoutController(
      ref.watch(bookingRepositoryProvider),
      () => ref.read(ticketSelectionControllerProvider),
      owner,
      ref.watch(bookingClockProvider),
      () => ref.read(ticketSelectionControllerProvider.notifier).reset());
  ref.listen(authControllerProvider, (old, next) {
    if (old?.user?.id != next.user?.id ||
        old?.user?.role != next.user?.role ||
        old?.isAuthenticated != next.isAuthenticated) {
      controller.reset();
    }
  });
  ref.listen(sessionInvalidatedEventProvider, (_, __) => controller.reset());
  ref.listen(sessionExpiredEventProvider, (_, __) => controller.reset());
  ref.listen(sessionRecoveryEventProvider, (_, __) => controller.reset());
  return controller;
});

enum CheckoutPhase { idle, validating, creating, created, rejected, uncertain }

class CheckoutState {
  const CheckoutState(
      {this.phase = CheckoutPhase.idle,
      this.booking,
      this.error,
      this.loading = false,
      this.deadlineReached = false,
      this.createdFromEvent,
      this.history,
      this.historyReviewed = false});
  final CheckoutPhase phase;
  final BookingDetail? booking;
  final Object? error;
  final bool loading, deadlineReached, historyReviewed;
  final int? createdFromEvent;
  final BookingHistoryPage? history;
  bool get submitting =>
      phase == CheckoutPhase.validating || phase == CheckoutPhase.creating;
  CheckoutState copy(
          {CheckoutPhase? phase,
          BookingDetail? booking,
          Object? error,
          bool? loading,
          bool? deadlineReached,
          BookingHistoryPage? history,
          bool? historyReviewed}) =>
      CheckoutState(
          phase: phase ?? this.phase,
          booking: booking ?? this.booking,
          error: error,
          loading: loading ?? this.loading,
          deadlineReached: deadlineReached ?? this.deadlineReached,
          createdFromEvent: createdFromEvent,
          history: history ?? this.history,
          historyReviewed: historyReviewed ?? this.historyReviewed);
}

/// One checkout operation per session. Navigation/disposal of a screen never
/// retries POST. Ambiguous results require history review + explicit user action.
class CheckoutController extends StateNotifier<CheckoutState> {
  CheckoutController(
      this.repo, this.selection, this.owner, this.clock, this.clearDraft)
      : super(const CheckoutState());
  final BookingRepository repo;
  final TicketSelectionState Function() selection;
  final int? Function() owner;
  final DateTime Function() clock;
  final void Function() clearDraft;
  int _generation = 0, _readRevision = 0;
  int? _loadingId;
  Timer? _timer;
  bool _foreground = true;
  String? _checkedDeadline;
  void reset() {
    _generation++;
    _readRevision++;
    _loadingId = null;
    _timer?.cancel();
    _checkedDeadline = null;
    state = const CheckoutState();
  }

  bool _current(int generation, int user) =>
      mounted && generation == _generation && owner() == user;
  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  void beginDraft() {
    if (state.submitting || state.phase == CheckoutPhase.uncertain) return;
    if (selection().draft != null && state.booking != null) reset();
  }

  Future<BookingDetail?> submit() async {
    // A newer draft may have been prepared while the previous POST completed.
    // Retain its result until the user explicitly confirms the new operation.
    beginDraft();
    final selected = selection(), draft = selection().draft, user = owner();
    if (user == null ||
        state.submitting ||
        state.loading ||
        state.phase == CheckoutPhase.uncertain ||
        state.booking != null) {
      return null;
    }
    if (draft == null || draft.ownerId != user || !selected.validAt(clock())) {
      state = state.copy(
          phase: CheckoutPhase.rejected,
          error: const FormatException(
              'Lựa chọn đã hết hiệu lực. Hãy quay lại chọn vé.'));
      return null;
    }
    final generation = _generation;
    state = state.copy(phase: CheckoutPhase.validating);
    var sent = false;
    try {
      final latest = await repo.getTicketTypes(draft.eventId);
      if (!_current(generation, user)) return null;
      final valid = identical(selection().draft, draft) &&
          selected.validAt(clock()) &&
          draft.items.every((item) => latest.any((t) =>
              t.id == item.ticketTypeId &&
              t.availableAt(clock()) &&
              t.remainingQuantity >= item.quantity &&
              selected.tickets
                  .any((old) => old.id == t.id && old.price == t.price)));
      if (!valid) {
        throw const FormatException(
            'Giá hoặc tồn kho đã thay đổi. Quay lại chọn vé để kiểm tra.');
      }
      state = state.copy(phase: CheckoutPhase.creating);
      sent = true;
      final booking = await repo.createBooking(draft);
      if (!_current(generation, user)) return null;
      if (booking.eventId != draft.eventId ||
          booking.items.length != draft.items.length ||
          !draft.items.every((i) => booking.items.any((b) =>
              b.ticketTypeId == i.ticketTypeId && b.quantity == i.quantity))) {
        throw const FormatException(
            'Booking response does not match selection');
      }
      // The captured draft and generation identify this operation. A later
      // selection (even for the same event) belongs to a different operation.
      if (identical(selection().draft, draft)) clearDraft();
      state = CheckoutState(
          phase: CheckoutPhase.created,
          booking: booking,
          createdFromEvent: draft.eventId,
          deadlineReached: _past(booking));
      _startTimer();
      return booking;
    } catch (error) {
      if (_current(generation, user)) {
        final definite = error is ServerException &&
            [400, 401, 403, 404, 409].contains(error.status);
        state = state.copy(
            phase: sent && !definite
                ? CheckoutPhase.uncertain
                : CheckoutPhase.rejected,
            error: error);
      }
      return null;
    }
  }

  bool _past(BookingDetail b) =>
      b.deadline != null && !b.deadline!.isAfter(clock());
  Future<void> open(int id) async {
    if (state.submitting || (state.loading && _loadingId == id)) return;
    final user = owner();
    if (user == null) return;
    final generation = _generation, revision = ++_readRevision;
    final same = state.booking?.id == id;
    _timer?.cancel();
    // Retain an uncertain attempt until explicitly reconciled, even if another
    // route is visited. Only opening a selected history result resolves it.
    if (state.phase == CheckoutPhase.uncertain) return;
    _loadingId = id;
    state =
        same ? state.copy(loading: true) : const CheckoutState(loading: true);
    try {
      final b = await repo.getBooking(id);
      if (!_current(generation, user) || revision != _readRevision) return;
      final latched = same &&
          state.booking?.deadline == b.deadline &&
          state.deadlineReached;
      state = state.copy(
          phase: CheckoutPhase.created,
          booking: b,
          loading: false,
          deadlineReached: latched || _past(b));
      _startTimer();
    } catch (error) {
      if (_current(generation, user) && revision == _readRevision) {
        state = state.copy(
            loading: false,
            error: error,
            deadlineReached: state.deadlineReached ||
                (state.booking != null && _past(state.booking!)));
        _startTimer();
      }
    } finally {
      if (revision == _readRevision) _loadingId = null;
    }
  }

  Future<void> refresh() async {
    final id = state.booking?.id;
    if (id != null) await open(id);
  }

  void foreground(bool value, {bool revalidate = true}) {
    _foreground = value;
    _timer?.cancel();
    if (value) {
      if (revalidate && state.booking != null) {
        unawaited(refresh());
      }
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    if (!_foreground || state.booking?.deadline == null) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  void tick() {
    final b = state.booking;
    if (b == null || !mounted) return;
    final past = state.deadlineReached || _past(b);
    state = state.copy(error: state.error, deadlineReached: past);
    final key = '${b.id}:${b.deadline}';
    if (past && _checkedDeadline != key && !state.loading) {
      _checkedDeadline = key;
      unawaited(refresh());
    }
  }

  Future<void> reviewHistory({int page = 0}) async {
    if (state.submitting ||
        state.loading ||
        state.phase != CheckoutPhase.uncertain) {
      return;
    }
    final user = owner();
    if (user == null) return;
    final generation = _generation;
    state = state.copy(loading: true);
    try {
      final history = await repo.getHistory(page: page);
      if (_current(generation, user)) {
        state =
            state.copy(loading: false, history: history, historyReviewed: true);
      }
    } catch (error) {
      if (_current(generation, user)) {
        state = state.copy(loading: false, error: error);
      }
    }
  }

  Future<void> adopt(int id) async {
    if (state.loading ||
        state.phase != CheckoutPhase.uncertain ||
        state.history?.items.any((b) => b.id == id) != true) {
      return;
    }
    final user = owner();
    if (user == null) return;
    final generation = _generation;
    state = state.copy(loading: true);
    try {
      final b = await repo.getBooking(id);
      if (!_current(generation, user)) return;
      clearDraft();
      state = CheckoutState(
          phase: CheckoutPhase.created,
          booking: b,
          createdFromEvent: b.eventId,
          deadlineReached: _past(b));
      _startTimer();
    } catch (error) {
      if (_current(generation, user)) {
        state = state.copy(loading: false, error: error);
      }
    }
  }

  /// History is not proof that a timed-out operation failed. UI requires an
  /// explicit acknowledgement of duplicate risk, never automatic resubmission.
  void acknowledgeUnknown() {
    if (state.phase == CheckoutPhase.uncertain &&
        state.historyReviewed &&
        !state.loading) {
      reset();
    }
  }
}

import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../booking/domain/models/booking_detail.dart';
import '../../data/payment_attempt_store.dart';
import '../../data/payment_result_repository.dart';
import '../../domain/models/payment_attempt.dart';
import 'vnpay_payment_controller.dart';

final paymentResultRepositoryProvider =
    Provider((ref) => PaymentResultRepository(ref.watch(apiClientProvider)));
final paymentPollingControllerProvider = StateNotifierProvider.autoDispose
    .family<PaymentPollingController, PaymentResultState, int>((ref, id) {
  int? owner() {
    final auth = ref.read(authControllerProvider);
    return auth.isAuthenticated && auth.user?.role == UserRole.customer
        ? auth.user!.id
        : null;
  }

  // Keep the existing journal/session invalidation owner active; no new session
  // manager and no persistence of signed callback data.
  ref.read(vnpayPaymentControllerProvider.notifier);
  final controller = PaymentPollingController(
      id,
      ref.watch(paymentResultRepositoryProvider),
      ref.watch(paymentAttemptStoreProvider),
      ref.watch(paymentNavigationPolicyProvider),
      owner,
      onVerified: (handoff) => ref
          .read(vnpayPaymentControllerProvider.notifier)
          .consumeVerifiedReturn(handoff));
  ref.listen(authControllerProvider, (old, next) {
    if (old?.user?.id != next.user?.id ||
        old?.user?.role != next.user?.role ||
        old?.status != next.status) {
      controller.invalidate();
    }
  });
  ref.listen(
      sessionInvalidatedEventProvider, (_, __) => controller.invalidate());
  ref.listen(sessionExpiredEventProvider, (_, __) => controller.invalidate());
  ref.listen(sessionRecoveryEventProvider, (_, __) => controller.invalidate());
  return controller;
});

enum PaymentResultPhase {
  idle,
  verifying,
  pending,
  confirming,
  paid,
  failed,
  expired,
  cancelled,
  review,
  unknown,
  verificationError,
  networkError,
  signedOut,
}

class PaymentResultState {
  const PaymentResultState(this.phase, {this.booking, this.busy = false});
  final PaymentResultPhase phase;
  final BookingDetail? booking;
  final bool busy;
}

class PaymentPollingController extends StateNotifier<PaymentResultState> {
  PaymentPollingController(
      this.id, this.repository, this.store, this.policy, this.owner,
      {this.onVerified})
      : super(const PaymentResultState(PaymentResultPhase.idle));
  final int id;
  final PaymentResultRepository repository;
  final PaymentAttemptStore store;
  final PaymentNavigationPolicy policy;
  final int? Function() owner;
  final void Function(PaymentReturn)? onVerified;
  Timer? _next, _deadline;
  CancelToken? _token;
  int _epoch = 0, _polls = 0;
  bool _busy = false, _foreground = true, _restart = false, _verified = false;
  PaymentReturn? _handoff;
  Map<String, dynamic>? _journal;
  bool _current(int epoch, int user) =>
      mounted && _foreground && epoch == _epoch && owner() == user;

  Future<void> start({PaymentReturn? handoff}) async {
    if (_busy || state.busy || !_foreground) return;
    // First handoff wins. Duplicate calls cannot reset an active polling budget.
    if (_next != null) return;
    _handoff ??= handoff;
    final user = owner();
    if (user == null) {
      invalidate();
      return;
    }
    if (id <= 0 || id > 2147483647) {
      state = const PaymentResultState(PaymentResultPhase.verificationError);
      return;
    }
    final epoch = ++_epoch;
    _busy = true;
    _polls = 0;
    _token = CancelToken();
    state = PaymentResultState(PaymentResultPhase.verifying,
        booking: state.booking, busy: true);
    _deadline = Timer(const Duration(seconds: 30), () {
      if (_current(epoch, user)) {
        _stop();
        state = PaymentResultState(PaymentResultPhase.unknown,
            booking: state.booking);
      }
    });
    var checkingReturn = false;
    try {
      _journal = await store.read();
      if (!_current(epoch, user)) return;
      if (_journal?['userId'] != user || _journal?['bookingId'] != id) {
        _journal = null; // Never reuse/erase another owner's/booking's journal.
      }
      final h = _handoff;
      if (h != null && !_verified) {
        checkingReturn = true;
        final query = Uri.tryParse('?${h.rawQuery}')?.queryParametersAll;
        if (h.bookingId != id ||
            _journal == null ||
            _journal!['paymentId'] != h.paymentId ||
            _journal!['transactionId'] != h.transactionId ||
            policy.returnQuery('${policy.expectedReturn}?${h.rawQuery}',
                    h.transactionId) !=
                h.rawQuery ||
            query?['vnp_SecureHash']?.length != 1 ||
            query!['vnp_SecureHash']!.single.isEmpty) {
          throw const FormatException('Invalid return context');
        }
        final result = await repository.verify(h.rawQuery, _token!);
        if (!_current(epoch, user)) return;
        if (result.bookingId != id) {
          throw const FormatException('Return booking mismatch');
        }
        _verified = true;
        onVerified?.call(h);
        _handoff = null;
        checkingReturn = false;
      }
      await _poll(epoch, user);
    } catch (_) {
      if (_current(epoch, user)) {
        _stop();
        state = PaymentResultState(
            checkingReturn
                ? PaymentResultPhase.verificationError
                : PaymentResultPhase.networkError,
            booking: state.booking);
      }
    } finally {
      _busy = false;
      _resumeIfRequested();
    }
  }

  Future<void> _poll(int epoch, int user) async {
    _polls++;
    final booking = await repository.booking(id, _token!);
    if (!_current(epoch, user)) return;
    if (booking.id != id) throw const FormatException('Booking mismatch');
    var phase = switch (booking.status) {
      BookingStatus.paid => PaymentResultPhase.paid,
      BookingStatus.expired => PaymentResultPhase.expired,
      BookingStatus.cancelled => PaymentResultPhase.cancelled,
      BookingStatus.review => PaymentResultPhase.review,
      BookingStatus.confirming => PaymentResultPhase.confirming,
      BookingStatus.pending => PaymentResultPhase.pending,
      BookingStatus.unknown => PaymentResultPhase.unknown,
    };
    // Only authoritative matching payment state can label this attempt failed.
    // Never infer failure from URL responseCode or override a PAID booking.
    if (phase == PaymentResultPhase.pending) {
      final txn = _journal?['transactionId'];
      if (booking.payments.any((p) =>
              p.transactionId == txn &&
              p.method == 'VNPAY' &&
              p.status == 'FAILED') &&
          !booking.payments
              .any((p) => p.status == 'PENDING' || p.status == 'SUCCESS')) {
        phase = PaymentResultPhase.failed;
      }
    }
    final waiting = phase == PaymentResultPhase.pending ||
        phase == PaymentResultPhase.confirming;
    state = PaymentResultState(phase, booking: booking, busy: waiting);
    if (!waiting) {
      _deadline?.cancel();
      // Review/failed/unknown retain context for later reconciliation. Expired
      // can receive a late IPN; route ID still supports explicit GET recheck.
      if ({
            PaymentResultPhase.paid,
            PaymentResultPhase.expired,
            PaymentResultPhase.cancelled
          }.contains(phase) &&
          _journal != null) {
        await store.clearMatching(_journal!, () => _current(epoch, user));
      }
      return;
    }
    if (_polls >= 15) {
      // Let the 30-second budget expire; never issue a 16th request.
      return;
    }
    _next = Timer(const Duration(seconds: 2), () async {
      _next = null;
      if (!_current(epoch, user)) return;
      _busy = true;
      try {
        await _poll(epoch, user);
      } catch (_) {
        if (_current(epoch, user)) {
          _stop();
          state = PaymentResultState(PaymentResultPhase.networkError,
              booking: state.booking);
        }
      } finally {
        _busy = false;
        _resumeIfRequested();
      }
    });
  }

  Future<void> recheck({bool bookingOnly = false}) {
    if (_busy || state.busy) return Future.value();
    if (bookingOnly) {
      _handoff = null;
      _verified = false;
    }
    return start();
  }

  void _stop() {
    _epoch++;
    _next?.cancel();
    _next = null;
    _deadline?.cancel();
    _deadline = null;
    _token?.cancel();
  }

  void suspend() {
    _foreground = false;
    _restart = false;
    _stop();
    state =
        PaymentResultState(PaymentResultPhase.unknown, booking: state.booking);
  }

  void detach() {
    // Stop immediately when the route goes away, even before Riverpod's
    // deferred autoDispose frame. Do not notify providers during tree disposal.
    _foreground = false;
    _restart = false;
    _stop();
  }

  void resume() {
    _foreground = true;
    if (_busy) {
      _restart = true;
      return;
    }
    unawaited(start());
  }

  void _resumeIfRequested() {
    if (mounted && _restart && _foreground && owner() != null) {
      _restart = false;
      unawaited(start());
    }
  }

  void invalidate() {
    _stop();
    _restart = false;
    _handoff = null;
    _journal = null;
    _verified = false;
    state = const PaymentResultState(PaymentResultPhase.signedOut);
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}

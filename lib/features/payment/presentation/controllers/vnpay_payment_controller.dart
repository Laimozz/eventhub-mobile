import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config/env_config.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/storage/cookie_storage.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../booking/data/booking_api_service.dart';
import '../../../booking/data/booking_repository_impl.dart';
import '../../../booking/domain/models/booking_detail.dart';
import '../../../booking/domain/repositories/booking_repository.dart';
import '../../../booking/presentation/controllers/ticket_selection_controller.dart';
import '../../data/payment_attempt_store.dart';
import '../../data/payment_repository.dart';
import '../../domain/models/payment_attempt.dart';

final paymentAttemptStoreProvider = Provider((ref) => PaymentAttemptStore(
    const PlatformCookieBackend(),
    EnvConfig.apiBaseUrl,
    const String.fromEnvironment('APP_ENV', defaultValue: 'development')));
final paymentNavigationPolicyProvider =
    Provider((ref) => PaymentNavigationPolicy());
final paymentRepositoryProvider = Provider((ref) =>
    PaymentRepository(BookingApiService(ref.watch(apiClientProvider))));
final vnpayPaymentControllerProvider =
    StateNotifierProvider<VnPayPaymentController, PaymentState>((ref) {
  int? owner() {
    final auth = ref.read(authControllerProvider);
    return auth.isAuthenticated && auth.user?.role == UserRole.customer
        ? auth.user!.id
        : null;
  }

  final controller = VnPayPaymentController(
      ref.watch(bookingRepositoryProvider),
      ref.watch(paymentRepositoryProvider),
      ref.watch(paymentAttemptStoreProvider),
      ref.watch(paymentNavigationPolicyProvider),
      owner,
      ref.watch(bookingClockProvider));
  ref.listen(authControllerProvider, (old, next) {
    if (old?.user?.id != next.user?.id ||
        old?.user?.role != next.user?.role ||
        old?.isAuthenticated != next.isAuthenticated) {
      controller.invalidate();
    }
  });
  ref.listen(
      sessionInvalidatedEventProvider, (_, __) => controller.invalidate());
  ref.listen(sessionExpiredEventProvider, (_, __) => controller.invalidate());
  ref.listen(sessionRecoveryEventProvider, (_, __) => controller.invalidate());
  return controller;
});

enum PaymentPhase {
  idle,
  checking,
  ready,
  starting,
  open,
  uncertain,
  returned,
  interrupted,
  blocked,
  error
}

class PaymentState {
  const PaymentState(
      {this.phase = PaymentPhase.idle,
      this.bookingId,
      this.booking,
      this.attempt,
      this.handoff,
      this.progress = 0,
      this.message});
  final PaymentPhase phase;
  final int? bookingId;
  final BookingDetail? booking;
  final PaymentAttempt? attempt;
  final PaymentReturn? handoff;
  final int progress;
  final String? message;
  bool get busy =>
      phase == PaymentPhase.checking || phase == PaymentPhase.starting;
  PaymentState phaseAs(PaymentPhase phase, {String? message, int? progress}) =>
      PaymentState(
          phase: phase,
          bookingId: bookingId,
          booking: booking,
          attempt: attempt,
          handoff: handoff,
          progress: progress ?? this.progress,
          message: message);
}

class VnPayPaymentController extends StateNotifier<PaymentState> {
  VnPayPaymentController(this.bookings, this.payments, this.store, this.policy,
      this.owner, this.clock)
      : super(const PaymentState());
  final BookingRepository bookings;
  final PaymentRepository payments;
  final PaymentAttemptStore store;
  final PaymentNavigationPolicy policy;
  final int? Function() owner;
  final DateTime Function() clock;
  int _generation = 0;
  bool _current(int generation, int user) =>
      mounted && generation == _generation && owner() == user;
  bool _eligible(BookingDetail b) =>
      b.status == BookingStatus.pending &&
      b.total.minorUnits > BigInt.zero &&
      b.expiredAt.isAfter(clock());
  void invalidate() {
    _generation++;
    state = const PaymentState();
    unawaited(store.clear().catchError((Object _) {
      // Fail closed on future reads; never log private storage content.
    }));
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  Future<void> load(int id) async {
    if (state.busy || state.phase == PaymentPhase.open) return;
    final user = owner();
    if (user == null || id <= 0 || id > 2147483647) {
      state = const PaymentState(
          phase: PaymentPhase.blocked,
          message: 'Đơn hàng hoặc phiên không hợp lệ.');
      return;
    }
    final generation = ++_generation;
    final handoff = state.handoff;
    state = PaymentState(phase: PaymentPhase.checking, bookingId: id);
    try {
      final saved = await store.read();
      if (!_current(generation, user)) return;
      if (saved != null && saved['userId'] != user) {
        await store.clear();
        if (!_current(generation, user)) return;
      }
      final active = saved != null && saved['userId'] == user;
      final target = active ? saved['bookingId'] as int : id;
      final b = await bookings.getBooking(target);
      if (!_current(generation, user)) return;
      state = PaymentState(
          bookingId: target,
          booking: b,
          handoff: handoff?.bookingId == target ? handoff : null,
          phase: active
              ? PaymentPhase.interrupted
              : _eligible(b)
                  ? PaymentPhase.ready
                  : PaymentPhase.blocked,
          message: active
              ? 'Đã có yêu cầu thanh toán. Chỉ kiểm tra đơn hiện có; không gửi lại. Kết quả chưa được xác minh.'
              : _eligible(b)
                  ? null
                  : 'Đơn không đủ điều kiện thanh toán VNPAY.');
    } catch (_) {
      if (_current(generation, user)) {
        state = PaymentState(
            bookingId: id,
            phase: PaymentPhase.error,
            message:
                'Không thể xác minh đơn hoặc dữ liệu khôi phục. Hãy kiểm tra lại.');
      }
    }
  }

  Future<void> start() async {
    if (state.phase != PaymentPhase.ready) return;
    final user = owner(), id = state.bookingId;
    if (user == null || id == null) return;
    final generation = ++_generation;
    state = state.phaseAs(PaymentPhase.starting);
    var recorded = false;
    try {
      // Every explicit initiation rechecks authoritative ownership/status.
      final b = await bookings.getBooking(id);
      if (!_current(generation, user)) return;
      if (!_eligible(b)) {
        state = PaymentState(
            bookingId: id,
            booking: b,
            phase: PaymentPhase.blocked,
            message: 'Trạng thái hoặc hạn thanh toán đã thay đổi.');
        return;
      }
      recorded = true;
      await store.save(user, id); // Durable uncertain marker BEFORE POST.
      if (!_current(generation, user)) return;
      final attempt = await payments.start(id);
      if (!_current(generation, user)) return;
      if (attempt.bookingId != id ||
          !policy.gateway(attempt.url, initial: true) ||
          !attempt.expiredAt.isAfter(clock()) ||
          attempt.expiredAt.isAfter(b.expiredAt)) {
        throw const FormatException('Invalid payment initiation response');
      }
      final uri = Uri.parse(attempt.url);
      if (uri.queryParametersAll['vnp_TxnRef']?.length != 1 ||
          uri.queryParameters['vnp_TxnRef'] != attempt.transactionId) {
        throw const FormatException('Payment transaction mismatch');
      }
      await store.save(user, id,
          paymentId: attempt.paymentId, transactionId: attempt.transactionId);
      if (!_current(generation, user)) return;
      state = PaymentState(
          phase: PaymentPhase.open,
          bookingId: id,
          booking: b,
          attempt: attempt);
    } catch (_) {
      if (_current(generation, user)) {
        state = state.phaseAs(
            recorded ? PaymentPhase.uncertain : PaymentPhase.error,
            message: recorded
                ? 'Kết quả yêu cầu chưa được xác minh. Không gửi lại; kiểm tra đơn hiện có.'
                : 'Không thể kiểm tra đơn. Chưa gửi yêu cầu thanh toán.');
      }
    }
  }

  bool navigate(String raw) {
    final attempt = state.attempt;
    if (state.phase != PaymentPhase.open ||
        attempt == null ||
        owner() == null) {
      return false;
    }
    if (policy.isReturn(raw)) {
      final query = policy.returnQuery(raw, attempt.transactionId);
      if (query == null) {
        interrupt('Return không khớp giao dịch; cần xác minh.');
        return false;
      }
      state = PaymentState(
          phase: PaymentPhase.returned,
          bookingId: attempt.bookingId,
          booking: state.booking,
          attempt: attempt,
          handoff: PaymentReturn(attempt.bookingId, attempt.paymentId,
              attempt.transactionId, query),
          message:
              'Đã nhận phản hồi chuyển hướng. Đang chờ máy chủ xác minh kết quả.');
      return false;
    }
    if (policy.gateway(raw)) return true;
    interrupt(
        'Điều hướng ngoài cổng được phép đã bị chặn. Kiểm tra đơn hiện có.');
    return false;
  }

  void progress(int value) {
    if (state.phase == PaymentPhase.open) {
      state = state.phaseAs(PaymentPhase.open, progress: value.clamp(0, 100));
    }
  }

  void consumeVerifiedReturn(PaymentReturn handoff) {
    if (!identical(state.handoff, handoff)) return;
    // Once backend accepts the callback, subsequent visits use booking GET.
    state = PaymentState(
        phase: state.phase,
        bookingId: state.bookingId,
        booking: state.booking,
        attempt: state.attempt,
        progress: state.progress,
        message: state.message);
  }

  void interrupt(
      [String message =
          'Đã đóng cửa sổ thanh toán. Không hủy giao dịch; kết quả chưa xác minh.']) {
    if (state.phase == PaymentPhase.idle) return;
    _generation++;
    state = state.phaseAs(PaymentPhase.interrupted, message: message);
  }

  void detach() {
    final generation = _generation;
    scheduleMicrotask(() {
      if (mounted &&
          generation == _generation &&
          (state.phase == PaymentPhase.open || state.busy)) {
        interrupt();
      }
    });
  }
}

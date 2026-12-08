import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../core/errors/exceptions.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/admin_events_repository_impl.dart';
import '../../domain/models/admin_event_review.dart';
import 'admin_pending_events_controller.dart';

final adminReviewProvider = NotifierProvider.autoDispose
    .family<AdminReviewController, AsyncValue<AdminReviewDetail?>, int>(
        AdminReviewController.new);

class AdminReviewController
    extends AutoDisposeFamilyNotifier<AsyncValue<AdminReviewDetail?>, int> {
  int _generation = 0;
  late int _id;
  CancelToken? _token;
  Future<void> ready = Future.value();
  @override
  AsyncValue<AdminReviewDetail?> build(int arg) {
    _id = arg;
    final auth = ref.watch(authControllerProvider
        .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    final gen = ++_generation;
    _token?.cancel();
    ref.onDispose(() {
      _generation++;
      _token?.cancel();
    });
    ready = Future.value();
    if (!auth.$1 || auth.$3 != UserRole.admin) return const AsyncData(null);
    ready = Future.microtask(() async {
      if (gen == _generation) await _load(gen);
    });
    return const AsyncLoading();
  }

  Future<void> _load(int gen) async {
    final owner = ref.read(authControllerProvider).user?.id;
    final epoch = ref.read(apiClientProvider).session?.epoch;
    bool current() =>
        gen == _generation &&
        adminEventsAllowed(ref.read(authControllerProvider)) &&
        ref.read(authControllerProvider).user?.id == owner &&
        ref.read(apiClientProvider).session?.epoch == epoch;
    _token?.cancel();
    try {
      final detail = await ref
          .read(adminEventsRepositoryProvider)
          .detail(_id, cancelToken: _token = CancelToken());
      if (current()) state = AsyncData(detail);
    } catch (e, st) {
      if (current()) state = AsyncError(e, st);
    }
  }

  Future<void> refresh() async {
    if (!adminEventsAllowed(ref.read(authControllerProvider))) return;
    final gen = ++_generation;
    state = const AsyncLoading();
    ready = _load(gen);
    await ready;
  }
}

enum ReviewPhase {
  idle,
  submitting,
  confirmed,
  failed,
  conflict,
  blocked,
  unknown
}

class ReviewAction {
  const ReviewAction(
      {this.phase = ReviewPhase.idle,
      this.reason = '',
      this.message,
      this.result,
      this.submittedDetail});
  final ReviewPhase phase;
  final String reason;
  final String? message;
  final AdminReviewResult? result;
  final AdminReviewDetail? submittedDetail;
}

/// Session-owned action state deliberately outlives disposable read screens.
/// No disk cache of event/organizer data. Restart recovery is a separate gate;
/// this event-review workflow never schedules a retry or background mutation.
final adminReviewActionsProvider =
    NotifierProvider<AdminReviewActions, Map<int, ReviewAction>>(
        AdminReviewActions.new);

class AdminReviewActions extends Notifier<Map<int, ReviewAction>> {
  int _generation = 0;
  final _tokens = <CancelToken>{};
  @override
  Map<int, ReviewAction> build() {
    ref.watch(authControllerProvider
        .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    _generation++;
    for (final token in _tokens) {
      token.cancel();
    }
    _tokens.clear();
    ref.onDispose(() {
      _generation++;
      for (final token in _tokens) {
        token.cancel();
      }
      _tokens.clear();
    });
    return const {};
  }

  ReviewAction action(int id) => state[id] ?? const ReviewAction();
  void _put(int id, ReviewAction value) =>
      state = Map.unmodifiable({...state, id: value});
  bool _loaded(AdminReviewDetail detail) =>
      adminEventsAllowed(ref.read(authControllerProvider)) &&
      detail.pending &&
      identical(ref.read(adminReviewProvider(detail.id)).asData?.value, detail);
  bool canSubmit(AdminReviewDetail detail) =>
      _loaded(detail) &&
      [ReviewPhase.idle, ReviewPhase.failed, ReviewPhase.conflict]
          .contains(action(detail.id).phase);
  void reason(int id, String value) {
    if (!adminEventsAllowed(ref.read(authControllerProvider))) return;
    final old = action(id);
    if ([ReviewPhase.submitting, ReviewPhase.confirmed].contains(old.phase)) {
      return;
    }
    _put(
        id,
        ReviewAction(
            phase: old.phase,
            reason: value,
            message: old.message,
            submittedDetail: old.submittedDetail));
  }

  /// Called only after explicit acknowledgement of a freshly fetched revision.
  bool reopen(AdminReviewDetail detail) {
    final old = action(detail.id);
    if (!_loaded(detail) ||
        identical(old.submittedDetail, detail) ||
        ![ReviewPhase.unknown, ReviewPhase.blocked].contains(old.phase)) {
      return false;
    }
    _put(
        detail.id,
        ReviewAction(
            reason: old.reason,
            message: old.phase == ReviewPhase.unknown
                ? 'Yêu cầu trước vẫn chưa xác định. Chỉ gửi quyết định mới sau khi kiểm tra và xác nhận lại.'
                : null));
    return true;
  }

  Future<void> submit(AdminReviewDetail detail, {required bool reject}) async {
    if (!canSubmit(detail)) return;
    final old = action(detail.id);
    final reason = reject ? old.reason.trim() : null;
    if (reason != null && rejectionError(reason) != null) {
      _put(detail.id,
          ReviewAction(reason: old.reason, message: rejectionError(reason)));
      return;
    }
    final gen = _generation;
    final owner = ref.read(authControllerProvider).user!.id;
    final epoch = ref.read(apiClientProvider).session?.epoch;
    final token = CancelToken();
    _tokens.add(token);
    bool current() =>
        gen == _generation &&
        adminEventsAllowed(ref.read(authControllerProvider)) &&
        ref.read(authControllerProvider).user?.id == owner &&
        ref.read(apiClientProvider).session?.epoch == epoch;
    _put(
        detail.id,
        ReviewAction(
            phase: ReviewPhase.submitting,
            reason: old.reason,
            submittedDetail: detail));
    try {
      final result = await ref.read(adminEventsRepositoryProvider).decide(
          detail.id, detail.version,
          reason: reason, cancelToken: token);
      if (!current()) return;
      if (result.reviewedBy != owner) {
        throw const FormatException('Mismatched decision owner');
      }
      _put(detail.id,
          ReviewAction(phase: ReviewPhase.confirmed, result: result));
      ref.read(adminQueueRevisionProvider.notifier).state++;
    } catch (e) {
      if (!current()) return;
      var phase = ReviewPhase.unknown;
      var message =
          'Kết quả chưa xác định; cần kiểm tra trên hệ thống quản trị. Không tự gửi lại yêu cầu.';
      if (e is ServerException && e.status < 500) {
        phase = ReviewPhase.blocked;
        message = switch (e.status) {
          400 => e.errors.containsKey('reason')
              ? 'Lý do không hợp lệ. Nhập nội dung từ 1 đến 255 ký tự.'
              : 'Dữ liệu không hợp lệ. Kiểm tra lý do và phiên bản hồ sơ.',
          401 =>
            'Phiên chưa được xác thực. Hãy tải lại hồ sơ hoặc đăng nhập lại.',
          403 => 'Bạn không có quyền thực hiện quyết định này.',
          404 => 'Không tìm thấy sự kiện. Chưa có xác nhận quyết định.',
          409 => e.code == 'EVENT_NOT_PENDING'
              ? 'Sự kiện không còn chờ duyệt. Không xác định được quyết định từ phản hồi này.'
              : 'Hồ sơ đã thay đổi. Đọc lại phiên bản mới và xác nhận lại.',
          _ => 'Yêu cầu không được chấp nhận. Hãy tải lại hồ sơ.',
        };
        if (e.status == 400) phase = ReviewPhase.failed;
        if (e.status == 409 && e.code != 'EVENT_NOT_PENDING') {
          phase = ReviewPhase.conflict;
        }
      }
      _put(
          detail.id,
          ReviewAction(
              phase: phase,
              reason: old.reason,
              message: message,
              submittedDetail: detail));
      if (phase != ReviewPhase.failed) {
        // GET only; action state remains UNKNOWN even if detail is now404/409.
        ref.invalidate(adminReviewProvider(detail.id));
        ref.read(adminQueueRevisionProvider.notifier).state++;
      }
    } finally {
      _tokens.remove(token);
    }
  }
}

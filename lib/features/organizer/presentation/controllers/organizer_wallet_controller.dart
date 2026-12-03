import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../data/organizer_wallet_repository_impl.dart';
import '../../data/withdrawal_operation_store.dart';
import '../../domain/models/organizer_wallet.dart';
import '../../domain/models/withdrawal_request.dart';
import '../../domain/models/withdrawal_operation.dart';

enum WithdrawalOutcome {
  idle,
  preparing,
  submitting,
  accepted,
  rejected,
  unknown
}

class OrganizerWalletState {
  const OrganizerWalletState(
      {this.wallet,
      this.history = const [],
      this.loading = false,
      this.error,
      this.outcome = WithdrawalOutcome.idle,
      this.receipt,
      this.message,
      this.fields = const {},
      this.reconciled = false,
      this.operation});
  final OrganizerWallet? wallet;
  final List<WithdrawalRequest> history;
  final bool loading, reconciled;
  final String? error, message;
  final Map<String, String> fields;
  final WithdrawalOutcome outcome;
  final WithdrawalRequest? receipt;
  final WithdrawalOperation? operation;
  bool get canSubmit =>
      wallet != null &&
      !loading &&
      error == null &&
      outcome == WithdrawalOutcome.idle;
  bool get canReplay =>
      wallet != null &&
      !loading &&
      error == null &&
      outcome == WithdrawalOutcome.unknown &&
      operation != null &&
      !operation!.terminal;
}

final organizerWalletControllerProvider =
    NotifierProvider<OrganizerWalletController, OrganizerWalletState?>(
        OrganizerWalletController.new);

class OrganizerWalletController extends Notifier<OrganizerWalletState?> {
  int _generation = 0, _loadRevision = 0;
  CancelToken? _readToken, _postToken;
  bool _submitting = false;
  Future<void> ready = Future.value();
  @override
  OrganizerWalletState? build() {
    final identity = ref.watch(authControllerProvider
        .select((a) => (a.isAuthenticated, a.user?.id, a.user?.role)));
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    final gen = ++_generation;
    _loadRevision++;
    _readToken?.cancel();
    _postToken?.cancel();
    _submitting = false;
    ref.onDispose(() {
      _generation++;
      _readToken?.cancel();
      _postToken?.cancel();
    });
    if (!identity.$1 || identity.$3 != UserRole.organizer) {
      ready = Future.value();
      return null;
    }
    ready = Future.microtask(() async {
      if (gen == _generation) await refresh();
    });
    return const OrganizerWalletState(loading: true);
  }

  bool _current(int gen, int? id, int? epoch) =>
      gen == _generation &&
      ref.read(authControllerProvider).isAuthenticated &&
      ref.read(authControllerProvider).user?.id == id &&
      ref.read(authControllerProvider).user?.role == UserRole.organizer &&
      ref.read(apiClientProvider).session?.epoch == epoch;

  OrganizerWalletState _snapshot(
      OrganizerWalletState previous, WithdrawalOperation? op,
      {bool loading = false,
      String? error,
      OrganizerWallet? wallet,
      List<WithdrawalRequest>? history,
      bool reconciled = false}) {
    final outcome = op == null
        ? WithdrawalOutcome.idle
        : switch (op.state) {
            WithdrawalOperationState.succeeded => WithdrawalOutcome.accepted,
            WithdrawalOperationState.rejected => WithdrawalOutcome.rejected,
            _ => WithdrawalOutcome.unknown,
          };
    return OrganizerWalletState(
        wallet: wallet ?? previous.wallet,
        history: history ?? previous.history,
        loading: loading,
        error: error,
        outcome: outcome,
        operation: op,
        receipt: op?.receipt,
        reconciled: reconciled,
        message: switch (outcome) {
          WithdrawalOutcome.accepted =>
            'Đã tạo yêu cầu #${op!.receipt!.id}. Đây chưa phải xác nhận chuyển tiền.',
          WithdrawalOutcome.rejected =>
            op!.data['errorCode'] == 'INSUFFICIENT_BALANCE'
                ? 'Số dư khả dụng không đủ. Yêu cầu đã bị từ chối.'
                : 'Yêu cầu đã bị từ chối do số tiền không hợp lệ.',
          WithdrawalOutcome.unknown =>
            'Chưa xác định kết quả yêu cầu. Hãy đối soát kết quả; không tạo yêu cầu thay thế.',
          _ => null,
        });
  }

  /// Restore before enabling submit. History is never evidence for an operation.
  Future<void> refresh() async {
    if (_submitting || state == null) return;
    final before = state!;
    final gen = _generation, revision = ++_loadRevision;
    final id = ref.read(authControllerProvider).user!.id,
        epoch = ref.read(apiClientProvider).session?.epoch;
    bool current() => _current(gen, id, epoch) && revision == _loadRevision;
    _readToken?.cancel();
    final token = _readToken = CancelToken();
    state = OrganizerWalletState(
        wallet: before.wallet,
        history: before.history,
        loading: true,
        outcome: before.outcome,
        operation: before.operation,
        receipt: before.receipt,
        message: before.message);
    final store = ref.read(withdrawalOperationStoreProvider);
    WithdrawalOperation? op;
    try {
      op = await store.read(id);
      if (!current()) return;
      if (op != null && !op.terminal) {
        try {
          final result = await ref
              .read(organizerWalletRepositoryProvider)
              .operation(op.key, cancelToken: token);
          if (!current()) return;
          if (result.key != op.key) {
            throw const FormatException('Mismatched operation');
          }
          op = await store.update(
              op,
              result.receipt != null
                  ? WithdrawalOperationState.succeeded
                  : WithdrawalOperationState.rejected,
              current,
              receipt: result.receipt,
              errorCode: result.errorCode);
        } catch (_) {
          // 404/auth/network/conflict/storage failure is not proof of financial failure.
          if (!current()) return;
        }
      }
    } catch (_) {
      if (!current()) return;
      state = OrganizerWalletState(
          wallet: before.wallet,
          history: before.history,
          outcome: WithdrawalOutcome.unknown,
          error:
              'Không đọc được nhật ký yêu cầu an toàn. Không gửi yêu cầu mới; hãy thử đối soát lại hoặc liên hệ hỗ trợ.');
      return;
    }
    if (!current()) return;
    state = _snapshot(before, op, loading: true);
    try {
      final repo = ref.read(organizerWalletRepositoryProvider);
      final values = await Future.wait<Object>(
          [repo.wallet(cancelToken: token), repo.history(cancelToken: token)]);
      if (!current()) return;
      state = _snapshot(before, op,
          wallet: values[0] as OrganizerWallet,
          history: values[1] as List<WithdrawalRequest>,
          reconciled: true);
    } catch (e) {
      if (!current()) return;
      state = _snapshot(before, op,
          error: e is ServerException && e.status == 403
              ? 'Tài khoản không có quyền truy cập ví.'
              : 'Không tải được ví và lịch sử. Vui lòng thử lại.');
    }
  }

  /// replayConfirmed is only supplied after the dedicated same-intent UI dialog.
  Future<bool> submit(WithdrawalDraft input,
      {bool replayConfirmed = false}) async {
    final before = state;
    final replay = replayConfirmed && before?.canReplay == true;
    if (replayConfirmed && !replay) return false;
    if (_submitting || before == null || (!replay && !before.canSubmit)) {
      return false;
    }
    final draft = WithdrawalDraft(
        input.amount,
        stripWithdrawalField(input.bankName),
        stripWithdrawalField(input.accountNumber));
    // A replay may exceed the now-debited balance; the original result is authoritative.
    final errors =
        draft.validate(replay ? draft.amount : before.wallet!.availableBalance);
    if (errors.isNotEmpty) {
      state = OrganizerWalletState(
          wallet: before.wallet,
          history: before.history,
          fields: errors,
          outcome: before.outcome,
          operation: before.operation,
          message: before.message);
      return false;
    }
    final gen = _generation;
    final id = ref.read(authControllerProvider).user!.id,
        epoch = ref.read(apiClientProvider).session?.epoch;
    bool current() => _current(gen, id, epoch);
    if (!current()) return false;
    final store = ref.read(withdrawalOperationStoreProvider);
    final repo = ref.read(organizerWalletRepositoryProvider);
    _submitting = true;
    _loadRevision++;
    _readToken?.cancel();
    final token = _postToken = CancelToken();
    state = OrganizerWalletState(
        wallet: before.wallet,
        history: before.history,
        outcome: WithdrawalOutcome.preparing,
        operation: before.operation);
    WithdrawalOperation? op;
    var accepted = false;
    try {
      if (replay) {
        op = before.operation!;
        if (!await store.matches(op, draft)) {
          if (current()) {
            state = OrganizerWalletState(
                wallet: before.wallet,
                history: before.history,
                outcome: WithdrawalOutcome.unknown,
                operation: op,
                message:
                    'Thông tin không khớp yêu cầu gốc. Hãy nhập lại đúng số tiền, ngân hàng và tài khoản.');
          }
          return false;
        }
        op = await store.update(
            op, WithdrawalOperationState.submitting, current);
      } else {
        op = await store.prepare(id, draft, current);
      }
      if (!current()) return false;
      state = OrganizerWalletState(
          wallet: before.wallet,
          history: before.history,
          outcome: WithdrawalOutcome.submitting,
          operation: op);
      final receipt =
          await repo.submit(draft, idempotencyKey: op.key, cancelToken: token);
      if (!current()) return false;
      op = await store.update(op, WithdrawalOperationState.succeeded, current,
          receipt: receipt);
      if (!current()) return false;
      accepted = true;
      state = _snapshot(before, op);
    } catch (e) {
      if (!current()) return false;
      // Only W-02's persisted terminal business errors establish rejection.
      final rejected = e is ServerException &&
          e.status == 400 &&
          const ['INVALID_AMOUNT', 'INSUFFICIENT_BALANCE'].contains(e.code);
      if (op != null) {
        try {
          op = await store.update(
              op,
              rejected
                  ? WithdrawalOperationState.rejected
                  : WithdrawalOperationState.unknown,
              current,
              errorCode: rejected ? e.code : null);
        } catch (_) {/* Keep durable submitting record for GET recovery. */}
      }
      if (!current()) return false;
      state = op == null
          ? OrganizerWalletState(
              wallet: before.wallet,
              history: before.history,
              outcome: WithdrawalOutcome.unknown,
              error:
                  'Không lưu được nhật ký an toàn. Yêu cầu chưa được gửi; hãy đối soát lại trước khi tiếp tục.')
          : _snapshot(before, op);
    } finally {
      if (gen == _generation) _submitting = false;
    }
    if (current() && op != null) await refresh();
    return accepted;
  }

  Future<void> beginAnother() async {
    final before = state;
    if (_submitting ||
        before == null ||
        !before.reconciled ||
        before.operation?.terminal != true) {
      return;
    }
    final gen = _generation, id = ref.read(authControllerProvider).user!.id;
    final epoch = ref.read(apiClientProvider).session?.epoch;
    bool current() => _current(gen, id, epoch);
    _submitting = true;
    state = _snapshot(before, before.operation, loading: true);
    try {
      final cleared = await ref
          .read(withdrawalOperationStoreProvider)
          .clearMatching(before.operation!, current);
      if (current() && cleared) {
        state = OrganizerWalletState(
            wallet: before.wallet, history: before.history, reconciled: true);
      } else if (current()) {
        state = _snapshot(before, before.operation,
            error: 'Nhật ký đã thay đổi. Vui lòng đối soát lại.');
      }
    } catch (_) {
      if (current()) {
        state = _snapshot(before, before.operation,
            error: 'Không thể kết thúc yêu cầu an toàn. Vui lòng thử lại.');
      }
    } finally {
      if (gen == _generation) _submitting = false;
    }
  }
}

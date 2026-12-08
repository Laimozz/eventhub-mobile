import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../../statistics/presentation/controllers/admin_statistics_controller.dart'
    as statistics;
import '../../data/admin_withdrawals_repository_impl.dart';
import '../../data/admin_withdrawal_uncertainty_store.dart';
import '../../domain/models/admin_withdrawal.dart';
import 'admin_withdrawals_controller.dart';
import 'admin_withdrawal_detail_controller.dart';

enum WithdrawalActionPhase {
  restoring,
  ready,
  submitting,
  unknown,
  blocked,
  terminal
}

class WithdrawalActionState {
  const WithdrawalActionState(this.phase, [this.message]);
  final WithdrawalActionPhase phase;
  final String? message;
}

final adminWithdrawalActionProvider =
    NotifierProvider.family<AdminWithdrawalActions, WithdrawalActionState, int>(
        AdminWithdrawalActions.new);

/// Non-autoDispose: leaving a detail route cannot release its mutation lock.
class AdminWithdrawalActions
    extends FamilyNotifier<WithdrawalActionState, int> {
  int _generation = 0;
  late int _id;
  Future<void> ready = Future.value();
  AdminWithdrawalMarker? _marker;
  bool _reconciling = false;
  @override
  WithdrawalActionState build(int arg) {
    _id = arg;
    ref.watch(authControllerProvider
        .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    final gen = ++_generation;
    _marker = null;
    _reconciling = false;
    ref.onDispose(() => _generation++);
    ready = Future.microtask(() async {
      if (gen != _generation || !withdrawalsAllowed(ref)) return;
      final owner = ref.read(authControllerProvider).user!.id;
      final epoch = ref.read(apiClientProvider).session?.epoch;
      try {
        final marker = await ref
            .read(adminWithdrawalUncertaintyStoreProvider)
            .read(owner, arg);
        if (!_current(gen, owner, epoch)) return;
        _marker = marker;
        state = WithdrawalActionState(marker == null
            ? WithdrawalActionPhase.ready
            : WithdrawalActionPhase.unknown);
        if (marker != null) await reconcile();
      } catch (_) {
        if (_current(gen, owner, epoch)) {
          state = const WithdrawalActionState(WithdrawalActionPhase.blocked,
              'Không đọc được nhật ký an toàn. Thao tác bị khóa; cần kiểm tra lưu trữ và đối soát.');
        }
      }
    });
    return const WithdrawalActionState(WithdrawalActionPhase.restoring);
  }

  bool _current(int gen, int owner, int? epoch) =>
      gen == _generation &&
      withdrawalsAllowed(ref) &&
      ref.read(authControllerProvider).user?.id == owner &&
      ref.read(apiClientProvider).session?.epoch == epoch;
  bool canSubmit(AdminWithdrawal item) =>
      withdrawalsAllowed(ref) &&
      item.id == _id &&
      item.pending &&
      state.phase == WithdrawalActionPhase.ready &&
      identical(
          ref.read(adminWithdrawalDetailProvider(_id)).asData?.value, item);

  Future<void> submit(AdminWithdrawal item,
      {required bool approve, required String value}) async {
    if (!canSubmit(item) || withdrawalFieldError(value) != null) return;
    final gen = _generation, owner = ref.read(authControllerProvider).user!.id;
    final epoch = ref.read(apiClientProvider).session?.epoch;
    final store = ref.read(adminWithdrawalUncertaintyStoreProvider);
    state = const WithdrawalActionState(WithdrawalActionPhase.submitting);
    try {
      final marker = await store.prepare(
          owner, _id, approve, () => _current(gen, owner, epoch));
      if (!_current(gen, owner, epoch)) return;
      _marker = marker;
    } catch (_) {
      if (_current(gen, owner, epoch)) {
        state = const WithdrawalActionState(WithdrawalActionPhase.blocked,
            'Không xác nhận được lưu nhật ký an toàn. Chưa gửi quyết định; thao tác bị khóa.');
      }
      return;
    }
    try {
      final result = await ref
          .read(adminWithdrawalsRepositoryProvider)
          .decide(_id, approve: approve, value: value.trim());
      if (!_current(gen, owner, epoch)) return;
      // Re-check even custom repository implementations, not just HTTP decoding.
      if (result.id != _id ||
          result.amount != item.amount ||
          result.organizerId != item.organizerId ||
          result.processedBy != owner ||
          result.status != (approve ? 'APPROVED' : 'REJECTED') ||
          (approve
              ? !result.recordedTransfer ||
                  result.transactionCode != value.trim()
              : result.rejectReason != value.trim())) {
        throw const FormatException('Unconfirmed financial decision');
      }
      await store.resolve(_marker!);
      if (!_current(gen, owner, epoch)) return;
      _marker = null;
      state = const WithdrawalActionState(WithdrawalActionPhase.terminal,
          'Backend đã xác nhận quyết định. Đang tải lại dữ liệu.');
      _refresh();
    } catch (e) {
      if (!_current(gen, owner, epoch)) return;
      state = WithdrawalActionState(
          WithdrawalActionPhase.unknown, withdrawalError(e));
      // Even a rejection response does not silently discard a durable intent.
      await reconcile();
    }
  }

  Future<void> reconcile() async {
    if (_reconciling ||
        !withdrawalsAllowed(ref) ||
        state.phase == WithdrawalActionPhase.submitting ||
        state.phase == WithdrawalActionPhase.restoring) {
      return;
    }
    final gen = _generation, owner = ref.read(authControllerProvider).user!.id;
    final epoch = ref.read(apiClientProvider).session?.epoch;
    _reconciling = true;
    try {
      final store = ref.read(adminWithdrawalUncertaintyStoreProvider);
      final marker = await store.read(owner, _id);
      if (!_current(gen, owner, epoch)) return;
      _marker = marker;
      if (marker == null) {
        if (state.phase == WithdrawalActionPhase.blocked) {
          return; // No unsafe reset after an uncertain storage failure.
        }
        return;
      }
      final result =
          await ref.read(adminWithdrawalsRepositoryProvider).detail(_id);
      if (!_current(gen, owner, epoch)) return;
      if (result.id != _id) {
        throw const FormatException('Mismatched reconciliation');
      }
      if (result.terminal) {
        await store.resolve(marker);
        if (!_current(gen, owner, epoch)) return;
        _marker = null;
        state = const WithdrawalActionState(WithdrawalActionPhase.terminal,
            'Đã đối chiếu trạng thái kết thúc từ backend. Không suy diễn người thực hiện quyết định trước đó.');
        _refresh();
      } else {
        state = WithdrawalActionState(WithdrawalActionPhase.unknown,
            '${state.message ?? ''}\nKết quả thao tác trước chưa xác định. PENDING không chứng minh yêu cầu đã thất bại. Cần đối soát bên ngoài trước thao tác mới; ứng dụng không gửi lại.');
      }
    } catch (e) {
      if (_current(gen, owner, epoch)) {
        state = WithdrawalActionState(
            WithdrawalActionPhase.unknown, withdrawalError(e));
      }
    } finally {
      if (_current(gen, owner, epoch)) _reconciling = false;
    }
  }

  void _refresh() {
    ref.invalidate(adminWithdrawalsProvider);
    ref.invalidate(adminWithdrawalDetailProvider(_id));
    ref.invalidate(statistics.adminOverviewProvider);
    ref.invalidate(statistics.adminMonthlyProvider);
    ref.invalidate(statistics.adminStatusesProvider);
    ref.invalidate(statistics.adminCategoriesProvider);
  }
}

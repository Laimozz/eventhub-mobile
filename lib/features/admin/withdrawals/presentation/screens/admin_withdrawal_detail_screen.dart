import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/utils/currency_formatter.dart';
import '../../../../../core/utils/date_time_formatter.dart';
import '../../../../../core/widgets/app_button.dart';
import '../../../../../core/widgets/app_text_field.dart';
import '../../../../../core/widgets/confirmation_dialog.dart';
import '../../../../../core/widgets/error_state_widget.dart';
import '../../../../../core/widgets/loading_indicator.dart';
import '../../../../../core/widgets/status_badge.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../domain/models/admin_withdrawal.dart';
import '../controllers/admin_withdrawals_controller.dart';
import '../controllers/admin_withdrawal_detail_controller.dart';
import '../controllers/admin_withdrawal_action_controller.dart';

class AdminWithdrawalDetailScreen extends ConsumerStatefulWidget {
  const AdminWithdrawalDetailScreen({super.key, required this.requestId});
  final int requestId;
  @override
  ConsumerState<AdminWithdrawalDetailScreen> createState() => _DetailState();
}

class _DetailState extends ConsumerState<AdminWithdrawalDetailScreen>
    with WidgetsBindingObserver {
  bool revealed = false;
  Object? _owner;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final actions =
          ref.read(adminWithdrawalActionProvider(widget.requestId).notifier);
      await actions.ready;
      if (mounted) await actions.reconcile();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AdminWithdrawalDetailScreen old) {
    super.didUpdateWidget(old);
    if (old.requestId != widget.requestId) revealed = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() => revealed = false);
    ref.read(adminWithdrawalsForegroundProvider.notifier).state =
        state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      ref
          .read(adminWithdrawalActionProvider(widget.requestId).notifier)
          .reconcile();
    }
  }

  Future<void> refresh() async {
    setState(() => revealed = false);
    ref.invalidate(adminWithdrawalDetailProvider(widget.requestId));
    await ref
        .read(adminWithdrawalActionProvider(widget.requestId).notifier)
        .reconcile();
  }

  void open(AdminWithdrawal item, bool approve) {
    setState(() => revealed = false);
    showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _DecisionForm(item: item, approve: approve));
  }

  @override
  Widget build(BuildContext context) {
    if (ModalRoute.of(context)?.isCurrent == false) revealed = false;
    final auth = ref.watch(authControllerProvider);
    final owner = (auth.isAuthenticated, auth.user?.id, auth.user?.role);
    if (_owner != owner) {
      revealed = false;
      _owner = owner;
    }
    if (!auth.isAuthenticated || auth.user?.role != UserRole.admin) {
      return const SizedBox.shrink();
    }
    final data = ref.watch(adminWithdrawalDetailProvider(widget.requestId));
    final action = ref.watch(adminWithdrawalActionProvider(widget.requestId));
    final actions =
        ref.read(adminWithdrawalActionProvider(widget.requestId).notifier);
    return SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Yêu cầu #WD-${widget.requestId}',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: AppSpacing.md),
          AppButton(
              label: 'Tải lại để đối chiếu',
              variant: AppButtonVariant.outlined,
              onPressed: refresh),
          const SizedBox(height: AppSpacing.md),
          if (action.message != null)
            Semantics(liveRegion: true, child: Text(action.message!)),
          data.when(
              loading: () => const LoadingIndicator(),
              error: (e, _) => ErrorStateWidget(
                  message: withdrawalError(e), onRetry: refresh),
              data: (item) => item == null
                  ? const Text('Dữ liệu tạm ẩn.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                          StatusBadge(
                              label: withdrawalStatusLabel(item.status),
                              tone: item.pending
                                  ? StatusTone.warning
                                  : StatusTone.neutral),
                          const SizedBox(height: AppSpacing.md),
                          Text(item.organizerName,
                              style: Theme.of(context).textTheme.titleMedium),
                          Text(item.organizerEmail),
                          Text(formatVnd(item.amount),
                              style: Theme.of(context).textTheme.headlineSmall),
                          Text(
                              'Yêu cầu: ${formatGmt7(item.requestedAt)} GMT+7'),
                          Card(
                              child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Text(item.bankName),
                                        Text(revealed
                                            ? item.accountNumber ??
                                                'Không có dữ liệu'
                                            : 'Số tài khoản: ••••••••'),
                                        const SizedBox(height: AppSpacing.sm),
                                        AppButton(
                                            label: revealed
                                                ? 'Ẩn số tài khoản'
                                                : 'Xem số tài khoản',
                                            variant: AppButtonVariant.text,
                                            onPressed:
                                                item.accountNumber == null
                                                    ? null
                                                    : () => setState(() =>
                                                        revealed = !revealed)),
                                      ]))),
                          if (item.processedAt != null)
                            Text(
                                'Xử lý: ${formatGmt7(item.processedAt!)} GMT+7'),
                          if (item.processedBy != null)
                            Text('Người xử lý: #${item.processedBy}'),
                          if (item.rejectReason != null)
                            Text('Lý do: ${item.rejectReason}'),
                          if (item.transactionCode != null)
                            Text('Mã giao dịch: ${item.transactionCode}'),
                          if (item.recordedTransfer)
                            const Text(
                                'Backend đã ghi nhận chuyển khoản. Đây không phải xác minh thanh toán từ ngân hàng.'),
                          for (final payout in item.payouts)
                            Card(
                                child: Padding(
                                    padding:
                                        const EdgeInsets.all(AppSpacing.md),
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Text(
                                              'Chi trả #${payout.id}: ${payout.status}'),
                                          Text(formatVnd(payout.amount)),
                                          Text(
                                              'Khởi tạo: ${formatGmt7(payout.initiatedAt)} GMT+7'),
                                          if (payout.completedAt != null)
                                            Text(
                                                'Hoàn tất ghi nhận: ${formatGmt7(payout.completedAt!)} GMT+7'),
                                          if (payout.transactionCode != null)
                                            Text(
                                                'Mã giao dịch: ${payout.transactionCode}'),
                                          if (payout.failureReason != null)
                                            Text(
                                                'Lý do: ${payout.failureReason}'),
                                        ]))),
                          if (item.pending) ...[
                            const Text(
                                'Chỉ xác nhận sau khi đã đối chiếu chuyển khoản bên ngoài. Ứng dụng không thực hiện chuyển tiền.'),
                            const SizedBox(height: AppSpacing.md),
                            AppButton(
                                label: 'Ghi nhận chuyển khoản',
                                onPressed: actions.canSubmit(item)
                                    ? () => open(item, true)
                                    : null),
                            const SizedBox(height: AppSpacing.sm),
                            AppButton(
                                label: 'Từ chối yêu cầu',
                                variant: AppButtonVariant.destructive,
                                onPressed: actions.canSubmit(item)
                                    ? () => open(item, false)
                                    : null),
                          ],
                        ])),
        ]));
  }
}

class _DecisionForm extends ConsumerStatefulWidget {
  const _DecisionForm({required this.item, required this.approve});
  final AdminWithdrawal item;
  final bool approve;
  @override
  ConsumerState<_DecisionForm> createState() => _DecisionFormState();
}

class _DecisionFormState extends ConsumerState<_DecisionForm>
    with WidgetsBindingObserver {
  final field = TextEditingController();
  final form = GlobalKey<FormState>();
  int? owner;
  bool confirming = false;
  @override
  void initState() {
    super.initState();
    owner = ref.read(authControllerProvider).user?.id;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    field.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) {
      field.clear();
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    if (!auth.isAuthenticated ||
        auth.user?.id != owner ||
        auth.user?.role != UserRole.admin) {
      field.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
      return const SizedBox.shrink();
    }
    final state = ref.watch(adminWithdrawalActionProvider(widget.item.id));
    final actions =
        ref.read(adminWithdrawalActionProvider(widget.item.id).notifier);
    final busy = state.phase == WithdrawalActionPhase.submitting;
    if (confirming) {
      return ConfirmationDialog(
          title: widget.approve
              ? 'Xác nhận ghi nhận chuyển khoản'
              : 'Xác nhận từ chối',
          message:
              '#WD-${widget.item.id}\n${formatVnd(widget.item.amount)}\n${widget.item.bankName}\n'
              '${widget.approve ? 'Chỉ ghi nhận giao dịch chuyển khoản bên ngoài; không chuyển tiền qua ngân hàng.' : 'Backend sẽ xử lý hoàn số dư về ví khả dụng nếu yêu cầu hợp lệ.'}',
          confirmLabel: 'Xác nhận quyết định',
          busy: busy,
          destructive: !widget.approve,
          onCancel: () => Navigator.of(context).pop(),
          onConfirm: actions.canSubmit(widget.item)
              ? () async {
                  final value = field.text;
                  field.clear();
                  await actions.submit(widget.item,
                      approve: widget.approve, value: value);
                  if (context.mounted) Navigator.of(context).pop();
                }
              : null);
    }
    return AlertDialog(
        scrollable: true,
        title:
            Text(widget.approve ? 'Ghi nhận chuyển khoản' : 'Từ chối yêu cầu'),
        content: Form(
            key: form,
            child: AppTextField(
                controller: field,
                label: widget.approve ? 'Mã giao dịch' : 'Lý do từ chối',
                validator: (v) => withdrawalFieldError(v ?? ''))),
        actions: [
          AppButton(
              label: 'Hủy',
              variant: AppButtonVariant.text,
              onPressed: () => Navigator.of(context).pop()),
          AppButton(
              label: 'Tiếp tục',
              onPressed: () {
                if (form.currentState!.validate()) {
                  setState(() => confirming = true);
                }
              }),
        ]);
  }
}

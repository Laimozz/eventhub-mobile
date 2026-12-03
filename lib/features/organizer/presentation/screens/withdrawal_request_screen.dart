import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/confirmation_dialog.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/models/withdrawal_request.dart';
import '../../domain/models/withdrawal_operation.dart';
import '../controllers/organizer_wallet_controller.dart';

class WithdrawalRequestScreen extends ConsumerWidget {
  const WithdrawalRequestScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(organizerWalletControllerProvider);
    final owner = ref.watch(authControllerProvider).user?.id;
    return Scaffold(
        appBar: AppBar(
            title: const Text('Yêu cầu rút tiền'),
            leading: IconButton(
                tooltip: 'Về ví',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.goNamed(AppRoute.wallet.name))),
        body: SafeArea(
            child: s == null
                ? const EmptyStateWidget(
                    title: 'Ví không khả dụng',
                    message: 'Vui lòng đăng nhập nhà tổ chức.')
                : s.wallet == null && s.loading
                    ? const LoadingIndicator()
                    : s.wallet == null
                        ? ErrorStateWidget(
                            message: s.error ?? 'Không tải được ví.',
                            onRetry: () => ref
                                .read(
                                    organizerWalletControllerProvider.notifier)
                                .refresh())
                        : _WithdrawalForm(key: ValueKey(owner), state: s)));
  }
}

class _WithdrawalForm extends ConsumerStatefulWidget {
  const _WithdrawalForm({super.key, required this.state});
  final OrganizerWalletState state;
  @override
  ConsumerState<_WithdrawalForm> createState() => _WithdrawalFormState();
}

class _WithdrawalFormState extends ConsumerState<_WithdrawalForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController(),
      _bank = TextEditingController(),
      _account = TextEditingController();
  bool _confirming = false;
  @override
  void dispose() {
    _amount.dispose();
    _bank.dispose();
    _account.dispose();
    super.dispose();
  }

  String? _amountError() {
    if (_amount.text.isEmpty) return 'Nhập số tiền';
    final money = WithdrawalDraft.parseAmount(_amount.text);
    if (money == null) {
      return 'Nhập số tiền không phân nhóm, tối đa 2 chữ số thập phân';
    }
    return WithdrawalDraft(money, _bank.text, _account.text).validate(
        widget.state.canReplay
            ? money
            : widget.state.wallet!.availableBalance)['amount'];
  }

  Future<void> _confirm() async {
    if (_confirming ||
        !(widget.state.canSubmit || widget.state.canReplay) ||
        !_form.currentState!.validate()) {
      return;
    }
    final draft = WithdrawalDraft(WithdrawalDraft.parseAmount(_amount.text)!,
        stripWithdrawalField(_bank.text), stripWithdrawalField(_account.text));
    final replay = widget.state.canReplay;
    final operationKey = widget.state.operation?.key;
    final owner = ref.read(authControllerProvider).user?.id;
    final epoch = ref.read(apiClientProvider).session?.epoch;
    setState(() => _confirming = true);
    final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => Consumer(builder: (ctx, ref, _) {
              final auth = ref.watch(authControllerProvider);
              final valid = auth.isAuthenticated &&
                  auth.user?.id == owner &&
                  ref.read(apiClientProvider).session?.epoch == epoch;
              if (!valid) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (ctx.mounted && ModalRoute.of(ctx)?.isCurrent == true) {
                    Navigator.of(ctx).pop(false);
                  }
                });
                return const SizedBox.shrink();
              }
              return ConfirmationDialog(
                  title: replay
                      ? 'Gửi lại đúng yêu cầu cũ'
                      : 'Xác nhận yêu cầu rút tiền',
                  message:
                      '${formatVnd(draft.amount)}\n${draft.bankName}\nTài khoản ${maskAccount(draft.accountNumber)}\nSố dư được kiểm tra lại khi gửi. Đây là yêu cầu xét duyệt, chưa phải chuyển tiền.',
                  confirmLabel:
                      replay ? 'Xác nhận gửi lại yêu cầu cũ' : 'Xác nhận gửi',
                  onConfirm: () => Navigator.of(ctx).pop(true),
                  onCancel: () => Navigator.of(ctx).pop(false));
            }));
    if (!mounted) return;
    setState(() => _confirming = false);
    if (confirmed != true ||
        ref.read(authControllerProvider).user?.id != owner ||
        ref.read(apiClientProvider).session?.epoch != epoch) {
      return;
    }
    if (replay &&
        ref.read(organizerWalletControllerProvider)?.operation?.key !=
            operationKey) {
      return;
    }
    await ref
        .read(organizerWalletControllerProvider.notifier)
        .submit(draft, replayConfirmed: replay);
    if (mounted &&
        [WithdrawalOutcome.accepted, WithdrawalOutcome.unknown]
            .contains(ref.read(organizerWalletControllerProvider)?.outcome)) {
      _bank.clear();
      _account.clear();
      _amount.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final enabled = (s.canSubmit || s.canReplay) && !_confirming;
    return SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Form(
            key: _form,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Số dư khả dụng'),
                                Text(formatVnd(s.wallet!.availableBalance),
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineMedium)
                              ]))),
                  if (s.loading) const LinearProgressIndicator(),
                  if (s.error != null)
                    ErrorStateWidget(
                        message: s.error!,
                        onRetry: () => ref
                            .read(organizerWalletControllerProvider.notifier)
                            .refresh()),
                  const SizedBox(height: AppSpacing.md),
                  AppTextField(
                      key: const ValueKey('amount'),
                      controller: _amount,
                      label: 'Số tiền (VND)',
                      enabled: enabled,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      validator: (_) => _amountError(),
                      onChanged: (_) => setState(() {}),
                      autovalidateMode: AutovalidateMode.onUserInteraction),
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                      child: Text(
                          'Ví dụ: 125000,25 hoặc 125000.25. Không dùng dấu phân nhóm.')),
                  AppTextField(
                      key: const ValueKey('bankName'),
                      controller: _bank,
                      label: 'Tên ngân hàng',
                      enabled: enabled,
                      validator: (v) => (v?.trim().isEmpty ?? true) ||
                              (v?.trim().length ?? 0) > 255
                          ? 'Tên ngân hàng bắt buộc, tối đa 255 ký tự'
                          : null),
                  const SizedBox(height: AppSpacing.md),
                  AppTextField(
                      key: const ValueKey('accountNumber'),
                      controller: _account,
                      label: 'Số tài khoản',
                      enabled: enabled,
                      validator: (v) => (v?.trim().isEmpty ?? true) ||
                              (v?.trim().length ?? 0) > 50
                          ? 'Số tài khoản bắt buộc, tối đa 50 ký tự'
                          : null),
                  const SizedBox(height: AppSpacing.md),
                  for (final e in s.fields.entries)
                    Text('${switch (e.key) {
                      'amount' => 'Số tiền',
                      'bankName' => 'Tên ngân hàng',
                      _ => 'Số tài khoản'
                    }}: ${e.value}'),
                  if (s.message != null)
                    Semantics(liveRegion: true, child: Text(s.message!)),
                  if (s.receipt?.availableBalanceAfter != null)
                    Text(
                        'Số dư sau yêu cầu #${s.receipt!.id}: ${formatVnd(s.receipt!.availableBalanceAfter!)}'),
                  const SizedBox(height: AppSpacing.md),
                  AppButton(
                      label: s.canReplay
                          ? 'Kiểm tra và gửi lại yêu cầu cũ'
                          : 'Kiểm tra yêu cầu',
                      isLoading: [
                        WithdrawalOutcome.preparing,
                        WithdrawalOutcome.submitting
                      ].contains(s.outcome),
                      onPressed: enabled ? _confirm : null),
                  if (s.outcome == WithdrawalOutcome.unknown)
                    TextButton(
                        onPressed: s.loading
                            ? null
                            : () => ref
                                .read(
                                    organizerWalletControllerProvider.notifier)
                                .refresh(),
                        child: const Text('Đối soát kết quả yêu cầu')),
                  if (s.operation?.terminal == true && s.reconciled)
                    TextButton(
                        onPressed: () => ref
                            .read(organizerWalletControllerProvider.notifier)
                            .beginAnother(),
                        child: const Text('Bắt đầu yêu cầu khác')),
                  TextButton(
                      onPressed: () => context.goNamed(AppRoute.wallet.name),
                      child: const Text('Xem ví và lịch sử')),
                ])));
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../../auth/presentation/screens/session_controls.dart';
import '../../../notifications/presentation/widgets/notification_bell.dart';
import '../../domain/models/withdrawal_request.dart';
import '../controllers/organizer_wallet_controller.dart';
import '../widgets/wallet_balance_card.dart';

class OrganizerWalletScreen extends ConsumerStatefulWidget {
  const OrganizerWalletScreen({super.key});
  @override
  ConsumerState<OrganizerWalletScreen> createState() =>
      _OrganizerWalletScreenState();
}

class _OrganizerWalletScreenState extends ConsumerState<OrganizerWalletScreen> {
  String? _filter;
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(organizerWalletControllerProvider);
    final n = ref.read(organizerWalletControllerProvider.notifier);
    return Scaffold(
        appBar: AppBar(title: const Text('Ví nhà tổ chức'), actions: [
          const NotificationBell(),
          IconButton(
              tooltip: 'Hồ sơ',
              onPressed: () => context.pushNamed(AppRoute.profile.name),
              icon: const Icon(Icons.person_outline))
        ]),
        body: SafeArea(
            child: s == null
                ? const EmptyStateWidget(
                    title: 'Ví không khả dụng',
                    message: 'Cần đăng nhập tài khoản nhà tổ chức.')
                : s.wallet == null && s.loading
                    ? const LoadingIndicator()
                    : RefreshIndicator(
                        onRefresh: n.refresh,
                        child: ListView(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            children: [
                              if (s.error != null)
                                ErrorStateWidget(
                                    message: s.error!, onRetry: n.refresh),
                              if (s.loading) const LinearProgressIndicator(),
                              if (s.wallet != null)
                                WalletBalanceCard(wallet: s.wallet!),
                              if (s.message != null)
                                Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: AppSpacing.md),
                                    child: Text(s.message!)),
                              AppButton(
                                  label: 'Tạo yêu cầu rút tiền',
                                  onPressed: s.canSubmit &&
                                          s.wallet!.availableBalance
                                                  .minorUnits >
                                              BigInt.zero
                                      ? () => context
                                          .pushNamed(AppRoute.withdrawal.name)
                                      : null),
                              if (s.operation?.terminal == true && s.reconciled)
                                TextButton(
                                    onPressed: n.beginAnother,
                                    child: const Text('Bắt đầu yêu cầu khác')),
                              if (s.outcome == WithdrawalOutcome.unknown)
                                TextButton(
                                    onPressed: s.loading ? null : n.refresh,
                                    child:
                                        const Text('Đối soát kết quả yêu cầu')),
                              if (s.canReplay)
                                TextButton(
                                    onPressed: () => context
                                        .pushNamed(AppRoute.withdrawal.name),
                                    child: const Text(
                                        'Nhập lại thông tin yêu cầu cũ')),
                              const SizedBox(height: AppSpacing.lg),
                              Text('Doanh thu theo sự kiện',
                                  style:
                                      Theme.of(context).textTheme.titleLarge),
                              if (s.wallet != null && s.wallet!.events.isEmpty)
                                const EmptyStateWidget(
                                    title: 'Chưa có doanh thu sự kiện',
                                    message:
                                        'Chưa có dữ liệu doanh thu được ghi nhận.'),
                              for (final event in s.wallet?.events ?? [])
                                Card(
                                    child: Padding(
                                        padding:
                                            const EdgeInsets.all(AppSpacing.md),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(event.name,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleMedium),
                                              Text(
                                                  'Sự kiện #${event.id} • ${event.soldTickets}/${event.totalTickets} vé'),
                                              Text(formatVnd(event.revenue))
                                            ]))),
                              const SizedBox(height: AppSpacing.lg),
                              Text('Lịch sử yêu cầu rút tiền',
                                  style:
                                      Theme.of(context).textTheme.titleLarge),
                              const SizedBox(height: AppSpacing.md),
                              DropdownButtonFormField<String>(
                                  initialValue: _filter ?? 'ALL',
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                      labelText: 'Trạng thái'),
                                  items: [
                                    const DropdownMenuItem(
                                        value: 'ALL', child: Text('Tất cả')),
                                    for (final status in [
                                      'PENDING',
                                      'APPROVED',
                                      'COMPLETED',
                                      'REJECTED',
                                      'CANCELLED'
                                    ])
                                      DropdownMenuItem(
                                          value: status,
                                          child: Text(
                                              withdrawalStatusLabel(status)))
                                  ],
                                  onChanged: (v) => setState(
                                      () => _filter = v == 'ALL' ? null : v)),
                              // Client filter is applied to the complete GET response, never one page.
                              if (s.history
                                      .where((x) =>
                                          _filter == null ||
                                          x.status == _filter)
                                      .isEmpty &&
                                  !s.loading &&
                                  s.error == null)
                                const EmptyStateWidget(
                                    title: 'Chưa có yêu cầu phù hợp',
                                    message:
                                        'Lịch sử sẽ hiển thị trạng thái do hệ thống xác nhận.'),
                              for (final item in s.history.where((x) =>
                                  _filter == null || x.status == _filter))
                                Card(
                                    child: Padding(
                                        padding:
                                            const EdgeInsets.all(AppSpacing.md),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text('Yêu cầu #${item.id}',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleMedium),
                                              Text(formatVnd(item.amount)),
                                              StatusBadge(
                                                  label: item.statusLabel,
                                                  tone: switch (item.status) {
                                                    'PENDING' =>
                                                      StatusTone.warning,
                                                    'COMPLETED' =>
                                                      StatusTone.success,
                                                    'REJECTED' =>
                                                      StatusTone.error,
                                                    _ => StatusTone.neutral
                                                  }),
                                              Text(
                                                  '${item.bankName} • ${item.maskedAccount}'),
                                              Text(
                                                  '${formatGmt7(item.requestedAt)} (GMT+7)'),
                                              if (item.processedAt != null)
                                                Text(
                                                    'Xử lý: ${formatGmt7(item.processedAt!)} (GMT+7)'),
                                              if (item.transactionCode != null)
                                                Text(
                                                    'Mã giao dịch: ${item.transactionCode}'),
                                              if (item.rejectReason != null)
                                                Text(
                                                    'Lý do: ${item.rejectReason}'),
                                            ]))),
                              const SizedBox(height: AppSpacing.lg),
                              const LogoutButton(),
                            ]))));
  }
}

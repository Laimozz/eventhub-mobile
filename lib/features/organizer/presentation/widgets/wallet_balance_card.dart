import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../domain/models/organizer_wallet.dart';

class WalletBalanceCard extends StatelessWidget {
  const WalletBalanceCard({super.key, required this.wallet});
  final OrganizerWallet wallet;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Card(
            color: AppColors.primary,
            child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Số dư khả dụng',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(color: AppColors.onPrimary)),
                      const SizedBox(height: AppSpacing.sm),
                      Text(formatVnd(wallet.availableBalance),
                          style: Theme.of(context)
                              .textTheme
                              .headlineLarge
                              ?.copyWith(color: AppColors.onPrimary)),
                      const SizedBox(height: AppSpacing.sm),
                      Text('Có thể yêu cầu rút • VND',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: AppColors.onPrimary)),
                    ]))),
        for (final (label, amount) in [
          ('Doanh thu tạm giữ', wallet.pendingBalance),
          ('Đang chờ rút', wallet.withdrawalPendingBalance),
          ('Đã rút lũy kế', wallet.totalWithdrawn)
        ])
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label),
                        Text(formatVnd(amount),
                            style: Theme.of(context).textTheme.titleLarge)
                      ]))),
      ]);
}

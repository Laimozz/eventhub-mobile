import 'package:flutter/material.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/utils/currency_formatter.dart';
import '../../../../../core/utils/date_time_formatter.dart';
import '../../../../../core/widgets/status_badge.dart';
import '../../../../../core/widgets/app_button.dart';
import '../../domain/models/admin_withdrawal.dart';

class AdminWithdrawalTile extends StatelessWidget {
  const AdminWithdrawalTile(
      {super.key, required this.item, required this.onOpen});
  final AdminWithdrawal item;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) => Card(
      child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
              Text('#WD-${item.id}'),
              StatusBadge(
                  label: withdrawalStatusLabel(item.status),
                  tone: item.pending ? StatusTone.warning : StatusTone.neutral),
            ]),
            const SizedBox(height: AppSpacing.sm),
            Text(item.organizerName,
                style: Theme.of(context).textTheme.titleMedium),
            Text(item.organizerEmail),
            Text(formatVnd(item.amount),
                style: Theme.of(context).textTheme.titleLarge),
            Text(item.bankName),
            const Text('Ẩn — xem chi tiết'),
            Text('${formatGmt7(item.requestedAt)} GMT+7'),
            const SizedBox(height: AppSpacing.md),
            AppButton(
                label: 'Xem yêu cầu #${item.id}',
                onPressed: onOpen,
                variant: AppButtonVariant.outlined),
          ])));
}

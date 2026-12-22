import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../domain/models/ticket_selection_item.dart';

class TicketTypeItemCard extends StatelessWidget {
  const TicketTypeItemCard(
      {super.key,
      required this.ticket,
      required this.quantity,
      required this.now,
      required this.onIncrease,
      required this.onDecrease});
  final BookingTicketType ticket;
  final int quantity;
  final DateTime now;
  final VoidCallback? onIncrease, onDecrease;
  @override
  Widget build(BuildContext context) {
    final available = ticket.availableAt(now);
    return Card(
        margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        shape: RoundedRectangleBorder(
            borderRadius: AppRadius.button,
            side: BorderSide(
                color: quantity > 0
                    ? AppColors.primary
                    : AppColors.outline.withValues(alpha: .2))),
        color: available
            ? AppColors.surfaceContainerLowest
            : AppColors.surfaceContainerLow,
        child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(ticket.name, style: AppTextStyles.headlineSm),
                  const SizedBox(height: AppSpacing.sm),
                  Text('${formatVnd(ticket.price)} / vé',
                      style: AppTextStyles.headlineSm.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700)),
                  if (ticket.description?.isNotEmpty == true)
                    Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Text(ticket.description!,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                    color: AppColors.onSurfaceVariant,
                                    height: 1.5))),
                  const SizedBox(height: AppSpacing.md),
                  const Divider(height: 1),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Số lượng', style: AppTextStyles.labelLg),
                        DecoratedBox(
                            decoration: const BoxDecoration(
                                color: AppColors.surfaceContainerLow,
                                borderRadius: AppRadius.field),
                            child:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                  tooltip: 'Giảm ${ticket.name}',
                                  onPressed: onDecrease,
                                  icon: const Icon(Icons.remove_rounded)),
                              Semantics(
                                  label: 'Số lượng ${ticket.name}: $quantity',
                                  child: ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(minWidth: 32),
                                      child: Text('$quantity',
                                          textAlign: TextAlign.center,
                                          style: AppTextStyles.headlineSm))),
                              IconButton(
                                  tooltip: 'Tăng ${ticket.name}',
                                  onPressed: onIncrease,
                                  icon: const Icon(Icons.add_rounded),
                                  color: AppColors.primary),
                            ])),
                      ]),
                ])));
  }
}

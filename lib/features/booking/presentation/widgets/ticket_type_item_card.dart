import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/widgets/status_badge.dart';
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
    final label = ticket.remainingQuantity == 0
        ? 'Hết vé'
        : now.isBefore(ticket.saleStartTime)
            ? 'Chưa mở bán'
            : !now.isBefore(ticket.saleEndTime)
                ? 'Đã đóng bán vé'
                : available
                    ? 'Có thể chọn'
                    : 'Chưa thể đặt vé';
    return Card(
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.button),
        color: available
            ? AppColors.surfaceContainerLowest
            : AppColors.surfaceContainerLow,
        child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ticket.name, style: AppTextStyles.headlineSm),
              const SizedBox(height: AppSpacing.sm),
              StatusBadge(
                  label: label,
                  tone: available ? StatusTone.success : StatusTone.neutral),
              if (ticket.description?.isNotEmpty == true)
                Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Text(ticket.description!)),
              const SizedBox(height: AppSpacing.sm),
              Text('${formatVnd(ticket.price)} / vé',
                  style:
                      AppTextStyles.labelLg.copyWith(color: AppColors.primary)),
              Text(
                  'Còn ${ticket.remainingQuantity} vé • Số lượng chưa được giữ',
                  style: AppTextStyles.bodySm),
              Text(
                  'Mở bán: ${formatGmt7(ticket.saleStartTime)} (GMT+7)\nĐóng bán: ${formatGmt7(ticket.saleEndTime)} (GMT+7)',
                  style: AppTextStyles.bodySm),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Thành tiền: ${formatVnd(ticket.price * quantity)}'),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                          tooltip: 'Giảm ${ticket.name}',
                          onPressed: onDecrease,
                          icon: const Icon(Icons.remove_circle_outline)),
                      Semantics(
                          label: 'Số lượng ${ticket.name}: $quantity',
                          child: Text('$quantity',
                              style: AppTextStyles.headlineSm)),
                      IconButton(
                          tooltip: 'Tăng ${ticket.name}',
                          onPressed: onIncrease,
                          icon: const Icon(Icons.add_circle),
                          color: AppColors.primary),
                    ]),
                  ]),
            ])));
  }
}

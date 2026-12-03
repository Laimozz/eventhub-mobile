import 'package:flutter/material.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/money.dart';
import '../../domain/models/booking_detail.dart';

class BookingSummaryCard extends StatelessWidget {
  const BookingSummaryCard(
      {super.key,
      required this.eventName,
      required this.items,
      required this.total,
      required this.estimate});
  final String eventName;
  final List<BookingLine> items;
  final Money total;
  final bool estimate;
  @override
  Widget build(BuildContext context) => Card(
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.button),
      child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(eventName, style: AppTextStyles.headlineSm),
            const SizedBox(height: AppSpacing.md),
            for (final item in items)
              Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(
                      '${item.name}\n${item.quantity} × ${formatVnd(item.unitPrice)} = ${formatVnd(item.subtotal)}')),
            const Divider(),
            Text(
                '${estimate ? 'Tạm tính' : 'Tổng từ máy chủ'}: ${formatVnd(total)}',
                style: AppTextStyles.headlineSm),
            if (estimate)
              const Text(
                  'Chưa giữ vé. Giá và tồn kho được máy chủ xác nhận khi tạo đơn.'),
          ])));
}

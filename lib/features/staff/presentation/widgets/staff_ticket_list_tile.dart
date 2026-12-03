import 'package:flutter/material.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../domain/models/staff_ticket_item.dart';

class StaffTicketListTile extends StatelessWidget {
  const StaffTicketListTile({super.key, required this.ticket, this.onConfirm});
  final StaffTicketItem ticket;
  final VoidCallback? onConfirm;
  @override
  Widget build(BuildContext context) => Card(
      child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            StatusBadge(
                label: ticket.status,
                tone: ticket.status == 'VALID'
                    ? StatusTone.success
                    : ticket.status == 'USED'
                        ? StatusTone.info
                        : StatusTone.neutral),
            const SizedBox(height: AppSpacing.sm),
            Text(ticket.customerName ?? 'Khách hàng #${ticket.customerId}',
                style: Theme.of(context).textTheme.titleMedium),
            Text(ticket.ticketCode),
            Text('${ticket.ticketTypeName} · ${formatVnd(ticket.ticketPrice)}'),
            if (ticket.customerEmail != null) Text(ticket.customerEmail!),
            if (ticket.customerPhone != null) Text(ticket.customerPhone!),
            if (ticket.checkedInAt != null)
              Text('Đã soát: ${formatGmt7(ticket.checkedInAt!)} (GMT+7)'),
            if (ticket.checkedInByName != null)
              Text('Nhân viên: ${ticket.checkedInByName}'),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
                label: 'Xem và xác nhận check-in',
                onPressed: ticket.canConfirm ? onConfirm : null)
          ])));
}

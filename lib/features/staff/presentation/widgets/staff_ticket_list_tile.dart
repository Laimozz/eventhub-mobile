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
          child: ExpansionTile(
              tilePadding: const EdgeInsets.all(AppSpacing.md),
              childrenPadding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
              title: Text(
                  ticket.customerName ?? 'Khách hàng #${ticket.customerId}',
                  style: Theme.of(context).textTheme.titleMedium),
              subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                        '${ticket.ticketTypeName} · ${formatVnd(ticket.ticketPrice)}'),
                    const SizedBox(height: AppSpacing.sm),
                    StatusBadge(label: staffTicketStatusLabel(ticket.status)),
                    const SizedBox(height: AppSpacing.sm),
                    const Text('Xem chi tiết vé'),
                  ]),
              children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Divider(),
              const SizedBox(height: AppSpacing.sm),
              const Text('Mã vé'),
              SelectableText(ticket.ticketCode),
              const SizedBox(height: AppSpacing.sm),
              if (ticket.customerEmail != null) Text(ticket.customerEmail!),
              if (ticket.customerPhone != null) Text(ticket.customerPhone!),
              if (ticket.checkedInAt != null)
                Text('Đã soát: ${formatGmt7(ticket.checkedInAt!)} (GMT+7)'),
              if (ticket.checkedInByName != null)
                Text('Nhân viên: ${ticket.checkedInByName}'),
              const SizedBox(height: AppSpacing.md),
              AppButton(
                  label: 'Xác nhận check-in',
                  onPressed: ticket.canConfirm ? onConfirm : null)
            ])
          ]));
}

String staffTicketStatusLabel(String status) => switch (status) {
      'VALID' => 'Chưa sử dụng',
      'USED' => 'Đã check-in',
      'CANCELLED' || 'CANCELED' => 'Đã hủy',
      _ => status,
    };

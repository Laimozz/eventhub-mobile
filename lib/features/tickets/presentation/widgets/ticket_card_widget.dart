import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../../events/presentation/widgets/event_image.dart';
import '../../domain/models/electronic_ticket.dart';
import 'ticket_qr_image.dart';

class TicketCardWidget extends StatelessWidget {
  const TicketCardWidget(
      {super.key,
      required this.ticket,
      required this.now,
      required this.onEnlarge});
  final ElectronicTicket ticket;
  final DateTime now;
  final VoidCallback onEnlarge;
  @override
  Widget build(BuildContext context) {
    final usable = ticket.eligibleAt(now);
    final (label, tone) = switch (ticket.status) {
      TicketStatus.used => ('Đã check-in', StatusTone.neutral),
      TicketStatus.canceled => ('Vé đã hủy', StatusTone.error),
      TicketStatus.unknown => ('Trạng thái chưa hỗ trợ', StatusTone.warning),
      TicketStatus.valid => usable
          ? ('Sẵn sàng check-in', StatusTone.success)
          : ('Không thể check-in', StatusTone.warning),
    };
    return Card(
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.card),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Stitch h-44 hero; title is outside the image to support large text.
          SizedBox(
              height: 176,
              child: Stack(fit: StackFit.expand, children: [
                EventImage(url: ticket.event.imageUrl),
                const Positioned(
                    top: AppSpacing.md,
                    left: AppSpacing.md,
                    child: StatusBadge(
                        label: 'EVENTHUB PASS', tone: StatusTone.neutral)),
              ])),
          Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(ticket.event.name, style: AppTextStyles.headlineSm),
                    const SizedBox(height: AppSpacing.sm),
                    Text(ticket.typeName, style: AppTextStyles.labelLg),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                        'Thời gian: ${formatGmt7(ticket.event.startTime)} (GMT+7)'),
                    Text(
                        'Địa điểm: ${ticket.event.address}, ${ticket.event.city}'),
                    const SizedBox(height: AppSpacing.md),
                    DecoratedBox(
                        decoration: const BoxDecoration(
                            color: AppColors.surfaceContainerLow,
                            borderRadius: AppRadius.button),
                        child: Padding(
                            padding:
                                const EdgeInsets.all(AppSpacing.mobileGutter),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text('Người sở hữu: ${ticket.ownerName}'),
                                  Text('Giá vé: ${formatVnd(ticket.unitPrice)}',
                                      style: AppTextStyles.labelLg),
                                ]))),
                  ])),
          // Recessed ticket notches frame a decorative tear line, not a barcode.
          const Row(children: [
            SizedBox(
                width: AppSpacing.mobileGutter,
                height: AppSpacing.lg,
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.horizontal(
                            right: Radius.circular(AppSpacing.mobileGutter))))),
            Expanded(
                child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                    child: Divider())),
            SizedBox(
                width: AppSpacing.mobileGutter,
                height: AppSpacing.lg,
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.horizontal(
                            left: Radius.circular(AppSpacing.mobileGutter))))),
          ]),
          Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(children: [
                StatusBadge(label: label, tone: tone),
                const SizedBox(height: AppSpacing.md),
                if (usable) ...[
                  TicketQrImage(ticket: ticket),
                  AppButton(label: 'Phóng to mã QR', onPressed: onEnlarge),
                ] else ...[
                  Icon(
                      ticket.status == TicketStatus.used
                          ? Icons.check_circle_outline
                          : Icons.qr_code,
                      size: AppSpacing.heroIcon,
                      color: AppColors.onSurfaceVariant),
                  if (ticket.checkedInAt != null)
                    Text(
                        'Đã vào cổng: ${formatGmt7(ticket.checkedInAt!)} (GMT+7)'),
                  if (ticket.status != TicketStatus.used)
                    const Text('Mã check-in không khả dụng cho vé này.'),
                ],
                const SizedBox(height: AppSpacing.sm),
                SelectableText(ticket.ticketCode ?? 'Chưa có mã vé',
                    textAlign: TextAlign.center),
                const SizedBox(height: AppSpacing.sm),
                const Text('Giữ riêng mã QR và mã vé của bạn.',
                    textAlign: TextAlign.center),
              ])),
        ]));
  }
}

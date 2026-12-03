import 'package:flutter/material.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../../events/presentation/widgets/event_image.dart';
import '../../domain/models/booking_detail.dart';

class BookingStatusBadge extends StatelessWidget {
  const BookingStatusBadge({super.key, required this.status});
  final BookingStatus status;
  @override
  Widget build(BuildContext context) {
    final (label, tone) = switch (status) {
      BookingStatus.paid => ('Đã thanh toán', StatusTone.success),
      BookingStatus.pending => ('Chờ thanh toán', StatusTone.warning),
      BookingStatus.expired => ('Đã hết hạn', StatusTone.neutral),
      BookingStatus.cancelled => ('Đã hủy', StatusTone.neutral),
      BookingStatus.confirming => (
          'Chờ xác nhận thanh toán',
          StatusTone.warning
        ),
      BookingStatus.review => ('Cần đối soát', StatusTone.warning),
      BookingStatus.unknown => ('Trạng thái chưa xác định', StatusTone.neutral),
    };
    return StatusBadge(label: label, tone: tone);
  }
}

class BookingHistoryCard extends StatelessWidget {
  const BookingHistoryCard(
      {super.key, required this.booking, required this.onDetail});
  final BookingSummary booking;
  final VoidCallback onDetail;
  @override
  Widget build(BuildContext context) => Card(
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.button),
      child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
              Text('Đơn #${booking.id}', style: AppTextStyles.labelLg),
              BookingStatusBadge(status: booking.status)
            ]),
            const SizedBox(height: AppSpacing.sm),
            Text('Ngày đặt: ${formatGmt7(booking.createdAt)} (GMT+7)'),
            const SizedBox(height: AppSpacing.md),
            Builder(builder: (context) {
              final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
              final poster = SizedBox(
                  width: 80,
                  height: 96,
                  child: ClipRRect(
                      borderRadius: AppRadius.field,
                      child: EventImage(url: booking.event.imageUrl)));
              final details = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(booking.eventName, style: AppTextStyles.headlineSm),
                    if (booking.event.startTime != null)
                      Text('${formatGmt7(booking.event.startTime!)} (GMT+7)'),
                    Text([booking.event.address, booking.event.city]
                        .whereType<String>()
                        .join(', ')),
                  ]);
              return stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                          poster,
                          const SizedBox(height: AppSpacing.sm),
                          details
                        ])
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                          poster,
                          const SizedBox(width: AppSpacing.mobileGutter),
                          Expanded(child: details)
                        ]);
            }),
            const Divider(),
            Text('Tổng tiền: ${formatVnd(booking.total)}',
                style: AppTextStyles.headlineSm),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
                label: 'Chi tiết đơn #${booking.id}', onPressed: onDetail),
          ])));
}

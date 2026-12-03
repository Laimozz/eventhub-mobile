import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../../events/presentation/widgets/event_image.dart';
import '../../domain/models/staff_assigned_event.dart';

class StaffEventCard extends StatelessWidget {
  const StaffEventCard(
      {super.key, required this.event, required this.onDetail});
  final StaffAssignedEvent event;
  final VoidCallback onDetail;
  @override
  Widget build(BuildContext context) => Card(
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.button),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ColoredBox(
            color: AppColors.primaryContainer,
            child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Text(
                    'Sự kiện #${event.eventId} · ${event.eventStatus ?? 'Chưa xác định'}',
                    style: AppTextStyles.labelLg
                        .copyWith(color: AppColors.onPrimaryContainer)))),
        SizedBox(
            height: 144,
            child: EventImage(
                url: event.thumbnailImageUrl ?? event.bannerImageUrl)),
        Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(event.eventName, style: AppTextStyles.headlineSm),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                      '${formatGmt7(event.startTime)} – ${formatGmt7(event.endTime)} (GMT+7)'),
                  const SizedBox(height: AppSpacing.md),
                  DecoratedBox(
                      decoration: const BoxDecoration(
                          color: AppColors.surfaceContainerLow,
                          borderRadius: AppRadius.field),
                      child: Padding(
                          padding:
                              const EdgeInsets.all(AppSpacing.mobileGutter),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Phân công #${event.assignmentId}',
                                    style: AppTextStyles.labelLg),
                                StatusBadge(
                                    label: event.staffStatus ?? 'Chưa xác định',
                                    tone: event.activeAssignment
                                        ? StatusTone.success
                                        : StatusTone.neutral),
                                Text(
                                    'Giao việc: ${formatGmt7(event.assignedAt)} (GMT+7)'),
                                Text([event.venueAddress, event.venueCity]
                                        .whereType<String>()
                                        .where((v) => v.isNotEmpty)
                                        .join(', ')
                                        .isEmpty
                                    ? 'Chưa có địa điểm'
                                    : [event.venueAddress, event.venueCity]
                                        .whereType<String>()
                                        .join(', ')),
                                if (event.organizerName != null)
                                  Text('Ban tổ chức: ${event.organizerName}'),
                              ]))),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                      'Đã check-in: ${event.checkedInTickets} / ${event.totalTickets} vé (${event.percentage})',
                      style: AppTextStyles.labelLg),
                  const SizedBox(height: AppSpacing.sm),
                  LinearProgressIndicator(
                      value: event.ratio,
                      minHeight: 8,
                      color: AppColors.primaryContainer,
                      backgroundColor: AppColors.surfaceContainer),
                  if (!event.countsConsistent)
                    const Text(
                        'Số liệu chưa nhất quán. Hãy làm mới để kiểm tra lại.'),
                  const SizedBox(height: AppSpacing.md),
                  AppButton(
                      label: event.activeAssignment
                          ? 'Xem sự kiện'
                          : 'Phân công không hoạt động',
                      onPressed: event.activeAssignment ? onDetail : null,
                      leading: Icon(event.activeAssignment
                          ? Icons.arrow_forward
                          : Icons.lock_outline)),
                ])),
      ]));
}

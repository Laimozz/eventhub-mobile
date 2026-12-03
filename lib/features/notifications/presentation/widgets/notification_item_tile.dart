import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../domain/models/app_notification.dart';

class NotificationItemTile extends StatelessWidget {
  const NotificationItemTile({super.key, required this.item, this.onRead});
  final AppNotification item;
  final VoidCallback? onRead;
  String get typeLabel => switch (item.type) {
        'BOOKING_CONFIRMED' => 'Đơn hàng',
        'EVENT_APPROVED' => 'Sự kiện được duyệt',
        'EVENT_REJECTED' => 'Sự kiện bị từ chối',
        'EVENT_CANCELED' => 'Sự kiện đã hủy',
        'EVENT_UPDATED' => 'Cập nhật sự kiện',
        'WITHDRAWAL_APPROVED' => 'Rút tiền được duyệt',
        'WITHDRAWAL_REJECTED' => 'Rút tiền bị từ chối',
        _ => 'Thông báo hệ thống',
      };
  @override
  Widget build(BuildContext context) => Card(
      color: item.isRead ? AppColors.surface : AppColors.surfaceContainerLow,
      child: InkWell(
          onTap: !item.isRead ? onRead : null,
          child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Icon(item.type == 'BOOKING_CONFIRMED'
                              ? Icons.confirmation_number_outlined
                              : Icons.notifications_outlined),
                          StatusBadge(
                              label: item.isRead ? 'Đã đọc' : 'Chưa đọc',
                              tone: item.isRead
                                  ? StatusTone.neutral
                                  : StatusTone.success),
                          Text(typeLabel,
                              style: Theme.of(context).textTheme.labelSmall)
                        ]),
                    const SizedBox(height: AppSpacing.sm),
                    Text(item.title ?? 'Thông báo hệ thống',
                        style: Theme.of(context).textTheme.titleMedium),
                    if (item.content != null)
                      Padding(
                          padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.sm),
                          child: Text(item.content!)),
                    Text('${formatGmt7(item.createdAt)} (GMT+7)',
                        style: Theme.of(context).textTheme.bodySmall),
                    if (!item.isRead)
                      TextButton(
                          onPressed: onRead,
                          child: const Text('Đánh dấu đã đọc')),
                  ]))));
}

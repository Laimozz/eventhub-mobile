import 'package:flutter/material.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/utils/date_time_formatter.dart';
import '../../../../../core/widgets/app_button.dart';
import '../../../../../core/widgets/status_badge.dart';
import '../../../../events/presentation/widgets/event_image.dart';
import '../../domain/models/admin_event_review.dart';

class AdminPendingEventCard extends StatelessWidget {
  const AdminPendingEventCard(
      {super.key, required this.event, required this.onOpen});
  final AdminPendingEvent event;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) => Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(aspectRatio: 2, child: EventImage(url: event.thumbnail)),
        Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(event.category,
                      style: Theme.of(context).textTheme.labelLarge),
                  Text(event.name,
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: AppSpacing.sm),
                  Text(event.organizer.name),
                  Text(event.organizer.email),
                  Text('Gửi lúc ${formatGmt7(event.createdAt)} (GMT+7)'),
                  const SizedBox(height: AppSpacing.sm),
                  Align(
                      alignment: Alignment.centerLeft,
                      child: StatusBadge(
                          label: event.status == 'PENDING_APPROVAL'
                              ? 'Chờ duyệt'
                              : event.status,
                          tone: StatusTone.warning)),
                  const SizedBox(height: AppSpacing.md),
                  AppButton(label: 'Xem hồ sơ', onPressed: onOpen),
                ])),
      ]));
}

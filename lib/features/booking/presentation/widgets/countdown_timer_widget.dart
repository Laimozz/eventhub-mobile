import 'package:flutter/material.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/utils/date_time_formatter.dart';

/// Pure view; the flow controller owns timer, lifecycle and server revalidation.
class CountdownTimerWidget extends StatelessWidget {
  const CountdownTimerWidget(
      {super.key,
      required this.deadline,
      required this.now,
      required this.reached});
  final DateTime deadline, now;
  final bool reached;
  @override
  Widget build(BuildContext context) {
    final seconds = deadline.difference(now).inSeconds.clamp(0, 1 << 31);
    final text =
        '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
    return Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.timer_outlined, color: AppColors.urgencyCoral),
          Text(
              reached
                  ? 'Đã chạm hạn trên thiết bị — cần xác minh máy chủ'
                  : 'Thời gian còn lại: $text',
              style: AppTextStyles.labelLg),
          Text('Hạn: ${formatGmt7(deadline)} (GMT+7)'),
        ]));
  }
}

import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../domain/models/staff_ticket_stats.dart';

class StatsSummaryGrid extends StatelessWidget {
  const StatsSummaryGrid({super.key, required this.stats});
  final StaffTicketStats stats;
  @override
  Widget build(BuildContext context) => Card(
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.button),
      child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Tiến độ soát vé sự kiện',
                style: AppTextStyles.headlineSm),
            Text('${stats.checkInRate.toStringAsFixed(1)}%',
                style: AppTextStyles.headlineMd
                    .copyWith(color: AppColors.primary)),
            const SizedBox(height: AppSpacing.sm),
            LinearProgressIndicator(
                color: AppColors.primary,
                backgroundColor: AppColors.surfaceContainer,
                value: stats.progress,
                minHeight: AppSpacing.sm,
                semanticsLabel: 'Tỷ lệ check-in',
                semanticsValue: '${stats.checkInRate}%'),
            const SizedBox(height: AppSpacing.md),
            LayoutBuilder(builder: (context, constraints) {
              final columns = MediaQuery.textScalerOf(context).scale(14) > 20 ||
                      constraints.maxWidth < 280
                  ? 1
                  : 3;
              return Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final item in [
                      ('Tổng vé', stats.totalTickets),
                      ('Đã check-in', stats.checkedInTickets),
                      ('Chưa soát', stats.remainingTickets)
                    ])
                      SizedBox(
                          width: (constraints.maxWidth -
                                  AppSpacing.sm * (columns - 1)) /
                              columns,
                          child: DecoratedBox(
                              decoration: BoxDecoration(
                                  color: item.$1 == 'Đã check-in'
                                      ? AppColors.mintBright
                                          .withValues(alpha: .25)
                                      : AppColors.surfaceContainerLow,
                                  borderRadius: AppRadius.field),
                              child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.sm),
                                  child: Column(children: [
                                    Text(item.$1, textAlign: TextAlign.center),
                                    Text('${item.$2}',
                                        style: AppTextStyles.headlineSm)
                                  ])))),
                  ]);
            }),
            if (stats.totalTickets == 0)
              const Padding(
                  padding: EdgeInsets.only(top: AppSpacing.sm),
                  child: Text('Chưa có vé từ đơn đã thanh toán.')),
          ])));
}

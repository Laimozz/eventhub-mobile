import 'event_image.dart';
import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../domain/models/event_summary.dart';

enum EventCardVariant { horizontal, poster }

class EventCard extends StatelessWidget {
  const EventCard(
      {super.key,
      required this.event,
      required this.onTap,
      this.variant = EventCardVariant.horizontal});
  final EventSummary event;
  final VoidCallback onTap;
  final EventCardVariant variant;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = switch (event.salesStatus) {
      EventSalesStatus.onSale => ('Đang mở bán', StatusTone.success),
      EventSalesStatus.soldOut => ('Hết vé', StatusTone.neutral),
      EventSalesStatus.notOnSale => ('Sắp mở bán', StatusTone.info),
      EventSalesStatus.salesEnded => ('Đã kết thúc bán', StatusTone.neutral),
      EventSalesStatus.unavailable => ('Chưa có vé', StatusTone.neutral),
    };
    final info = Padding(
        padding: const EdgeInsets.all(AppSpacing.mobileGutter),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          StatusBadge(label: label, tone: tone),
          const SizedBox(height: AppSpacing.sm),
          if (variant != EventCardVariant.poster)
            Text(event.name,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: variant == EventCardVariant.poster
                    ? AppTextStyles.headlineSm
                    : AppTextStyles.labelLg),
          const SizedBox(height: AppSpacing.sm),
          Text('${formatGmt7(event.startTime)} (GMT+7)',
              style: AppTextStyles.labelSm),
          const SizedBox(height: AppSpacing.xs),
          Text(event.city, style: AppTextStyles.bodySm),
          const SizedBox(height: AppSpacing.sm),
          Text(
              event.startingPrice == null
                  ? 'Chưa có giá vé'
                  : 'Từ ${formatVnd(event.startingPrice!)}',
              style: AppTextStyles.labelLg.copyWith(color: AppColors.primary)),
        ]));
    return Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.card),
        child: InkWell(
            onTap: onTap,
            child: LayoutBuilder(builder: (context, constraints) {
              // CUS-01 uses a128px image rail. Stack at narrow/large-text widths.
              final stacked = variant == EventCardVariant.poster ||
                  constraints.maxWidth < 340 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.3;
              if (stacked) {
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (variant == EventCardVariant.poster)
                        Stack(alignment: Alignment.bottomLeft, children: [
                          AspectRatio(
                              aspectRatio: 16 / 9,
                              child: EventImage(url: event.thumbnailImageUrl)),
                          Container(
                              width: double.infinity,
                              padding:
                                  const EdgeInsets.all(AppSpacing.mobileGutter),
                              decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                    AppColors.slateSurface
                                        .withValues(alpha: .55),
                                    AppColors.slateSurface
                                  ])),
                              child: Text(event.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.headlineSm
                                      .copyWith(color: AppColors.onPrimary))),
                        ])
                      else
                        AspectRatio(
                            aspectRatio: 16 / 9,
                            child: EventImage(url: event.thumbnailImageUrl)),
                      info
                    ]);
              }
              return IntrinsicHeight(
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    SizedBox(
                        width: 128,
                        child: EventImage(url: event.thumbnailImageUrl)),
                    Expanded(child: info)
                  ]));
            })));
  }
}

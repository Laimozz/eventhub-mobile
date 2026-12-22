import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../domain/models/event_detail.dart';
import '../../domain/models/event_summary.dart';
import '../controllers/event_detail_controller.dart';
import '../widgets/event_image.dart';
import '../widgets/event_card.dart';

class EventDetailScreen extends ConsumerWidget {
  const EventDetailScreen({super.key, required this.eventId});
  final String eventId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        context.goNamed(AppRoute.home.name);
      }
    }

    final id = parseEventId(eventId);
    Widget message(Widget child) => Scaffold(
        appBar: AppBar(
            title: const Text('Chi tiết sự kiện'),
            leading: IconButton(
                tooltip: 'Quay lại',
                onPressed: back,
                icon: const Icon(Icons.arrow_back))),
        body: SafeArea(child: SingleChildScrollView(child: child)));
    if (id == null) {
      return message(const EmptyStateWidget(title: 'Mã sự kiện không hợp lệ'));
    }
    final value = ref.watch(eventDetailControllerProvider(id));
    return value.when(
        skipLoadingOnRefresh: false,
        loading: () => message(const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: LoadingIndicator(label: 'Đang tải sự kiện'))),
        error: (error, _) => message(error is ServerException &&
                error.status == 404
            ? EmptyStateWidget(
                title: 'Sự kiện không tồn tại hoặc không còn công khai',
                action: AppButton(label: 'Quay lại', onPressed: back))
            : ErrorStateWidget(
                message: 'Không thể tải chi tiết sự kiện. Vui lòng thử lại.',
                onRetry: () =>
                    ref.invalidate(eventDetailControllerProvider(id)))),
        data: (detail) => _DetailBody(
            detail: detail,
            onBack: back,
            onRefresh: () =>
                ref.invalidate(eventDetailControllerProvider(id))));
  }
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody(
      {required this.detail, required this.onBack, required this.onRefresh});
  final EventDetail detail;
  final VoidCallback onBack, onRefresh;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = detail.summary;
    final now = ref.watch(eventDetailTimeProvider(detail));
    final enabled = detail.canSelectAt(now);
    Widget section(String title, List<Widget> content) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.lg),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: AppTextStyles.headlineSm),
          const SizedBox(height: AppSpacing.sm),
          ...content
        ]));
    Widget info(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: AppColors.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(text))
        ]));
    return Scaffold(
      body:
          CustomScrollView(key: PageStorageKey('event-${event.id}'), slivers: [
        SliverAppBar(
            pinned: true,
            expandedHeight: math.max(
                kToolbarHeight,
                math.min(MediaQuery.sizeOf(context).width * 9 / 16,
                    MediaQuery.sizeOf(context).height * .4)),
            leading: IconButton(
                tooltip: 'Quay lại',
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back)),
            actions: [
              IconButton(
                  tooltip: 'Làm mới sự kiện',
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh))
            ],
            title: const Text('Chi tiết sự kiện',
                maxLines: 1, overflow: TextOverflow.ellipsis),
            flexibleSpace: FlexibleSpaceBar(
                background: EventImage(
                    url: detail.bannerImageUrl?.isNotEmpty == true
                        ? detail.bannerImageUrl
                        : event.thumbnailImageUrl))),
        SliverPadding(
            padding: const EdgeInsets.all(AppSpacing.md),
            sliver: SliverList.list(children: [
              Text(
                  detail.categoryName?.isNotEmpty == true
                      ? detail.categoryName!
                      : 'Chưa có thông tin danh mục',
                  style: AppTextStyles.labelLg),
              const SizedBox(height: AppSpacing.sm),
              Text(event.name, style: AppTextStyles.headlineLg),
              const SizedBox(height: AppSpacing.sm),
              Align(
                  alignment: Alignment.centerLeft,
                  child: StatusBadge(
                      label:
                          enabled ? 'Đang mở bán' : detail.bookingLabelAt(now),
                      tone: enabled ? StatusTone.success : StatusTone.neutral)),
              const SizedBox(height: AppSpacing.md),
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.mobileGutter),
                      child: Column(children: [
                        info(Icons.calendar_month,
                            'Bắt đầu: ${formatGmt7(event.startTime)} (GMT+7)\nKết thúc: ${formatGmt7(event.endTime)} (GMT+7)'),
                        info(
                            Icons.location_on_outlined,
                            [detail.address, event.city]
                                    .whereType<String>()
                                    .where((s) => s.trim().isNotEmpty)
                                    .join(', ')
                                    .isEmpty
                                ? 'Chưa có thông tin địa điểm'
                                : [detail.address, event.city]
                                    .whereType<String>()
                                    .where((s) => s.trim().isNotEmpty)
                                    .join(', ')),
                        info(Icons.business_outlined,
                            'Ban tổ chức: ${detail.organizerName?.isNotEmpty == true ? detail.organizerName : 'Chưa có thông tin'}'),
                      ]))),
              section('Giới thiệu', [
                Text(detail.description?.trim().isNotEmpty == true
                    ? detail.description!
                    : 'Chưa có mô tả sự kiện.')
              ]),
              if (detail.imageZoneUrl?.isNotEmpty == true)
                section('Sơ đồ vị trí', [
                  const Text('Chụm hai ngón để phóng to sơ đồ.'),
                  AspectRatio(
                      aspectRatio: 16 / 9,
                      child: InteractiveViewer(
                          child: EventImage(
                              url: detail.imageZoneUrl, fit: BoxFit.contain))),
                ]),
              section('Thông tin loại vé', [
                if (detail.ticketTypes.isEmpty)
                  const EmptyStateWidget(
                      title: 'Chưa có thông tin loại vé',
                      icon: Icons.confirmation_number_outlined),
                for (final ticket in detail.ticketTypes)
                  Card(
                      margin: const EdgeInsets.only(bottom: AppSpacing.md),
                      shape: RoundedRectangleBorder(
                          borderRadius: AppRadius.card,
                          side: BorderSide(
                              color: AppColors.outline.withValues(alpha: .2))),
                      child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(ticket.name,
                                    style: AppTextStyles.headlineSm),
                                const SizedBox(height: AppSpacing.sm),
                                Text(formatVnd(ticket.price),
                                    style: AppTextStyles.headlineSm.copyWith(
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w700)),
                                if (ticket.description?.isNotEmpty == true)
                                  Padding(
                                      padding: const EdgeInsets.only(
                                          top: AppSpacing.sm),
                                      child: Text(ticket.description!,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium
                                              ?.copyWith(
                                                  color: AppColors
                                                      .onSurfaceVariant,
                                                  height: 1.5))),
                                const SizedBox(height: AppSpacing.md),
                                StatusBadge(
                                    label: !now.isBefore(event.startTime) ||
                                            !now.isBefore(ticket.saleEndTime)
                                        ? 'Đã đóng bán vé'
                                        : switch (ticket.salesStatus) {
                                            EventSalesStatus.onSale =>
                                              'Đang mở bán • Còn ${ticket.remainingQuantity} vé',
                                            EventSalesStatus.soldOut =>
                                              'Hết vé',
                                            EventSalesStatus.notOnSale =>
                                              'Chưa mở bán',
                                            EventSalesStatus.salesEnded =>
                                              'Đã đóng bán vé',
                                            EventSalesStatus.unavailable =>
                                              'Chưa khả dụng',
                                          }),
                                const SizedBox(height: AppSpacing.md),
                                Container(
                                    width: double.infinity,
                                    padding:
                                        const EdgeInsets.all(AppSpacing.sm),
                                    decoration: const BoxDecoration(
                                        color: AppColors.surfaceContainerLow,
                                        borderRadius: AppRadius.field),
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text('Thời gian bán (GMT+7)',
                                              style: AppTextStyles.labelLg),
                                          const SizedBox(height: AppSpacing.sm),
                                          Text(
                                              'Mở bán: ${formatGmt7(ticket.saleStartTime)}',
                                              style: AppTextStyles.bodySm
                                                  .copyWith(height: 1.5)),
                                          const SizedBox(height: AppSpacing.xs),
                                          Text(
                                              'Đóng bán: ${formatGmt7(ticket.saleEndTime)}',
                                              style: AppTextStyles.bodySm
                                                  .copyWith(height: 1.5)),
                                        ])),
                              ]))),
                const Text('Giá và số lượng được kiểm tra lại ở bước chọn vé.',
                    style: AppTextStyles.bodySm),
              ]),
              if (detail.suggestedEvents.isNotEmpty)
                section('Có thể bạn quan tâm', [
                  for (final suggestion
                      in detail.suggestedEvents.where((e) => e.id != event.id))
                    Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: EventCard(
                            event: suggestion,
                            onTap: () => context.pushNamed(AppRoute.event.name,
                                pathParameters: {'id': '${suggestion.id}'}))),
                ]),
            ])),
      ]),
      bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                        event.startingPrice == null
                            ? 'Chưa có giá vé'
                            : 'Từ ${formatVnd(event.startingPrice!)}',
                        style: AppTextStyles.labelLg),
                    const SizedBox(height: AppSpacing.sm),
                    AppButton(
                        label: detail.bookingLabelAt(now),
                        onPressed: enabled
                            ? () => context.pushNamed(
                                AppRoute.selectTickets.name,
                                pathParameters: {'id': '${event.id}'})
                            : null),
                  ]))),
    );
  }
}

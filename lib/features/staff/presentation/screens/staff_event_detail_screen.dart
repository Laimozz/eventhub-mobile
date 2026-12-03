import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../../core/widgets/status_badge.dart';
import '../../../events/presentation/widgets/event_image.dart';
import '../controllers/staff_event_detail_controller.dart';
import '../widgets/stats_summary_grid.dart';

class StaffEventDetailScreen extends ConsumerStatefulWidget {
  const StaffEventDetailScreen({super.key, required this.eventId});
  final String eventId;
  @override
  ConsumerState<StaffEventDetailScreen> createState() =>
      _StaffEventDetailScreenState();
}

class _StaffEventDetailScreenState extends ConsumerState<StaffEventDetailScreen>
    with WidgetsBindingObserver {
  int? get id {
    final value = int.tryParse(widget.eventId);
    return RegExp(r'^[1-9][0-9]*$').hasMatch(widget.eventId) &&
            value != null &&
            value <= 2147483647
        ? value
        : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final value = id;
    if (value == null) return;
    ref.invalidate(staffTicketStatsProvider(value));
    ref.invalidate(staffEventDetailControllerProvider(value));
    try {
      await ref.read(staffEventDetailControllerProvider(value).future);
    } catch (_) {/* Render error. */}
  }

  Future<void> _open(AppRoute route) async {
    final value = id;
    await context.pushNamed(route.name, pathParameters: {'id': '$value'});
    if (mounted && id == value) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final value = id;
    final data = value == null
        ? null
        : ref.watch(staffEventDetailControllerProvider(value));
    return Scaffold(
        appBar: AppBar(
            title: const Text('Chi tiết sự kiện'),
            leading: IconButton(
                tooltip: 'Danh sách phân công',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.goNamed(AppRoute.staffEvents.name)),
            actions: [
              IconButton(
                  tooltip: 'Làm mới chi tiết',
                  onPressed: data?.isLoading == false
                      ? () => unawaited(_refresh())
                      : null,
                  icon: const Icon(Icons.refresh))
            ]),
        body: SafeArea(
            child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    children: [
                      if (value == null)
                        const ErrorStateWidget(
                            message: 'Mã sự kiện không hợp lệ.')
                      else
                        data!.when(
                            skipLoadingOnRefresh: false,
                            skipLoadingOnReload: false,
                            loading: () => const LoadingIndicator(),
                            error: (error, _) => ErrorStateWidget(
                                message: error is ServerException &&
                                        [403, 404].contains(error.status)
                                    ? 'Bạn không có quyền truy cập sự kiện này hoặc sự kiện không còn khả dụng.'
                                    : 'Không thể tải chi tiết và thống kê sự kiện.',
                                onRetry: () => unawaited(_refresh())),
                            data: (dashboard) {
                              if (dashboard == null) {
                                return const SizedBox.shrink();
                              }
                              final e = dashboard.event;
                              return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Card(
                                        shape: const RoundedRectangleBorder(
                                            borderRadius: AppRadius.button),
                                        color: AppColors.slateSurface,
                                        child: Padding(
                                            padding: const EdgeInsets.all(
                                                AppSpacing.md),
                                            child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                children: [
                                                  Text(e.eventName,
                                                      style: AppTextStyles
                                                          .headlineMd
                                                          .copyWith(
                                                              color: AppColors
                                                                  .onPrimary)),
                                                  const SizedBox(
                                                      height: AppSpacing.sm),
                                                  Wrap(
                                                      spacing: AppSpacing.sm,
                                                      runSpacing: AppSpacing.sm,
                                                      children: [
                                                        StatusBadge(
                                                            label: e.eventStatus ??
                                                                'Chưa rõ trạng thái'),
                                                        StatusBadge(
                                                            label:
                                                                'Phân công: ${e.staffStatus ?? 'Chưa xác định'}')
                                                      ]),
                                                  const SizedBox(
                                                      height: AppSpacing.md),
                                                  Text(
                                                      '${formatGmt7(e.startTime)} – ${formatGmt7(e.endTime)} (GMT+7)',
                                                      style: AppTextStyles
                                                          .bodyMd
                                                          .copyWith(
                                                              color: AppColors
                                                                  .onPrimary)),
                                                  Text(
                                                      '${e.venueAddress ?? 'Chưa có địa điểm'}${e.venueCity == null ? '' : ', ${e.venueCity}'}',
                                                      style: AppTextStyles
                                                          .bodyMd
                                                          .copyWith(
                                                              color: AppColors
                                                                  .onPrimary)),
                                                ]))),
                                    const SizedBox(height: AppSpacing.md),
                                    SizedBox(
                                        height: 144,
                                        child: EventImage(
                                            url: e.bannerImageUrl ??
                                                e.thumbnailImageUrl)),
                                    const SizedBox(height: AppSpacing.md),
                                    Text(
                                        'Sức chứa: ${e.venueCapacity?.toString() ?? 'Chưa có thông tin'}'),
                                    if (e.organizerName != null)
                                      Text('Ban tổ chức: ${e.organizerName}'),
                                    Text(
                                        'Phân công lúc: ${formatGmt7(e.assignedAt)} (GMT+7)'),
                                    if (e.description?.isNotEmpty == true)
                                      Text(e.description!),
                                    const SizedBox(height: AppSpacing.md),
                                    StatsSummaryGrid(stats: dashboard.stats),
                                    if (e.imageZoneUrl?.isNotEmpty == true) ...[
                                      const SizedBox(height: AppSpacing.md),
                                      const Text('Sơ đồ khu vực'),
                                      SizedBox(
                                          height: 200,
                                          child:
                                              EventImage(url: e.imageZoneUrl))
                                    ],
                                    const SizedBox(height: AppSpacing.lg),
                                    const Text(
                                        'Tra cứu thủ công chưa được triển khai; nút tra cứu mở màn hình tạm.'),
                                    const SizedBox(height: AppSpacing.sm),
                                    AppButton(
                                        label: 'Quét mã QR',
                                        leading:
                                            const Icon(Icons.qr_code_scanner),
                                        onPressed: () =>
                                            unawaited(_open(AppRoute.scan))),
                                    const SizedBox(height: AppSpacing.sm),
                                    AppButton(
                                        label: 'Tra cứu thủ công',
                                        variant: AppButtonVariant.outlined,
                                        leading: const Icon(Icons.keyboard),
                                        onPressed: () =>
                                            unawaited(_open(AppRoute.lookup))),
                                  ]);
                            }),
                    ]))));
  }
}

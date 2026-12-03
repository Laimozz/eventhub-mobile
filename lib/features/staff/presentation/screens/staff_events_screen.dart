import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../auth/presentation/screens/session_controls.dart';
import '../../domain/models/staff_assigned_event.dart';
import '../controllers/staff_events_controller.dart';
import '../widgets/staff_event_card.dart';

class StaffEventsScreen extends ConsumerStatefulWidget {
  const StaffEventsScreen({super.key});
  @override
  ConsumerState<StaffEventsScreen> createState() => _StaffEventsScreenState();
}

class _StaffEventsScreenState extends ConsumerState<StaffEventsScreen>
    with WidgetsBindingObserver {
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
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(staffEventsControllerProvider.notifier).refresh());
    }
  }

  Future<void> _date() async {
    final current =
        ref.read(staffEventsControllerProvider.notifier).filter.date;
    final date = await showDatePicker(
        context: context,
        initialDate:
            current == null ? DateTime.now().toUtc() : DateTime.parse(current),
        firstDate: DateTime(2000),
        lastDate: DateTime(2100));
    if (!mounted || date == null) return;
    final value =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    await ref
        .read(staffEventsControllerProvider.notifier)
        .setFilter(StaffEventFilter(date: value));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(staffEventsControllerProvider);
    final controller = ref.read(staffEventsControllerProvider.notifier);
    final user = ref.watch(authControllerProvider).user;
    return Scaffold(
        appBar: AppBar(title: const Text('Sự kiện phân công'), actions: [
          IconButton(
              tooltip: 'Hồ sơ',
              onPressed: () => context.pushNamed(AppRoute.profile.name),
              icon: const Icon(Icons.person_outline)),
          IconButton(
              tooltip: 'Làm mới sự kiện',
              onPressed: state.isLoading
                  ? null
                  : () => unawaited(controller.refresh()),
              icon: const Icon(Icons.refresh))
        ]),
        body: SafeArea(
            child: RefreshIndicator(
                onRefresh: controller.refresh,
                child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      Text(
                          user?.fullName.trim().isNotEmpty == true
                              ? user!.fullName
                              : 'Nhân viên sự kiện',
                          style: AppTextStyles.headlineSm),
                      const Text('Danh sách phân công của bạn'),
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            ChoiceChip(
                                label: const Text('Tất cả'),
                                selected: controller.filter.date == null &&
                                    controller.filter.status == null,
                                onSelected: (_) => unawaited(controller
                                    .setFilter(const StaffEventFilter()))),
                            for (final status in StaffEventStatusFilter.values)
                              ChoiceChip(
                                  label: Text(status.label),
                                  selected: controller.filter.date == null &&
                                      controller.filter.status == status,
                                  onSelected: (_) => unawaited(
                                      controller.setFilter(
                                          StaffEventFilter(status: status)))),
                            ActionChip(
                                avatar: const Icon(Icons.calendar_month),
                                label:
                                    Text(controller.filter.date ?? 'Chọn ngày'),
                                onPressed: () => unawaited(_date())),
                          ]),
                      if (controller.filter.date != null)
                        const Text(
                            'Lọc ngày bắt đầu theo UTC của máy chủ; bộ lọc trạng thái không áp dụng cùng lúc.'),
                      const SizedBox(height: AppSpacing.md),
                      state.when(
                          skipLoadingOnRefresh: false,
                          skipLoadingOnReload: false,
                          loading: () => const LoadingIndicator(),
                          error: (_, __) => ErrorStateWidget(
                              message: 'Không thể tải sự kiện phân công.',
                              onRetry: () => unawaited(controller.refresh())),
                          data: (events) => Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                        '${events.length} sự kiện trong kết quả',
                                        style: AppTextStyles.labelLg),
                                    if (events.isEmpty)
                                      const EmptyStateWidget(
                                          title:
                                              'Bạn hiện chưa có ca làm việc nào được phân công',
                                          message:
                                              'Thử đổi bộ lọc hoặc liên hệ ban tổ chức.'),
                                    for (final e in events)
                                      Padding(
                                          padding: const EdgeInsets.only(
                                              top: AppSpacing.md),
                                          child: StaffEventCard(
                                              key: ValueKey(e.assignmentId),
                                              event: e,
                                              onDetail: () => context.pushNamed(
                                                      AppRoute.staffEvent.name,
                                                      pathParameters: {
                                                        'id': '${e.eventId}'
                                                      }))),
                                  ])),
                      const SizedBox(height: AppSpacing.lg),
                      const LogoutButton(),
                    ]))));
  }
}

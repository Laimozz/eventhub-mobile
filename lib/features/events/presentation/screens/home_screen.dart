import '../../../notifications/presentation/widgets/notification_bell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../payment/presentation/widgets/payment_recovery_action.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_shadows.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../controllers/home_events_controller.dart';
import '../widgets/event_card.dart';
import '../widgets/category_chip.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(homeEventsControllerProvider);
    void explore() => context.goNamed(AppRoute.explore.name);
    return SafeArea(
        bottom: false,
        child: Column(children: [
          const DecoratedBox(
              decoration: BoxDecoration(
                  color: AppColors.surface, boxShadow: AppShadows.header),
              child: Padding(
                  padding: EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                  child: Row(children: [
                    Icon(Icons.local_activity, color: AppColors.primary),
                    SizedBox(width: AppSpacing.sm),
                    Expanded(
                        child: Text('EventHub Mobile',
                            style: AppTextStyles.headlineSm)),
                    PaymentRecoveryAction(),
                    NotificationBell(),
                  ]))),
          Expanded(
              child: RefreshIndicator(
                  onRefresh:
                      ref.read(homeEventsControllerProvider.notifier).refresh,
                  child: ListView(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        const Text('Xin chào, khám phá trải nghiệm mới!',
                            style: AppTextStyles.bodySm),
                        const SizedBox(height: AppSpacing.sm),
                        Material(
                            color: AppColors.surfaceContainer,
                            shape: AppRadius.pill,
                            child: InkWell(
                                customBorder: AppRadius.pill,
                                onTap: explore,
                                child: const Padding(
                                    padding:
                                        EdgeInsets.all(AppSpacing.mobileGutter),
                                    child: Row(children: [
                                      Icon(Icons.search),
                                      SizedBox(width: AppSpacing.sm),
                                      Expanded(
                                          child:
                                              Text('Tìm sự kiện, địa điểm…')),
                                      Icon(Icons.tune)
                                    ])))),
                        const SizedBox(height: AppSpacing.md),
                        ...state.when(
                            skipLoadingOnRefresh: false,
                            data: (data) => [
                                  if (data.events.items.isNotEmpty) ...[
                                    const Text('Khám phá cùng EventHub',
                                        style: AppTextStyles.headlineSm),
                                    const SizedBox(height: AppSpacing.sm),
                                    EventCard(
                                        event: data.events.items.first,
                                        variant: EventCardVariant.poster,
                                        onTap: () => context.pushNamed(
                                                AppRoute.event.name,
                                                pathParameters: {
                                                  'id':
                                                      '${data.events.items.first.id}'
                                                })),
                                    const SizedBox(height: AppSpacing.md),
                                  ],
                                  SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(children: [
                                        CategoryChip(
                                            label: 'Tất cả',
                                            selected: true,
                                            icon: Icons.grid_view,
                                            onSelected: explore),
                                        for (final category in data.categories)
                                          Padding(
                                              padding: const EdgeInsets.only(
                                                  left: AppSpacing.sm),
                                              child: CategoryChip(
                                                  label: category.name,
                                                  onSelected: explore)),
                                      ])),
                                  const SizedBox(height: AppSpacing.md),
                                  Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        const Text('Sự kiện sắp & đang diễn ra',
                                            style: AppTextStyles.headlineSm),
                                        TextButton(
                                            onPressed: explore,
                                            child: const Text('Xem tất cả'))
                                      ]),
                                  if (data.events.items.isEmpty)
                                    const EmptyStateWidget(
                                        title:
                                            'Chưa có sự kiện nào sắp diễn ra',
                                        message:
                                            'Kéo xuống để làm mới hoặc quay lại sau.',
                                        icon: Icons.event_outlined),
                                  for (final event in data.events.items)
                                    Padding(
                                        padding: const EdgeInsets.only(
                                            top: AppSpacing.mobileGutter),
                                        child: EventCard(
                                            event: event,
                                            onTap: () => context.pushNamed(
                                                    AppRoute.event.name,
                                                    pathParameters: {
                                                      'id': '${event.id}'
                                                    }))),
                                  if (data.events.hasNext)
                                    TextButton(
                                        onPressed: explore,
                                        child: const Text(
                                            'Khám phá thêm sự kiện')),
                                  if (data.events.items.isNotEmpty) ...[
                                    const SizedBox(height: AppSpacing.lg),
                                    const Text('Khám phá theo thành phố',
                                        style: AppTextStyles.headlineSm),
                                    const SizedBox(height: AppSpacing.sm),
                                    // Available cities from this snapshot only; no invented
                                    // counts, distance or future Explore filter contract.
                                    Wrap(spacing: AppSpacing.sm, children: [
                                      for (final city in data.events.items
                                          .map((e) => e.city)
                                          .where((c) => c.isNotEmpty)
                                          .toSet())
                                        CategoryChip(
                                            label: city,
                                            icon: Icons.location_city,
                                            onSelected: explore),
                                    ]),
                                  ],
                                ],
                            loading: () => const [_HomeLoading()],
                            error: (_, __) => [
                                  ErrorStateWidget(
                                      message:
                                          'Không thể tải sự kiện. Kiểm tra kết nối và thử lại.',
                                      onRetry: () => ref
                                          .read(homeEventsControllerProvider
                                              .notifier)
                                          .refresh()),
                                ]),
                      ]))),
        ]));
  }
}

/// CUS-01 card-shaped loading adaptation. No additional shimmer dependency.
class _HomeLoading extends StatefulWidget {
  const _HomeLoading();
  @override
  State<_HomeLoading> createState() => _HomeLoadingState();
}

class _HomeLoadingState extends State<_HomeLoading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);
  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        const LoadingIndicator(label: 'Đang tải sự kiện'),
        const SizedBox(height: AppSpacing.md),
        ExcludeSemantics(
            child: FadeTransition(
                opacity: Tween<double>(begin: .35, end: .8).animate(_animation),
                child: const AspectRatio(
                    aspectRatio: 16 / 9,
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: AppColors.surfaceContainerHighest,
                            borderRadius: AppRadius.card))))),
      ]);
}

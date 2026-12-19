import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/widgets/app_search_field.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../domain/models/event_filter.dart';
import '../controllers/explore_events_controller.dart';
import '../widgets/event_card.dart';
import '../widgets/category_chip.dart';
import '../widgets/filter_bottom_sheet.dart';

class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});
  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  late final TextEditingController _search =
      TextEditingController(text: ref.read(eventFilterStateProvider).search);
  final _scroll = ScrollController();
  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(eventFilterStateProvider);
    final result = ref.watch(exploreEventsControllerProvider);
    final categories = ref.watch(categoriesProvider);
    final controller = ref.read(exploreEventsControllerProvider.notifier);
    ref.listen(eventFilterStateProvider, (previous, next) {
      if (_search.text.trim() != next.search) _search.text = next.search;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
    Future<void> filters() async {
      final selected = await showModalBottomSheet<EventFilter>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => FilterBottomSheet(
              filter: filter, categories: categories.valueOrNull ?? []));
      if (selected != null && mounted) controller.applyFilter(selected);
    }

    return SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Khám phá sự kiện',
                        style: AppTextStyles.headlineSm),
                    const SizedBox(height: AppSpacing.sm),
                    Row(children: [
                      Expanded(
                          child: AppSearchField(
                              controller: _search,
                              onChanged: controller.updateSearch,
                              onClear: () {
                                _search.clear();
                                controller.updateSearch('');
                              })),
                      IconButton(
                          tooltip: 'Bộ lọc sự kiện',
                          onPressed: filters,
                          icon: const Icon(Icons.tune))
                    ]),
                  ])),
          Expanded(
              child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    final data = result.valueOrNull;
                    if (notification.depth == 0 &&
                        notification.metrics.extentAfter < 300 &&
                        !result.isLoading &&
                        data != null &&
                        !data.moreError) {
                      controller.loadNextPage();
                    }
                    return false;
                  },
                  child: ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      children: [
                        categories.when(
                            data: (items) => SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(children: [
                                  CategoryChip(
                                      label: 'Tất cả',
                                      selected: filter.categoryId == null,
                                      onSelected: () => controller.applyFilter(
                                          EventFilter(
                                              search: filter.search,
                                              city: filter.city,
                                              fromDate: filter.fromDate,
                                              toDate: filter.toDate))),
                                  for (final category in items)
                                    Padding(
                                        padding: const EdgeInsets.only(
                                            left: AppSpacing.sm),
                                        child: CategoryChip(
                                            label: category.name,
                                            selected: category.id ==
                                                filter.categoryId,
                                            onSelected: () => controller
                                                .applyFilter(EventFilter(
                                                    search: filter.search,
                                                    city: filter.city,
                                                    categoryId: category.id,
                                                    fromDate: filter.fromDate,
                                                    toDate: filter.toDate)))),
                                ])),
                            error: (_, __) => TextButton(
                                onPressed: () =>
                                    ref.invalidate(categoriesProvider),
                                child: const Text('Thử tải lại danh mục')),
                            loading: () => result.isLoading ||
                                    result.valueOrNull?.loadingMore == true
                                ? const SizedBox.shrink()
                                : const LoadingIndicator(
                                    label: 'Đang tải danh mục')),
                        if (!filter.isEmpty) ...[
                          Text([
                            if (filter.search.isNotEmpty)
                              'Tên: ${filter.search}',
                            if (filter.city != null) filter.city!,
                            if (filter.fromDate != null)
                              'Từ ${formatGmt7(filter.fromDate!, pattern: 'dd/MM/yyyy')}',
                            if (filter.toDate != null)
                              'Đến ${formatGmt7(filter.toDate!, pattern: 'dd/MM/yyyy')}'
                          ].join(' • ')),
                          TextButton(
                              onPressed: controller.clear,
                              child: const Text('Xóa tất cả bộ lọc')),
                        ],
                        ...result.when(
                            skipLoadingOnReload: false,
                            skipLoadingOnRefresh: false,
                            loading: () => const [
                                  LoadingIndicator(label: 'Đang tìm sự kiện')
                                ],
                            error: (_, __) => [
                                  ErrorStateWidget(
                                      message:
                                          'Không thể tải sự kiện. Vui lòng thử lại.',
                                      onRetry: controller.retry)
                                ],
                            data: (data) => [
                                  Text('${data.page.totalElements} sự kiện',
                                      style: AppTextStyles.labelLg),
                                  if (data.page.items.isEmpty)
                                    const EmptyStateWidget(
                                        title:
                                            'Không tìm thấy sự kiện phù hợp với bộ lọc',
                                        icon: Icons.search_off),
                                  for (final event in data.page.items)
                                    Padding(
                                        padding: const EdgeInsets.only(
                                            top: AppSpacing.md),
                                        child: EventCard(
                                            event: event,
                                            variant: EventCardVariant.poster,
                                            onTap: () => context.pushNamed(
                                                    AppRoute.event.name,
                                                    pathParameters: {
                                                      'id': '${event.id}'
                                                    }))),
                                  if (data.loadingMore)
                                    const LoadingIndicator(
                                        label: 'Đang tải thêm'),
                                  if (data.moreError)
                                    ErrorStateWidget(
                                        message:
                                            'Không thể tải trang tiếp theo.',
                                        onRetry: controller.loadNextPage)
                                  else if (data.page.hasNext &&
                                      !data.loadingMore)
                                    TextButton(
                                        onPressed: controller.loadNextPage,
                                        child: const Text('Tải thêm')),
                                ]),
                      ]))),
        ]));
  }
}

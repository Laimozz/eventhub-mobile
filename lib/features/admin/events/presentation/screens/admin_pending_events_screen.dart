import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../../app/router/route_names.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/errors/exceptions.dart';
import '../../../../../core/widgets/app_button.dart';
import '../../../../../core/widgets/loading_indicator.dart';
import '../../../../../core/widgets/error_state_widget.dart';
import '../../../../../core/widgets/empty_state_widget.dart';
import '../controllers/admin_pending_events_controller.dart';
import '../widgets/admin_pending_event_card.dart';

String adminReviewReadError(Object error) => error is ServerException
    ? switch (error.status) {
        401 => 'Phiên chưa được xác thực. Hãy thử lại hoặc đăng nhập lại.',
        403 => 'Bạn không có quyền xem hồ sơ quản trị.',
        404 => 'Không tìm thấy sự kiện.',
        409 => 'Sự kiện không còn chờ duyệt hoặc hồ sơ đã thay đổi.',
        _ => 'Không tải được dữ liệu. Hãy thử lại.',
      }
    : 'Không tải được dữ liệu. Hãy kiểm tra kết nối và thử lại.';

class AdminPendingEventsScreen extends ConsumerWidget {
  const AdminPendingEventsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(adminPendingEventsProvider);
    final controller = ref.read(adminPendingEventsProvider.notifier);
    return SafeArea(
        top: false,
        child: Column(children: [
          Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(children: [
                Expanded(
                    child: Text('Chờ duyệt',
                        style: Theme.of(context).textTheme.headlineMedium)),
                IconButton(
                    tooltip: 'Làm mới danh sách',
                    onPressed: value.isLoading ? null : controller.refresh,
                    icon: const Icon(Icons.refresh)),
              ])),
          Expanded(
              child: value.when(
            loading: () => const LoadingIndicator(),
            error: (e, _) => SingleChildScrollView(
                child: ErrorStateWidget(
                    message: adminReviewReadError(e),
                    onRetry: controller.refresh)),
            data: (s) => s == null
                ? const SizedBox.shrink()
                : RefreshIndicator(
                    onRefresh: controller.refresh,
                    child: ListView(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          if (s.items.isEmpty)
                            const EmptyStateWidget(
                                title: 'Không có sự kiện chờ duyệt',
                                message:
                                    'Danh sách hiện tại không có hồ sơ cần xét duyệt.'),
                          for (final e in s.items)
                            AdminPendingEventCard(
                                event: e,
                                onOpen: () => context.goNamed(
                                    AppRoute.adminReview.name,
                                    pathParameters: {'eventId': '${e.id}'})),
                          if (s.message != null)
                            Semantics(
                                liveRegion: true, child: Text(s.message!)),
                          if (s.hasNext) const SizedBox(height: AppSpacing.md),
                          if (s.hasNext)
                            AppButton(
                                label: 'Tải thêm',
                                onPressed:
                                    s.loadingMore ? null : controller.loadMore,
                                isLoading: s.loadingMore),
                        ])),
          )),
        ]));
  }
}

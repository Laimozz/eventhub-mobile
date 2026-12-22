import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/redirect_policy.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../controllers/notifications_controller.dart';
import '../widgets/notification_item_tile.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (!notificationsAllowed(auth)) {
      return const Scaffold(
          body: SafeArea(child: Text('Tài khoản không hỗ trợ thông báo.')));
    }
    final state = ref.watch(notificationsControllerProvider);
    final count = ref.watch(unreadCountProvider);
    final controller = ref.read(notificationsControllerProvider.notifier);
    final data = state.asData?.value;
    final busy =
        data == null || data.busy || data.loadingMore || data.uncertain;
    return Scaffold(
        appBar: AppBar(
            title: const Text('Thông báo'),
            leading: IconButton(
                tooltip: 'Quay lại',
                icon: const Icon(Icons.arrow_back),
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go(landingFor(auth));
                  }
                })),
        body: SafeArea(
            child: RefreshIndicator(
                onRefresh: controller.refresh,
                child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    children: [
                      Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(children: [
                              Expanded(
                                  child: Text(
                                      count.asData?.value == null
                                          ? 'Chưa có số lượng mới'
                                          : '${count.asData!.value} chưa đọc',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium)),
                              const SizedBox(width: AppSpacing.sm),
                              AppButton(
                                  label: 'Làm mới',
                                  onPressed: data?.busy == true
                                      ? null
                                      : controller.refresh,
                                  variant: AppButtonVariant.text),
                            ]),
                            const SizedBox(height: AppSpacing.sm),
                            AppButton(
                                label: 'Đánh dấu tất cả đã đọc',
                                onPressed: busy || count.asData?.value == 0
                                    ? null
                                    : () => controller.markRead(null),
                                variant: AppButtonVariant.outlined),
                          ]),
                      const SizedBox(height: AppSpacing.md),
                      if (count.hasError)
                        const Text(
                            'Chưa tải được số chưa đọc. Làm mới để kiểm tra.'),
                      state.when(
                          skipLoadingOnReload: false,
                          skipLoadingOnRefresh: false,
                          loading: () => const LoadingIndicator(),
                          error: (_, __) => ErrorStateWidget(
                              message: 'Không tải được thông báo.',
                              onRetry: controller.refresh),
                          data: (s) {
                            if (s == null) return const SizedBox();
                            return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (s.message != null)
                                    Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: AppSpacing.sm),
                                        child: Text(s.message!,
                                            semanticsLabel: s.message)),
                                  if (s.busy)
                                    const LoadingIndicator(
                                        label: 'Đang cập nhật trạng thái…'),
                                  if (s.items.isEmpty)
                                    const EmptyStateWidget(
                                        title: 'Bạn không có thông báo mới',
                                        message:
                                            'Các cập nhật dành cho tài khoản sẽ xuất hiện tại đây.',
                                        icon: Icons.notifications_none),
                                  for (final item in s.items)
                                    NotificationItemTile(
                                        key: ValueKey(item.id),
                                        item: item,
                                        onRead: s.busy ||
                                                s.loadingMore ||
                                                s.uncertain
                                            ? null
                                            : () =>
                                                controller.markRead(item.id)),
                                  if (s.loadingMore) const LoadingIndicator(),
                                  if (s.hasNext)
                                    AppButton(
                                        label: 'Tải thêm',
                                        onPressed:
                                            busy ? null : controller.loadMore),
                                ]);
                          }),
                    ]))));
  }
}

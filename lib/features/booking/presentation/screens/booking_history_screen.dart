import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../controllers/booking_history_controller.dart';
import '../widgets/booking_history_card.dart';

class BookingHistoryScreen extends ConsumerWidget {
  const BookingHistoryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(bookingHistoryControllerProvider);
    final controller = ref.read(bookingHistoryControllerProvider.notifier);
    return Scaffold(
        appBar: AppBar(
            title: const Text('Lịch sử đặt vé'),
            leading: IconButton(
                tooltip: 'Về vé của tôi',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.goNamed(AppRoute.tickets.name))),
        body: SafeArea(
            child: RefreshIndicator(
                onRefresh: controller.refresh,
                child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      state.when(
                          skipLoadingOnRefresh: false,
                          skipLoadingOnReload: false,
                          loading: () => const LoadingIndicator(),
                          error: (_, __) => ErrorStateWidget(
                              message: 'Không thể tải lịch sử đặt vé.',
                              onRetry: () => unawaited(controller.refresh())),
                          data: (data) => Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                        '${data.totalElements} đơn · Mới nhất trước'),
                                    const SizedBox(height: AppSpacing.md),
                                    if (data.items.isEmpty)
                                      const EmptyStateWidget(
                                          title: 'Bạn chưa có đơn đặt vé nào',
                                          message:
                                              'Các đơn đặt vé của bạn sẽ xuất hiện tại đây.'),
                                    for (final b in data.items)
                                      Padding(
                                          padding: const EdgeInsets.only(
                                              bottom: AppSpacing.md),
                                          child: BookingHistoryCard(
                                              booking: b,
                                              onDetail: () => context.pushNamed(
                                                      AppRoute.booking.name,
                                                      pathParameters: {
                                                        'id': '${b.id}'
                                                      }))),
                                    if (data.moreError)
                                      const Text(
                                          'Chưa tải được trang tiếp theo. Hãy thử lại.'),
                                    if (data.hasNext)
                                      AppButton(
                                          label: 'Tải thêm đơn',
                                          isLoading: data.loadingMore,
                                          onPressed: data.loadingMore
                                              ? null
                                              : () => unawaited(
                                                  controller.loadMore())),
                                  ])),
                    ]))));
  }
}

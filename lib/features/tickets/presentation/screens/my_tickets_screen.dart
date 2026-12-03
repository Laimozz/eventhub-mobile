import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../domain/models/electronic_ticket.dart';
import '../controllers/my_tickets_controller.dart';
import '../widgets/ticket_card_widget.dart';
import '../widgets/ticket_qr_modal.dart';

class MyTicketsScreen extends ConsumerStatefulWidget {
  const MyTicketsScreen({super.key, this.bookingId});
  final int? bookingId;
  @override
  ConsumerState<MyTicketsScreen> createState() => _MyTicketsScreenState();
}

class _MyTicketsScreenState extends ConsumerState<MyTicketsScreen>
    with WidgetsBindingObserver {
  MyTicketsController? _controller;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_controller != null) unawaited(_controller!.refresh());
    } else {
      _controller?.suspend();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = myTicketsControllerProvider(widget.bookingId);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    _controller = controller;
    return SafeArea(
        bottom: false,
        child: RefreshIndicator(
            onRefresh: controller.refresh,
            child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const Text('Vé của tôi', style: AppTextStyles.headlineLg),
                  Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                          onPressed: () =>
                              context.pushNamed(AppRoute.bookings.name),
                          icon: const Icon(Icons.receipt_long),
                          label: const Text('Lịch sử đặt vé'))),
                  const Text('Xuất trình mã QR tại cửa soát vé sự kiện.'),
                  if (widget.bookingId != null)
                    Row(children: [
                      Expanded(child: Text('Vé của đơn #${widget.bookingId}')),
                      TextButton(
                          onPressed: () =>
                              context.goNamed(AppRoute.tickets.name),
                          child: const Text('Tất cả đơn'))
                    ]),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final filter in TicketFilter.values)
                          ChoiceChip(
                              label: Text(filter.label),
                              selected: controller.filter == filter,
                              onSelected: (_) =>
                                  unawaited(controller.changeFilter(filter))),
                      ]),
                  const SizedBox(height: AppSpacing.md),
                  state.when(
                      skipLoadingOnRefresh: false,
                      skipLoadingOnReload: false,
                      loading: () => const LoadingIndicator(),
                      error: (_, __) => ErrorStateWidget(
                          message:
                              'Không thể tải vé. Hãy kiểm tra kết nối và thử lại.',
                          onRetry: () => unawaited(controller.refresh())),
                      data: (data) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (data.page.items.isEmpty)
                                  EmptyStateWidget(
                                      title: 'Chưa có vé trong mục này',
                                      message:
                                          'Vé chỉ xuất hiện sau khi máy chủ phát hành. Nếu vừa thanh toán, hãy làm mới để kiểm tra lại.',
                                      icon: Icons.confirmation_number_outlined,
                                      action: AppButton(
                                          label: 'Khám phá sự kiện',
                                          onPressed: () => context
                                              .goNamed(AppRoute.explore.name))),
                                for (final ticket in data.page.items)
                                  Padding(
                                      padding: const EdgeInsets.only(
                                          bottom: AppSpacing.md),
                                      child: TicketCardWidget(
                                          key: ValueKey(ticket.id),
                                          ticket: ticket,
                                          now: ref.read(ticketClockProvider)(),
                                          onEnlarge: () => unawaited(
                                              showDialog<void>(
                                                  context: context,
                                                  builder: (_) => TicketQrModal(
                                                      ticketId: ticket.id,
                                                      ownerId: data.ownerId!,
                                                      bookingId:
                                                          widget.bookingId))))),
                                if (data.moreError)
                                  const Text(
                                      'Không thể tải trang tiếp theo. Các vé hiện có vẫn được giữ lại.'),
                                if (data.page.hasNext)
                                  AppButton(
                                      label: data.moreError
                                          ? 'Thử tải thêm'
                                          : 'Tải thêm vé',
                                      isLoading: data.loadingMore,
                                      onPressed: data.loadingMore
                                          ? null
                                          : () =>
                                              unawaited(controller.loadMore())),
                              ])),
                ])));
  }
}

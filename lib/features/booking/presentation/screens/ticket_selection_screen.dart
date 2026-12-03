import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../events/presentation/controllers/event_detail_controller.dart';
import '../controllers/ticket_selection_controller.dart';
import '../widgets/ticket_type_item_card.dart';

class TicketSelectionScreen extends ConsumerStatefulWidget {
  const TicketSelectionScreen({super.key, required this.eventId});
  final String eventId;
  @override
  ConsumerState<TicketSelectionScreen> createState() =>
      _TicketSelectionScreenState();
}

class _TicketSelectionScreenState extends ConsumerState<TicketSelectionScreen> {
  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(covariant TicketSelectionScreen old) {
    super.didUpdateWidget(old);
    if (old.eventId != widget.eventId) _open();
  }

  void _open() {
    final id = parseEventId(widget.eventId);
    if (id != null) {
      Future.microtask(() {
        if (mounted) {
          ref.read(ticketSelectionControllerProvider.notifier).openEvent(id);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = parseEventId(widget.eventId);
    final selection = ref.watch(ticketSelectionControllerProvider);
    final controller = ref.read(ticketSelectionControllerProvider.notifier);
    final now = ref.read(bookingClockProvider)();
    void back() {
      if (context.canPop()) {
        context.pop();
      } else if (id != null) {
        context.goNamed(AppRoute.event.name, pathParameters: {'id': '$id'});
      } else {
        context.goNamed(AppRoute.home.name);
      }
    }

    final valid = id != null &&
        selection.eventId == id &&
        selection.phase == SelectionPhase.ready;
    Future<void> next() async {
      final draft = await controller.prepareCheckout();
      if (!context.mounted || draft == null || draft.eventId != id) return;
      await context.pushNamed(AppRoute.draftCheckout.name,
          pathParameters: {'eventId': '${draft.eventId}'});
      if (mounted &&
          ref.read(ticketSelectionControllerProvider).eventId == id &&
          ref.read(ticketSelectionControllerProvider).ownerId ==
              draft.ownerId) {
        controller.resumeSelection();
      }
    }

    final event = id == null
        ? null
        : ref.watch(eventDetailControllerProvider(id)).valueOrNull;
    String errorMessage(Object? error) => switch (error) {
          ServerException(status: 401) =>
            'Phiên đăng nhập không còn hợp lệ. Vui lòng đăng nhập lại.',
          ServerException(status: 403) => 'Tài khoản không được phép chọn vé.',
          ServerException(status: 404) =>
            'Sự kiện không tồn tại hoặc chưa thể đặt vé.',
          ServerException(status: 409) =>
            'Thông tin vé đã thay đổi. Vui lòng tải lại.',
          _ => 'Không thể tải loại vé. Kiểm tra kết nối và thử lại.',
        };
    return Scaffold(
      appBar: AppBar(
          title: const Text('Chọn vé'),
          leading: IconButton(
              tooltip: 'Quay lại',
              onPressed: back,
              icon: const Icon(Icons.arrow_back)),
          actions: [
            if (id != null)
              IconButton(
                  tooltip: 'Tải lại loại vé',
                  onPressed: selection.phase == SelectionPhase.loading
                      ? null
                      : () => controller.openEvent(id, refresh: true),
                  icon: const Icon(Icons.refresh))
          ]),
      body: SafeArea(
          child:
              ListView(padding: const EdgeInsets.all(AppSpacing.md), children: [
        if (id == null)
          const EmptyStateWidget(title: 'Mã sự kiện không hợp lệ')
        else ...[
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(event?.summary.name ?? 'Sự kiện #$id',
                            style: AppTextStyles.headlineSm),
                        if (event != null) ...[
                          Text(
                              '${formatGmt7(event.summary.startTime)} (GMT+7)'),
                          Text(event.summary.city)
                        ],
                      ]))),
          const SizedBox(height: AppSpacing.md),
          const Text('Chọn hạng vé', style: AppTextStyles.headlineSm),
          const Text(
              'Tối đa 100 vé tổng cộng, 100 vé mỗi loại và 20 loại vé. Chưa giữ vé hoặc tạo đơn.',
              style: AppTextStyles.bodySm),
          if (selection.eventId != id ||
              selection.phase == SelectionPhase.initial ||
              selection.phase == SelectionPhase.loading)
            const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: LoadingIndicator(label: 'Đang kiểm tra loại vé')),
          if (selection.eventId == id &&
              selection.phase == SelectionPhase.error)
            ErrorStateWidget(
                message: errorMessage(selection.error),
                onRetry: () => controller.openEvent(id, refresh: true)),
          if (valid) ...[
            if (selection.notice != null)
              Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Text(selection.notice!)),
            if (selection.tickets.isEmpty)
              const EmptyStateWidget(title: 'Chưa có loại vé khả dụng'),
            if (selection.tickets.isNotEmpty &&
                selection.tickets.every((t) => t.remainingQuantity == 0))
              const EmptyStateWidget(
                  title: 'Tất cả các loại vé đã được bán hết'),
            for (final ticket in selection.tickets)
              TicketTypeItemCard(
                  ticket: ticket,
                  quantity: selection.quantities[ticket.id] ?? 0,
                  now: now,
                  onIncrease: controller.canIncrease(ticket)
                      ? () => controller.change(ticket.id, 1)
                      : null,
                  onDecrease: (selection.quantities[ticket.id] ?? 0) > 0
                      ? () => controller.change(ticket.id, -1)
                      : null),
            TextButton(
                onPressed: () {
                  controller.reset();
                  back();
                },
                child: const Text('Bỏ lựa chọn')),
          ],
        ],
      ])),
      bottomNavigationBar: id == null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                            'Tạm tính (${selection.eventId == id ? selection.count : 0} vé): ${selection.eventId == id ? formatVnd(selection.total) : '0 đ'}',
                            style: AppTextStyles.labelLg),
                        const SizedBox(height: AppSpacing.sm),
                        AppButton(
                            label: 'Tiếp tục',
                            isLoading: selection.checking,
                            onPressed:
                                valid && selection.validAt(now) ? next : null),
                      ]))),
    );
  }
}

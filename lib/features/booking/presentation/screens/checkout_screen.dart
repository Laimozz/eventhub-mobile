import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../events/presentation/controllers/event_detail_controller.dart';
import '../../domain/models/booking_detail.dart';
import '../controllers/checkout_controller.dart';
import '../controllers/ticket_selection_controller.dart';
import '../widgets/booking_summary_card.dart';
import '../widgets/countdown_timer_widget.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key, this.eventId, this.bookingId});
  final String? eventId, bookingId;
  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen>
    with WidgetsBindingObserver {
  bool _redirecting = false;
  late CheckoutController _controller;
  @override
  void initState() {
    super.initState();
    _controller = ref.read(checkoutControllerProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  void _open() {
    Future.microtask(() {
      if (!mounted) return;
      final controller = ref.read(checkoutControllerProvider.notifier);
      controller.foreground(true, revalidate: false);
      final id = parseEventId(widget.bookingId ?? '');
      if (widget.bookingId != null && id != null) {
        unawaited(controller.open(id));
      } else {
        controller.beginDraft();
      }
    });
  }

  @override
  void didUpdateWidget(covariant CheckoutScreen old) {
    super.didUpdateWidget(old);
    if (old.bookingId != widget.bookingId || old.eventId != widget.eventId) {
      _redirecting = false;
      _open();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref
        .read(checkoutControllerProvider.notifier)
        .foreground(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.foreground(false);
    super.dispose();
  }

  void _goBooking(int id) {
    if (_redirecting) return;
    _redirecting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        context.goNamed(AppRoute.checkout.name,
            pathParameters: {'bookingId': '$id'});
      } else {
        _redirecting = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(checkoutControllerProvider),
        selection = ref.watch(ticketSelectionControllerProvider);
    final controller = ref.read(checkoutControllerProvider.notifier);
    final id = parseEventId(widget.eventId ?? widget.bookingId ?? '');
    final draft = selection.draft;
    final isDraft = widget.eventId != null;
    final booking = state.booking;
    final validDraft = isDraft &&
        draft != null &&
        draft.eventId == id &&
        draft.ownerId == ref.watch(authControllerProvider).user?.id;
    final validBooking = !isDraft && booking != null && booking.id == id;
    final completedForRoute = isDraft &&
        booking != null &&
        booking.eventId == id &&
        state.createdFromEvent == id &&
        draft == null;
    if (completedForRoute) {
      _goBooking(booking.id);
    }
    final uncertain = state.phase == CheckoutPhase.uncertain;
    if (isDraft &&
        id != null &&
        !validDraft &&
        !state.submitting &&
        !uncertain &&
        !completedForRoute) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          context.goNamed(AppRoute.selectTickets.name,
              pathParameters: {'id': '$id'});
        }
      });
    }
    void back() {
      if (validDraft) {
        ref.read(ticketSelectionControllerProvider.notifier).resumeSelection();
      }
      if (context.canPop()) {
        context.pop();
      } else if (isDraft && id != null) {
        context.goNamed(AppRoute.selectTickets.name,
            pathParameters: {'id': '$id'});
      } else {
        context.goNamed(AppRoute.home.name);
      }
    }

    final user = ref.watch(authControllerProvider).user;
    final event = validDraft
        ? ref.watch(eventDetailControllerProvider(draft.eventId)).valueOrNull
        : null;
    String errorText(Object error) => switch (error) {
          ServerException(:final status) => switch (status) {
              400 => 'Dữ liệu đặt vé không hợp lệ (400).',
              401 => 'Phiên không hợp lệ. Vui lòng đăng nhập lại (401).',
              403 => 'Không có quyền đặt vé (403).',
              404 => 'Sự kiện hoặc đơn hàng không còn khả dụng (404).',
              409 => 'Giá, tồn kho hoặc thời gian bán đã thay đổi (409).',
              _ => 'Máy chủ chưa xác nhận kết quả ($status).'
            },
          FormatException(:final message) => message,
          _ =>
            'Không thể xác nhận kết quả. Kiểm tra kết nối và đối soát đơn hàng.',
        };
    return Scaffold(
      appBar: AppBar(
          title: Text(isDraft ? 'Xác nhận đặt vé' : 'Đơn hàng #${id ?? ''}'),
          leading: IconButton(
              tooltip: 'Quay lại',
              onPressed: back,
              icon: const Icon(Icons.arrow_back))),
      body: SafeArea(
          child:
              ListView(padding: const EdgeInsets.all(AppSpacing.md), children: [
        if (id == null)
          const EmptyStateWidget(
              title: 'Mã đơn hàng hoặc sự kiện không hợp lệ'),
        if (state.submitting || state.loading)
          const LoadingIndicator(label: 'Đang xác minh đơn hàng'),
        if (validDraft)
          BookingSummaryCard(
              eventName: event?.summary.name ?? 'Sự kiện #${draft.eventId}',
              items: [
                for (final item in draft.items)
                  for (final type in selection.tickets
                      .where((t) => t.id == item.ticketTypeId))
                    BookingLine(type.id, type.name, item.quantity, type.price,
                        type.price * item.quantity)
              ],
              total: draft.estimatedTotal,
              estimate: true),
        if (validDraft && user != null)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text([user.fullName, user.email, user.phone]
                      .whereType<String>()
                      .where((s) => s.isNotEmpty)
                      .join('\n')))),
        if (state.error != null)
          Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(errorText(state.error!))),
        if (uncertain) ...[
          const Text(
              'Kết quả tạo đơn chưa rõ. Không gửi lại tự động. Kiểm tra các đơn hiện có trước khi quyết định; lịch sử trống không chứng minh yêu cầu trước thất bại.'),
          AppButton(
              label: 'Kiểm tra đơn hiện có',
              onPressed:
                  state.loading ? null : () => controller.reviewHistory()),
          for (final item in state.history?.items ?? <BookingSummary>[])
            ListTile(
                title: Text('Đơn #${item.id} • ${item.eventName}'),
                subtitle:
                    Text('${item.status.name} • ${formatVnd(item.total)}'),
                onTap: state.loading
                    ? null
                    : () async {
                        await controller.adopt(item.id);
                        if (mounted &&
                            ref.read(checkoutControllerProvider).booking?.id ==
                                item.id) {
                          _goBooking(item.id);
                        }
                      }),
          if (state.history != null)
            Wrap(children: [
              if (state.history!.page > 0)
                TextButton(
                    onPressed: state.loading
                        ? null
                        : () => controller.reviewHistory(
                            page: state.history!.page - 1),
                    child: const Text('Trang trước')),
              if (state.history!.page + 1 < state.history!.totalPages)
                TextButton(
                    onPressed: state.loading
                        ? null
                        : () => controller.reviewHistory(
                            page: state.history!.page + 1),
                    child: const Text('Trang sau'))
            ]),
          if (state.historyReviewed)
            TextButton(
                onPressed: state.loading
                    ? null
                    : () async {
                        final accepted = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                                    title: const Text('Có thể tạo đơn trùng'),
                                    content: const Text(
                                        'Yêu cầu trước có thể vẫn hoàn tất. Chỉ tiếp tục sau khi bạn đã đối soát và chấp nhận rủi ro tạo đơn mới.'),
                                    actions: [
                                      TextButton(
                                          onPressed: () =>
                                              Navigator.pop(context, false),
                                          child: const Text('Giữ nguyên')),
                                      TextButton(
                                          onPressed: () =>
                                              Navigator.pop(context, true),
                                          child: const Text(
                                              'Đã kiểm tra, cho phép thử lại'))
                                    ]));
                        if (mounted && accepted == true) {
                          controller.acknowledgeUnknown();
                        }
                      },
                child: const Text('Đã đối soát — xử lý yêu cầu chưa rõ')),
        ],
        if (validBooking) ...[
          BookingSummaryCard(
              eventName: booking.eventName,
              items: booking.items,
              total: booking.total,
              estimate: false),
          Text(switch (booking.status) {
            BookingStatus.pending => 'Đang giữ vé theo máy chủ',
            BookingStatus.paid => 'Máy chủ xác nhận đã thanh toán',
            BookingStatus.expired => 'Máy chủ xác nhận đơn hết hạn',
            BookingStatus.cancelled => 'Đơn đã hủy',
            BookingStatus.confirming => 'Đang chờ xác nhận thanh toán',
            BookingStatus.review => 'Thanh toán cần được kiểm tra',
            BookingStatus.unknown =>
              'Trạng thái chưa hỗ trợ — không tiếp tục thanh toán'
          }),
          if (booking.deadline != null)
            CountdownTimerWidget(
                deadline: booking.deadline!,
                now: ref.read(bookingClockProvider)(),
                reached: state.deadlineReached),
          AppButton(
              label: 'Kiểm tra trạng thái',
              onPressed: state.loading ? null : controller.refresh),
          TextButton(
              onPressed: () => context.pushNamed(AppRoute.paymentResult.name,
                  queryParameters: {'bookingId': '${booking.id}'}),
              child: const Text('Xem kết quả thanh toán')),
          if (booking.status == BookingStatus.pending)
            AppButton(
                label: 'Tiếp tục với VNPAY',
                onPressed: state.loading ||
                        state.error != null ||
                        state.deadlineReached
                    ? null
                    : () => context.pushNamed(AppRoute.payment.name,
                        queryParameters: {'bookingId': '${booking.id}'})),
          if (booking.status == BookingStatus.paid)
            const Text(
                'Không mở VNPAY. Xem vé sẽ được triển khai ở tác vụ quản lý vé.'),
        ],
        if (!isDraft &&
            !validBooking &&
            !state.loading &&
            !uncertain &&
            id != null)
          AppButton(
              label: 'Tải lại đơn hàng', onPressed: () => controller.open(id)),
        if (validDraft && !uncertain)
          TextButton(
              onPressed: state.submitting ? null : back,
              child: const Text('Quay lại chọn vé')),
      ])),
      bottomNavigationBar: validDraft && !uncertain
          ? SafeArea(
              top: false,
              child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: AppButton(
                      label: 'Xác nhận tạo đơn',
                      isLoading: state.submitting,
                      onPressed: state.submitting ||
                              state.loading ||
                              !selection
                                  .validAt(ref.read(bookingClockProvider)())
                          ? null
                          : () => controller.submit())))
          : null,
    );
  }
}

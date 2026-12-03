import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../booking/presentation/widgets/booking_summary_card.dart';
import '../../../events/presentation/controllers/event_detail_controller.dart';
import '../controllers/payment_polling_controller.dart';
import '../controllers/vnpay_payment_controller.dart';
import '../widgets/payment_status_card.dart';

class PaymentResultScreen extends ConsumerStatefulWidget {
  const PaymentResultScreen({super.key, required this.bookingId});
  final String bookingId;
  @override
  ConsumerState<PaymentResultScreen> createState() =>
      _PaymentResultScreenState();
}

class _PaymentResultScreenState extends ConsumerState<PaymentResultScreen>
    with WidgetsBindingObserver {
  int get id => parseEventId(widget.bookingId) ?? 0;
  PaymentPollingController? controller;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  void _start() {
    scheduleMicrotask(() {
      if (!mounted) return;
      controller = ref.read(paymentPollingControllerProvider(id).notifier);
      final handoff = ref.read(vnpayPaymentControllerProvider).handoff;
      unawaited(controller!
          .start(handoff: handoff?.bookingId == id ? handoff : null));
    });
  }

  @override
  void didUpdateWidget(covariant PaymentResultScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookingId != widget.bookingId) {
      controller?.suspend();
      _start();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      controller?.resume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      controller?.suspend();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller?.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(paymentPollingControllerProvider(id));
    final booking = state.booking;
    return Scaffold(
        appBar: AppBar(title: const Text('Kết quả thanh toán')),
        body: SafeArea(
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PaymentStatusCard(phase: state.phase, id: id),
                      const SizedBox(height: AppSpacing.lg),
                      if (state.busy) const LinearProgressIndicator(),
                      if (booking != null) ...[
                        BookingSummaryCard(
                            eventName: booking.eventName,
                            items: booking.items,
                            total: booking.total,
                            estimate: false),
                        if (booking.confirmationDeadline != null)
                          Text(
                              'Hạn chờ xác nhận từ máy chủ: ${formatGmt7(booking.confirmationDeadline!)} (GMT+7)'),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      if (state.phase == PaymentResultPhase.paid &&
                          booking != null) ...[
                        AppButton(
                            label: 'Xem vé điện tử',
                            onPressed: () => context.goNamed(
                                    AppRoute.tickets.name,
                                    queryParameters: {
                                      'bookingId': '${booking.id}'
                                    })),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                      AppButton(
                          label: 'Kiểm tra lại',
                          onPressed:
                              state.busy ? null : () => controller?.recheck()),
                      if (state.phase == PaymentResultPhase.verificationError)
                        TextButton(
                            onPressed: () =>
                                controller?.recheck(bookingOnly: true),
                            child: const Text('Kiểm tra đơn độc lập')),
                      if (id > 0)
                        TextButton(
                            onPressed: () => context.goNamed(
                                AppRoute.checkout.name,
                                pathParameters: {'bookingId': '$id'}),
                            child: const Text('Xem đơn hàng')),
                      TextButton(
                          onPressed: () => context.goNamed(AppRoute.home.name),
                          child: const Text('Về trang chủ khám phá')),
                    ]))));
  }
}

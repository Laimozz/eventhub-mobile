import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../domain/models/booking_detail.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../controllers/booking_history_controller.dart';
import '../controllers/ticket_selection_controller.dart';
import '../widgets/booking_history_card.dart';
import '../widgets/booking_summary_card.dart';
import '../widgets/countdown_timer_widget.dart';

class BookingDetailScreen extends ConsumerStatefulWidget {
  const BookingDetailScreen({super.key, required this.bookingId});
  final String bookingId;
  @override
  ConsumerState<BookingDetailScreen> createState() =>
      _BookingDetailScreenState();
}

class _BookingDetailScreenState extends ConsumerState<BookingDetailScreen>
    with WidgetsBindingObserver {
  Timer? _timer;
  DateTime? _checkedDeadline;
  bool _checking = false;
  int? get id {
    final value = int.tryParse(widget.bookingId);
    return RegExp(r'^[1-9][0-9]*$').hasMatch(widget.bookingId) &&
            value != null &&
            value <= 2147483647
        ? value
        : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (id == null) return;
      final state = ref.read(bookingDetailProvider(id!));
      final deadline = state.valueOrNull?.deadline;
      if (deadline == null) return;
      final now = ref.read(bookingClockProvider)();
      if (!state.isLoading &&
          !deadline.isAfter(now) &&
          _checkedDeadline != deadline) {
        _checkedDeadline = deadline;
        ref.invalidate(bookingDetailProvider(id!));
      }
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant BookingDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookingId != widget.bookingId) _checkedDeadline = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _schedule();
      if (id != null) ref.invalidate(bookingDetailProvider(id!));
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (id == null || _checking) return;
    try {
      final pending = ref.refresh(bookingDetailProvider(id!).future);
      await pending;
    } catch (_) {/* Error UI owns failures. */}
  }

  Future<void> _continue() async {
    if (_checking || id == null) return;
    final requestedId = id!;
    final session = ref.read(authControllerProvider);
    setState(() => _checking = true);
    try {
      final latest =
          await ref.refresh(bookingDetailProvider(requestedId).future);
      if (!mounted ||
          id != requestedId ||
          !identical(session, ref.read(authControllerProvider))) {
        return;
      }
      final current = ref.read(bookingDetailProvider(requestedId));
      if (!current.isLoading &&
          identical(current.valueOrNull, latest) &&
          _payable(latest)) {
        unawaited(context.pushNamed(AppRoute.checkout.name,
            pathParameters: {'bookingId': '$requestedId'}));
      }
    } catch (_) {/* Never initiate payment on a failed GET. */} finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  bool _payable(BookingDetail b) =>
      b.status == BookingStatus.pending &&
      b.event.status == 'APPROVED' &&
      b.event.startTime != null &&
      b.event.startTime!.isAfter(ref.read(bookingClockProvider)()) &&
      b.expiredAt.isAfter(ref.read(bookingClockProvider)()) &&
      b.total.minorUnits > BigInt.zero;
  @override
  Widget build(BuildContext context) {
    final value = id;
    final state =
        value == null ? null : ref.watch(bookingDetailProvider(value));
    return Scaffold(
        appBar: AppBar(
            title: const Text('Chi tiết đơn hàng'),
            leading: IconButton(
                tooltip: 'Về lịch sử đặt vé',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.goNamed(AppRoute.bookings.name))),
        body: SafeArea(
            child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      if (state == null)
                        const Text('Mã đơn hàng không hợp lệ.')
                      else
                        state.when(
                            skipLoadingOnRefresh: false,
                            skipLoadingOnReload: false,
                            loading: () => const LoadingIndicator(),
                            error: (error, _) => ErrorStateWidget(
                                message: error is ServerException &&
                                        {403, 404}.contains(error.status)
                                    ? 'Không tìm thấy đơn hoặc bạn không có quyền xem.'
                                    : 'Không thể tải chi tiết đơn hàng.',
                                onRetry: () => unawaited(_refresh())),
                            data: (b) => Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text('Đơn #${b.id}',
                                          style: AppTextStyles.headlineLg),
                                      Text(
                                          'Ngày đặt: ${formatGmt7(b.createdAt)} (GMT+7)'),
                                      const SizedBox(height: AppSpacing.sm),
                                      Align(
                                          alignment: Alignment.centerLeft,
                                          child: BookingStatusBadge(
                                              status: b.status)),
                                      const SizedBox(height: AppSpacing.md),
                                      Text(b.eventName,
                                          style: AppTextStyles.headlineSm),
                                      if (b.event.startTime != null)
                                        Text(
                                            'Sự kiện: ${formatGmt7(b.event.startTime!)} (GMT+7)'),
                                      Text([b.event.address, b.event.city]
                                          .whereType<String>()
                                          .join(', ')),
                                      if (b.deadline != null)
                                        CountdownTimerWidget(
                                            deadline: b.deadline!,
                                            now: ref
                                                .watch(bookingClockProvider)(),
                                            reached: !b.deadline!.isAfter(ref
                                                .read(bookingClockProvider)())),
                                      if (b.status == BookingStatus.confirming)
                                        const Text(
                                            'Máy chủ đang chờ xác nhận thanh toán. Không tạo giao dịch mới.'),
                                      if (b.status == BookingStatus.review ||
                                          b.status == BookingStatus.unknown)
                                        const Text(
                                            'Cần kiểm tra thêm với máy chủ hoặc liên hệ hỗ trợ kèm mã đơn. Ứng dụng không xử lý hoàn tiền trực tuyến.'),
                                      if (b.event.status == 'CANCELED')
                                        const Text(
                                            'Sự kiện đã hủy. Hãy kiểm tra trạng thái vé và liên hệ hỗ trợ.'),
                                      BookingSummaryCard(
                                          eventName: b.eventName,
                                          items: b.items,
                                          total: b.total,
                                          estimate: false),
                                      Text(
                                          'Số lượng: ${b.items.fold(0, (n, line) => n + line.quantity)} vé · VND'),
                                      const SizedBox(height: AppSpacing.md),
                                      const Text('Vé đã phát hành',
                                          style: AppTextStyles.headlineSm),
                                      if (b.items
                                          .every((i) => i.tickets.isEmpty))
                                        const Text(
                                            'Máy chủ chưa trả về vé đã phát hành.'),
                                      for (final line in b.items)
                                        for (final t in line.tickets)
                                          Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: AppSpacing.sm),
                                              child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(line.name),
                                                    SelectableText(t.code ??
                                                        'Chưa có mã vé'),
                                                    Text(
                                                        'Trạng thái: ${t.status}'),
                                                    if (t.checkedInAt != null)
                                                      Text(
                                                          'Check-in: ${formatGmt7(t.checkedInAt!)} (GMT+7)'),
                                                  ])),
                                      const SizedBox(height: AppSpacing.md),
                                      const Text('Thông tin thanh toán',
                                          style: AppTextStyles.headlineSm),
                                      if (b.payments.isEmpty)
                                        const Text(
                                            'Chưa có giao dịch thanh toán.'),
                                      for (final p in b.payments)
                                        Card(
                                            child: Padding(
                                                padding: const EdgeInsets.all(
                                                    AppSpacing.md),
                                                child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      Text(
                                                          'Phương thức: ${p.method}'),
                                                      Text(
                                                          'Trạng thái giao dịch: ${p.status}'),
                                                      SelectableText(
                                                          'Mã giao dịch: ${p.transactionId}'),
                                                      if (p.gatewayTransactionId !=
                                                          null)
                                                        SelectableText(
                                                            'Mã cổng thanh toán: ${p.gatewayTransactionId}'),
                                                      Text(
                                                          'Số tiền: ${p.amount == null ? 'Chưa có dữ liệu' : formatVnd(p.amount!)}'),
                                                      if (p.createdAt != null)
                                                        Text(
                                                            'Tạo lúc: ${formatGmt7(p.createdAt!)} (GMT+7)'),
                                                      if (p.paidAt != null)
                                                        Text(
                                                            'Thanh toán lúc: ${formatGmt7(p.paidAt!)} (GMT+7)'),
                                                      if (p.responseCode !=
                                                          null)
                                                        Text(
                                                            'Mã phản hồi: ${p.responseCode}'),
                                                    ]))),
                                      const SizedBox(height: AppSpacing.md),
                                      if (_payable(b))
                                        AppButton(
                                            label: 'Tiếp tục thanh toán',
                                            isLoading: _checking,
                                            onPressed: _checking
                                                ? null
                                                : () => unawaited(_continue())),
                                      if (b.status == BookingStatus.paid)
                                        AppButton(
                                            label: 'Xem vé điện tử',
                                            onPressed: () => context.goNamed(
                                                    AppRoute.tickets.name,
                                                    queryParameters: {
                                                      'bookingId': '${b.id}'
                                                    })),
                                      const SizedBox(height: AppSpacing.sm),
                                      AppButton(
                                          label: 'Kiểm tra lại trạng thái',
                                          onPressed: _checking
                                              ? null
                                              : () => unawaited(_refresh())),
                                    ])),
                    ]))));
  }
}

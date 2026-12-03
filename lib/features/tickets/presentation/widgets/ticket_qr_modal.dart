import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../controllers/my_tickets_controller.dart';
import 'ticket_qr_image.dart';

/// Re-reads current provider data, never a retained ticket snapshot. Session
/// invalidation, refresh errors or changed eligibility remove the QR immediately.
class TicketQrModal extends ConsumerStatefulWidget {
  const TicketQrModal(
      {super.key,
      required this.ticketId,
      required this.ownerId,
      this.bookingId});
  final int ticketId, ownerId;
  final int? bookingId;
  @override
  ConsumerState<TicketQrModal> createState() => _TicketQrModalState();
}

class _TicketQrModalState extends ConsumerState<TicketQrModal>
    with WidgetsBindingObserver {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    // Same10s eligibility recheck cadence as the existing web view, only while
    // an enlarged QR is visible; the list does not poll in the background.
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      final provider = myTicketsControllerProvider(widget.bookingId);
      if (!ref.read(provider).isLoading) {
        unawaited(ref.read(provider.notifier).refresh());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _schedule();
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(myTicketsControllerProvider(widget.bookingId));
    return Dialog.fullscreen(
        child: SafeArea(
            child: Column(children: [
      Row(children: [
        const Expanded(
            child: Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: Text('QR vé điện tử'))),
        IconButton(
            tooltip: 'Đóng mã QR',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close))
      ]),
      Expanded(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: state.when(
                  skipLoadingOnRefresh: false,
                  skipLoadingOnReload: false,
                  loading: () => const LoadingIndicator(),
                  error: (_, __) => const Text(
                      'Chưa xác minh được trạng thái vé. Đóng mã QR và thử làm mới.'),
                  data: (data) {
                    final matches =
                        data.page.items.where((t) => t.id == widget.ticketId);
                    if (data.ownerId != widget.ownerId ||
                        matches.isEmpty ||
                        !matches.first
                            .eligibleAt(ref.read(ticketClockProvider)())) {
                      return const Text(
                          'Mã QR không còn khả dụng. Hãy làm mới danh sách vé.');
                    }
                    final ticket = matches.first;
                    return Column(children: [
                      Text(ticket.event.name,
                          style: Theme.of(context).textTheme.titleLarge,
                          textAlign: TextAlign.center),
                      const SizedBox(height: AppSpacing.md),
                      Text(ticket.typeName),
                      const SizedBox(height: AppSpacing.lg),
                      TicketQrImage(ticket: ticket, enlarged: true),
                      const SizedBox(height: AppSpacing.md),
                      SelectableText(ticket.ticketCode!,
                          textAlign: TextAlign.center),
                      const SizedBox(height: AppSpacing.lg),
                      const Text(
                          'Xuất trình mã này tại cổng soát vé. Giữ riêng mã QR của bạn.',
                          textAlign: TextAlign.center),
                      const SizedBox(height: AppSpacing.md),
                      const Text(
                          'Tăng độ sáng màn hình thủ công khi nhân viên quét vé.',
                          textAlign: TextAlign.center),
                    ]);
                  }))),
    ])));
  }
}

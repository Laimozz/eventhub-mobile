import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/utils/qr_payload_parser.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_search_field.dart';
import '../../../../core/widgets/confirmation_dialog.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../core/widgets/loading_indicator.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../controllers/manual_lookup_controller.dart';
import '../controllers/qr_scan_controller.dart';
import '../controllers/staff_event_detail_controller.dart';
import '../widgets/check_in_result_modal.dart';
import '../widgets/staff_ticket_list_tile.dart';

class ManualTicketLookupScreen extends ConsumerStatefulWidget {
  const ManualTicketLookupScreen({super.key, required this.eventId});
  final int eventId;
  @override
  ConsumerState<ManualTicketLookupScreen> createState() =>
      _ManualTicketLookupScreenState();
}

class _ManualTicketLookupScreenState
    extends ConsumerState<ManualTicketLookupScreen> {
  final _code = TextEditingController(), _search = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _confirming = false;
  late QrScanController _check;
  @override
  void initState() {
    super.initState();
    _check = ref.read(qrScanControllerProvider(widget.eventId).notifier);
  }

  @override
  void dispose() {
    _code.dispose();
    _search.dispose();
    unawaited(Future<void>.microtask(_check.leave));
    super.dispose();
  }

  Future<void> _confirm(String code, {String? description}) async {
    if (_confirming ||
        ref.read(qrScanControllerProvider(widget.eventId)).phase ==
            ScanPhase.submitting) {
      return;
    }
    if (QrPayloadParser.classify(code) != QrPayloadKind.ticketCode) return;
    final auth = ref.read(authControllerProvider);
    final detail = ref
        .read(staffEventDetailControllerProvider(widget.eventId))
        .asData
        ?.value;
    if (detail?.event.staffStatus != 'ACTIVE') return;
    setState(() => _confirming = true);
    final accepted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => Consumer(builder: (context, ref, child) {
              if (!identical(auth, ref.watch(authControllerProvider))) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (dialogContext.mounted &&
                      ModalRoute.of(dialogContext)?.isCurrent == true) {
                    Navigator.of(dialogContext).pop(false);
                  }
                });
                return const SizedBox();
              }
              return ConfirmationDialog(
                  title: 'Xác nhận check-in',
                  message:
                      '${detail!.event.eventName} (#${widget.eventId})\n$code\n${description ?? 'Mã chưa được xác minh. Xác nhận để gửi yêu cầu check-in.'}',
                  confirmLabel: 'Xác nhận gửi',
                  onConfirm: () => Navigator.pop(dialogContext, true),
                  onCancel: () => Navigator.pop(dialogContext, false));
            }));
    if (!mounted) return;
    setState(() => _confirming = false);
    if (accepted != true ||
        !identical(auth, ref.read(authControllerProvider)) ||
        ModalRoute.of(context)?.isCurrent != true ||
        ref
                .read(staffEventDetailControllerProvider(widget.eventId))
                .asData
                ?.value
                ?.event
                .staffStatus !=
            'ACTIVE') {
      return;
    }
    _check.start();
    await _check.detect(code);
    if (mounted && identical(auth, ref.read(authControllerProvider))) {
      await ref
          .read(manualLookupControllerProvider(widget.eventId).notifier)
          .refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authControllerProvider, (previous, next) {
      if (!identical(previous, next)) {
        _code.clear();
        _search.clear();
      }
    });
    final id = widget.eventId;
    final detail = ref.watch(staffEventDetailControllerProvider(id));
    final lookup = ref.watch(manualLookupControllerProvider(id));
    final controller = ref.read(manualLookupControllerProvider(id).notifier);
    final state = ref.watch(qrScanControllerProvider(id));
    final busy = _confirming || state.phase == ScanPhase.submitting;
    final active = detail.asData?.value?.event.staffStatus == 'ACTIVE';
    final f = controller.filter;
    return Scaffold(
        appBar: AppBar(
            title: const Text('Tra cứu vé thủ công'),
            leading: IconButton(
                tooltip: 'Về sự kiện',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.goNamed(AppRoute.staffEvent.name,
                    pathParameters: {'id': '$id'}))),
        body: SafeArea(
            child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
              if (detail.isLoading)
                const LoadingIndicator()
              else if (detail.hasError)
                ErrorStateWidget(
                    message: 'Không tải được phân công.',
                    onRetry: () =>
                        ref.invalidate(staffEventDetailControllerProvider(id)))
              else
                Text(
                    '${detail.asData?.value?.event.eventName ?? 'Sự kiện'} · #$id',
                    style: Theme.of(context).textTheme.titleLarge),
              if (!active)
                const Text(
                    'Chưa xác nhận phân công đang hoạt động. Không thể check-in.'),
              const SizedBox(height: AppSpacing.md),
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Form(
                          key: _form,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Check-in bằng mã đầy đủ',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                TextFormField(
                                    controller: _code,
                                    enabled: !busy,
                                    autocorrect: false,
                                    decoration: const InputDecoration(
                                        labelText: 'Mã vé EH + 32 ký tự hex'),
                                    validator: (v) => QrPayloadParser.classify(
                                                v) ==
                                            QrPayloadKind.ticketCode
                                        ? null
                                        : 'Nhập đúng mã EH đầy đủ; không dùng UUID, mã booking hoặc mã rút gọn.'),
                                const SizedBox(height: AppSpacing.sm),
                                AppButton(
                                    label: 'Kiểm tra và xác nhận mã',
                                    onPressed: !active || busy
                                        ? null
                                        : () {
                                            if (_form.currentState!
                                                .validate()) {
                                              unawaited(_confirm(_code.text));
                                            }
                                          }),
                              ])))),
              if (state.phase == ScanPhase.submitting)
                const LoadingIndicator(label: 'Đang xác thực vé…'),
              if ([ScanPhase.success, ScanPhase.rejected, ScanPhase.unknown]
                  .contains(state.phase))
                CheckInResultModal(state: state),
              if (state.phase == ScanPhase.unknown)
                const Text(
                    'Không tự gửi lại. Đối chiếu danh sách vé; trạng thái USED không chứng minh yêu cầu này thành công.'),
              const SizedBox(height: AppSpacing.md),
              Text('Danh sách vé',
                  style: Theme.of(context).textTheme.titleMedium),
              lookup.when(
                  skipLoadingOnReload: false,
                  skipLoadingOnRefresh: false,
                  loading: () => const LoadingIndicator(),
                  error: (_, __) => ErrorStateWidget(
                      message:
                          'Không tải được danh sách vé. Thử tải lại danh sách.',
                      onRetry: controller.refresh),
                  data: (data) {
                    if (data == null) return const SizedBox();
                    final customers = data.customers
                        .where((c) => c.matches(_search.text))
                        .toList();
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppSearchField(
                              controller: _search,
                              hintText: 'Tìm khách theo tên, email, điện thoại',
                              onChanged: (_) => setState(() {}),
                              onClear: () {
                                _search.clear();
                                setState(() {});
                              }),
                          const Text(
                              'Tìm trong toàn bộ danh sách khách của sự kiện; chọn khách để lọc vé.'),
                          const SizedBox(height: AppSpacing.sm),
                          DropdownButtonFormField<int>(
                              initialValue: f.customerId,
                              decoration: const InputDecoration(
                                  labelText: 'Khách hàng'),
                              isExpanded: true,
                              items: [
                                const DropdownMenuItem<int>(
                                    value: null, child: Text('Tất cả khách')),
                                for (final c in data.customers.where((c) =>
                                    customers.contains(c) ||
                                    c.id == f.customerId))
                                  DropdownMenuItem(
                                      value: c.id,
                                      child: Text(
                                          '${c.fullName ?? c.email ?? 'Khách'} (#${c.id})',
                                          overflow: TextOverflow.ellipsis))
                              ],
                              onChanged: busy
                                  ? null
                                  : (v) => controller.filters(
                                      customerId: v,
                                      ticketTypeId: f.ticketTypeId,
                                      status: f.status)),
                          const SizedBox(height: AppSpacing.sm),
                          DropdownButtonFormField<int>(
                              initialValue: f.ticketTypeId,
                              decoration:
                                  const InputDecoration(labelText: 'Loại vé'),
                              isExpanded: true,
                              items: [
                                const DropdownMenuItem<int>(
                                    value: null, child: Text('Tất cả loại vé')),
                                for (final t in data.types)
                                  DropdownMenuItem(
                                      value: t.id,
                                      child: Text(t.name,
                                          overflow: TextOverflow.ellipsis))
                              ],
                              onChanged: busy
                                  ? null
                                  : (v) => controller.filters(
                                      customerId: f.customerId,
                                      ticketTypeId: v,
                                      status: f.status)),
                          const SizedBox(height: AppSpacing.sm),
                          DropdownButtonFormField<String>(
                              initialValue: f.status,
                              decoration: const InputDecoration(
                                  labelText: 'Trạng thái'),
                              items: [
                                const DropdownMenuItem<String>(
                                    value: null,
                                    child: Text('Tất cả trạng thái')),
                                for (final s in ['VALID', 'USED', 'CANCELLED'])
                                  DropdownMenuItem(value: s, child: Text(s))
                              ],
                              onChanged: busy
                                  ? null
                                  : (v) => controller.filters(
                                      customerId: f.customerId,
                                      ticketTypeId: f.ticketTypeId,
                                      status: v)),
                          if (data.page.items.isEmpty)
                            const EmptyStateWidget(
                                title: 'Không có vé phù hợp',
                                message: 'Thử thay đổi bộ lọc.'),
                          for (final ticket in data.page.items)
                            StaffTicketListTile(
                                ticket: ticket,
                                onConfirm: !active || busy
                                    ? null
                                    : () => _confirm(ticket.ticketCode,
                                        description:
                                            '${ticket.customerName ?? ''}\n${ticket.ticketTypeName}\nTrạng thái lúc tải: ${ticket.status}')),
                          Text(
                              'Trang ${data.page.totalPages == 0 ? 0 : data.page.page + 1}/${data.page.totalPages} · ${data.page.totalElements} vé'),
                          Wrap(spacing: AppSpacing.sm, children: [
                            AppButton(
                                label: 'Trang trước',
                                onPressed: busy || data.page.page == 0
                                    ? null
                                    : () =>
                                        controller.page(data.page.page - 1)),
                            AppButton(
                                label: 'Trang sau',
                                onPressed: busy || !data.page.hasNext
                                    ? null
                                    : () =>
                                        controller.page(data.page.page + 1)),
                            AppButton(
                                label: 'Tải lại danh sách',
                                onPressed: busy ? null : controller.refresh)
                          ]),
                        ]);
                  }),
            ])));
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/utils/currency_formatter.dart';
import '../../../../../core/utils/date_time_formatter.dart';
import '../../../../../core/widgets/app_button.dart';
import '../../../../../core/widgets/confirmation_dialog.dart';
import '../../../../../core/widgets/error_state_widget.dart';
import '../../../../../core/widgets/loading_indicator.dart';
import '../../../../../core/widgets/status_badge.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../../../events/presentation/widgets/event_image.dart';
import '../../domain/models/admin_event_review.dart';
import '../controllers/admin_event_review_controller.dart';
import '../controllers/admin_pending_events_controller.dart';
import 'admin_pending_events_screen.dart';

class AdminEventReviewScreen extends ConsumerStatefulWidget {
  const AdminEventReviewScreen({super.key, required this.eventId});
  final int eventId;
  @override
  ConsumerState<AdminEventReviewScreen> createState() =>
      _AdminEventReviewScreenState();
}

class _AdminEventReviewScreenState extends ConsumerState<AdminEventReviewScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ref
                .read(adminReviewActionsProvider.notifier)
                .action(widget.eventId)
                .phase !=
            ReviewPhase.submitting) {
      ref.read(adminReviewProvider(widget.eventId).notifier).refresh();
    }
  }

  Future<void> _confirm(AdminReviewDetail detail,
      {bool reject = false, bool reopen = false}) async {
    final actions = ref.read(adminReviewActionsProvider.notifier);
    if (!reopen && !actions.canSubmit(detail)) return;
    final reason = actions.action(detail.id).reason.trim();
    if (reject && rejectionError(reason) != null) {
      // Inline validation keeps the persistent decision buttons unobscured.
      await actions.submit(detail, reject: true);
      return;
    }
    final owner = ref.read(authControllerProvider).user?.id;
    final epoch = ref.read(apiClientProvider).session?.epoch;
    bool current() =>
        mounted &&
        adminEventsAllowed(ref.read(authControllerProvider)) &&
        ref.read(authControllerProvider).user?.id == owner &&
        ref.read(apiClientProvider).session?.epoch == epoch;
    final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => Consumer(builder: (_, dialogRef, __) {
              final auth = dialogRef.watch(authControllerProvider);
              dialogRef.watch(sessionInvalidatedEventProvider);
              dialogRef.watch(sessionExpiredEventProvider);
              dialogRef.watch(sessionRecoveryEventProvider);
              if (!adminEventsAllowed(auth) ||
                  auth.user?.id != owner ||
                  !current()) {
                return const SizedBox.shrink();
              }
              return ConfirmationDialog(
                  title: reopen
                      ? 'Xem xét quyết định mới?'
                      : reject
                          ? 'Từ chối sự kiện?'
                          : 'Phê duyệt sự kiện?',
                  message:
                      '${detail.name}\nNhà tổ chức: ${detail.organizer.name}\nPhiên bản: ${detail.version}'
                      '${reopen ? '\nYêu cầu trước chưa có kết quả xác định. Kiểm tra hệ thống quản trị trước khi tạo quyết định mới.' : reject ? '\nLý do: $reason' : ''}',
                  confirmLabel: reopen
                      ? 'Đã xem lại hồ sơ'
                      : reject
                          ? 'Xác nhận từ chối'
                          : 'Xác nhận duyệt',
                  destructive: reject,
                  onConfirm: () => Navigator.of(dialogContext).pop(true),
                  onCancel: () => Navigator.of(dialogContext).pop(false));
            }));
    if (confirmed != true || !current()) return;
    if (reopen) {
      actions.reopen(detail);
    } else {
      await actions.submit(detail, reject: reject);
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(adminReviewProvider(widget.eventId));
    final action = ref.watch(adminReviewActionsProvider)[widget.eventId] ??
        const ReviewAction();
    final actions = ref.read(adminReviewActionsProvider.notifier);
    final detail = value.asData?.value;
    final canDecide = detail != null && actions.canSubmit(detail);
    final result = action.result;
    return SafeArea(
        top: false,
        child: Column(children: [
          Expanded(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          Expanded(
                              child: Text('Hồ sơ sự kiện',
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineMedium)),
                          IconButton(
                              tooltip: 'Tải lại hồ sơ',
                              onPressed: action.phase ==
                                          ReviewPhase.submitting ||
                                      value.isLoading
                                  ? null
                                  : () => ref
                                      .read(adminReviewProvider(widget.eventId)
                                          .notifier)
                                      .refresh(),
                              icon: const Icon(Icons.refresh))
                        ]),
                        if (action.phase == ReviewPhase.submitting)
                          const Padding(
                              padding: EdgeInsets.all(AppSpacing.md),
                              child: Text(
                                  'Đang gửi quyết định. Không gửi lại yêu cầu.')),
                        if (action.message != null)
                          Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: AppSpacing.md),
                              child: Semantics(
                                  liveRegion: true,
                                  child: Text(action.message!))),
                        if (result != null)
                          Card(
                              child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        StatusBadge(
                                            label: result.status == 'APPROVED'
                                                ? 'Đã phê duyệt'
                                                : 'Đã từ chối',
                                            tone: result.status == 'APPROVED'
                                                ? StatusTone.success
                                                : StatusTone.error),
                                        Text(
                                            'Sự kiện #${result.eventId} • Phiên bản ${result.version}'),
                                        Text(
                                            'Người duyệt #${result.reviewedBy} • ${formatGmt7(result.reviewedAt)} (GMT+7)'),
                                        if (result.reason != null)
                                          Text('Lý do: ${result.reason}'),
                                      ]))),
                        if (result == null)
                          value.when(
                              loading: () => const LoadingIndicator(),
                              error: (e, _) => ErrorStateWidget(
                                  message: adminReviewReadError(e),
                                  onRetry: () => ref
                                      .read(adminReviewProvider(widget.eventId)
                                          .notifier)
                                      .refresh()),
                              data: (d) => d == null
                                  ? const SizedBox.shrink()
                                  : _ReviewContent(detail: d)),
                        if (detail != null &&
                            result == null &&
                            [ReviewPhase.unknown, ReviewPhase.blocked]
                                .contains(action.phase) &&
                            detail.pending &&
                            !identical(detail, action.submittedDetail))
                          Padding(
                              padding:
                                  const EdgeInsets.only(top: AppSpacing.md),
                              child: AppButton(
                                  label: 'Xem xét quyết định mới',
                                  onPressed: () =>
                                      _confirm(detail, reopen: true),
                                  variant: AppButtonVariant.outlined)),
                        if (canDecide)
                          Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: AppSpacing.md),
                              child: TextFormField(
                                  key: ValueKey((
                                    ref.watch(authControllerProvider).user?.id,
                                    widget.eventId
                                  )),
                                  initialValue: action.reason,
                                  minLines: 2,
                                  maxLines: 5,
                                  decoration: const InputDecoration(
                                      labelText: 'Lý do từ chối',
                                      helperText:
                                          'Bắt buộc khi từ chối, tối đa 255 ký tự.'),
                                  onChanged: (value) =>
                                      actions.reason(widget.eventId, value),
                                  autovalidateMode:
                                      AutovalidateMode.onUserInteraction,
                                  validator: (value) =>
                                      rejectionError(value ?? ''))),
                      ]))),
          if (result == null &&
              (detail != null || action.phase == ReviewPhase.submitting))
            Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      AppButton(
                          label: 'Phê duyệt',
                          onPressed: canDecide ? () => _confirm(detail) : null,
                          isLoading: action.phase == ReviewPhase.submitting),
                      AppButton(
                          label: 'Từ chối',
                          variant: AppButtonVariant.destructive,
                          onPressed: canDecide
                              ? () => _confirm(detail, reject: true)
                              : null),
                    ])),
        ]));
  }
}

class _ReviewContent extends StatelessWidget {
  const _ReviewContent({required this.detail});
  final AdminReviewDetail detail;
  @override
  Widget build(BuildContext context) {
    final d = detail;
    Widget image(String? url) =>
        AspectRatio(aspectRatio: 2, child: EventImage(url: url));
    Widget section(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md),
        child: Card(
            child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(title,
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: AppSpacing.sm),
                      ...children
                    ]))));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      image(d.banner ?? d.thumbnail),
      Text(d.name, style: Theme.of(context).textTheme.headlineMedium),
      Text('${d.category} • #${d.id}'),
      Align(
          alignment: Alignment.centerLeft,
          child: StatusBadge(
              label: d.pending ? 'Chờ duyệt' : d.status,
              tone: StatusTone.warning)),
      Text('Phiên bản ${d.version}'),
      Text('Gửi lúc ${formatGmt7(d.createdAt)} (GMT+7)'),
      section('Nhà tổ chức', [
        Text(d.organizer.name),
        Text(d.organizer.email),
        Text('Mã #${d.organizer.id}')
      ]),
      section('Thời gian và địa điểm', [
        Text('Bắt đầu: ${formatGmt7(d.start)} (GMT+7)'),
        Text('Kết thúc: ${formatGmt7(d.end)} (GMT+7)'),
        Text(d.venue.address ?? 'Chưa có địa chỉ'),
        Text(d.venue.city ?? 'Chưa có tỉnh/thành'),
        if (d.venue.capacity != null) Text('Sức chứa: ${d.venue.capacity}')
      ]),
      section('Nội dung sự kiện', [
        SelectableText(d.description ?? 'Chưa có mô tả'),
        if (d.rejectReason != null)
          Text('Lý do từ chối trước: ${d.rejectReason}'),
        if (d.cancelReason != null) Text('Lý do hủy: ${d.cancelReason}'),
        if (d.canceledAt != null) Text('Hủy lúc ${formatGmt7(d.canceledAt!)}')
      ]),
      if (d.imageZone != null) section('Sơ đồ khu vực', [image(d.imageZone)]),
      section('Loại vé', [
        if (d.tickets.isEmpty) const Text('Không có loại vé.'),
        for (final t in d.tickets) ...[
          Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.name,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                        spacing: AppSpacing.md,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                              t.price.minorUnits == BigInt.zero
                                  ? 'Miễn phí'
                                  : formatVnd(t.price),
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                      fontWeight: FontWeight.w700)),
                          Text('Số lượng: ${t.quantity} vé'),
                        ]),
                    const SizedBox(height: AppSpacing.sm),
                    Text('Thời gian bán (GMT+7)',
                        style: Theme.of(context)
                            .textTheme
                            .labelMedium
                            ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant)),
                    const SizedBox(height: AppSpacing.xs),
                    Text('Từ ${formatGmt7(t.saleStart)}'),
                    Text('Đến ${formatGmt7(t.saleEnd)}'),
                  ])),
          if (t != d.tickets.last) const Divider(),
        ]
      ]),
      section('Khách mời', [
        if (d.guests.isEmpty) const Text('Không có khách mời.'),
        for (final g in d.guests) ...[
          if (g.image != null) image(g.image),
          Text(g.name, style: Theme.of(context).textTheme.titleMedium),
          if (g.role != null) Text(g.role!),
          if (g.description != null) Text(g.description!),
          const Divider(),
        ]
      ]),
    ]);
  }
}

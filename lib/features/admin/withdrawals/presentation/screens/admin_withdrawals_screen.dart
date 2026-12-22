import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/widgets/app_button.dart';
import '../../../../../core/widgets/loading_indicator.dart';
import '../../../../../core/widgets/error_state_widget.dart';
import '../../../../../core/widgets/empty_state_widget.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../domain/models/admin_withdrawal.dart';
import '../controllers/admin_withdrawals_controller.dart';
import '../widgets/admin_withdrawal_tile.dart';
import '../../../reports/admin_report_export_button.dart';

class AdminWithdrawalsScreen extends ConsumerStatefulWidget {
  const AdminWithdrawalsScreen({super.key});
  @override
  ConsumerState<AdminWithdrawalsScreen> createState() => _WithdrawalsState();
}

class _WithdrawalsState extends ConsumerState<AdminWithdrawalsScreen>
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
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      ref.read(adminWithdrawalsForegroundProvider.notifier).state =
          state == AppLifecycleState.resumed;
  Future<void> refresh() async {
    ref.invalidate(adminWithdrawalsProvider);
    try {
      await ref.read(adminWithdrawalsProvider.future);
    } catch (_) {/* UI owns errors. */}
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    if (!auth.isAuthenticated || auth.user?.role != UserRole.admin) {
      return const SizedBox.shrink();
    }
    final query = ref.watch(adminWithdrawalsQueryProvider),
        data = ref.watch(adminWithdrawalsProvider);
    return RefreshIndicator(
        onRefresh: refresh,
        child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Quản lý rút tiền',
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: AppSpacing.md),
                  AdminReportExportButton(
                      type: 'withdrawals', status: query.$2),
                  const SizedBox(height: AppSpacing.md),
                  const Text(
                      'Duyệt ghi nhận chuyển khoản bên ngoài. Ứng dụng không thực hiện chuyển tiền qua ngân hàng.'),
                  Wrap(spacing: AppSpacing.sm, children: [
                    for (final status in <String?>[null, ...withdrawalStatuses])
                      ChoiceChip(
                          label: Text(status == null
                              ? 'Tất cả'
                              : withdrawalStatusLabel(status)),
                          selected: query.$2 == status,
                          onSelected: (_) => ref
                              .read(adminWithdrawalsQueryProvider.notifier)
                              .state = (0, status))
                  ]),
                  Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                          tooltip: 'Tải lại yêu cầu',
                          onPressed: refresh,
                          icon: const Icon(Icons.refresh))),
                  data.when(
                      loading: () => const LoadingIndicator(),
                      error: (e, _) => ErrorStateWidget(
                          message: withdrawalError(e), onRetry: refresh),
                      data: (page) => page == null
                          ? const Text('Dữ liệu tạm ẩn.')
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                  if (page.items.isEmpty)
                                    const EmptyStateWidget(
                                        title: 'Chưa có yêu cầu',
                                        message:
                                            'Không có yêu cầu trong trang và bộ lọc hiện tại.'),
                                  for (final item in page.items)
                                    AdminWithdrawalTile(
                                        item: item,
                                        onOpen: () => context.push(
                                            '/admin/withdrawals/${item.id}')),
                                  Text(
                                      'Trang ${page.page + 1} / ${page.totalPages == 0 ? 1 : page.totalPages}'),
                                  const SizedBox(height: AppSpacing.md),
                                  Wrap(spacing: AppSpacing.sm, children: [
                                    AppButton(
                                        label: 'Trang trước',
                                        variant: AppButtonVariant.outlined,
                                        onPressed: page.page > 0
                                            ? () => ref
                                                .read(
                                                    adminWithdrawalsQueryProvider
                                                        .notifier)
                                                .state = (page.page - 1, query.$2)
                                            : null),
                                    AppButton(
                                        label: 'Trang sau',
                                        variant: AppButtonVariant.outlined,
                                        onPressed: page.page + 1 <
                                                page.totalPages
                                            ? () => ref
                                                .read(
                                                    adminWithdrawalsQueryProvider
                                                        .notifier)
                                                .state = (page.page + 1, query.$2)
                                            : null),
                                  ]),
                                ])),
                ])));
  }
}

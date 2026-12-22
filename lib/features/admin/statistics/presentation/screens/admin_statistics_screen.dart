import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/errors/exceptions.dart';
import '../../../../../core/widgets/empty_state_widget.dart';
import '../../../../../core/widgets/error_state_widget.dart';
import '../../../../../core/widgets/loading_indicator.dart';
import '../../../../../core/widgets/status_badge.dart';
import '../../domain/models/admin_statistics.dart';
import '../../domain/models/statistic_decimal.dart';
import '../controllers/admin_statistics_controller.dart';
import '../widgets/admin_metric_card.dart';
import '../../../reports/admin_report_export_button.dart';

class AdminStatisticsScreen extends ConsumerStatefulWidget {
  const AdminStatisticsScreen({super.key});
  @override
  ConsumerState<AdminStatisticsScreen> createState() => _StatisticsState();
}

class _StatisticsState extends ConsumerState<AdminStatisticsScreen>
    with WidgetsBindingObserver {
  int months = 6;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(statisticsForegroundProvider.notifier).state =
            WidgetsBinding.instance.lifecycleState == null ||
                WidgetsBinding.instance.lifecycleState ==
                    AppLifecycleState.resumed;
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref.read(statisticsForegroundProvider.notifier).state =
        state == AppLifecycleState.resumed;
  }

  Future<void> refresh() async {
    if (!ref.read(statisticsForegroundProvider)) return;
    ref.invalidate(adminOverviewProvider);
    ref.invalidate(adminMonthlyProvider(months));
    ref.invalidate(adminStatusesProvider);
    ref.invalidate(adminCategoriesProvider);
    // FutureProvider exposes failures to each section; refresh itself never
    // turns one failed endpoint into an unhandled UI exception.
    await Future.wait([
      ref
          .read(adminOverviewProvider.future)
          .then<void>((_) {}, onError: (Object _) {}),
      ref
          .read(adminMonthlyProvider(months).future)
          .then<void>((_) {}, onError: (Object _) {}),
      ref
          .read(adminStatusesProvider.future)
          .then<void>((_) {}, onError: (Object _) {}),
      ref
          .read(adminCategoriesProvider.future)
          .then<void>((_) {}, onError: (Object _) {}),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(adminOverviewProvider);
    final monthly = ref.watch(adminMonthlyProvider(months));
    final statuses = ref.watch(adminStatusesProvider);
    final categories = ref.watch(adminCategoriesProvider);
    final foreground = ref.watch(statisticsForegroundProvider);
    return RefreshIndicator(
        onRefresh: refresh,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.md),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                  child: Semantics(
                      header: true,
                      child: Text('Thống kê hệ thống',
                          style: Theme.of(context).textTheme.headlineSmall))),
              IconButton(
                  tooltip: 'Tải lại thống kê',
                  onPressed: foreground &&
                          ![overview, monthly, statuses, categories]
                              .any((s) => s.isLoading)
                      ? refresh
                      : null,
                  icon: const Icon(Icons.refresh)),
            ]),
            const Text('Số liệu do hệ thống ghi nhận'),
            const SizedBox(height: AppSpacing.md),
            const AdminReportExportButton(type: 'overview'),
            _Section<AdminOverview>(
                title: 'Tổng quan',
                state: overview,
                retry: () => ref.invalidate(adminOverviewProvider),
                content: (data) => _Overview(data)),
            const SizedBox(height: AppSpacing.lg),
            Semantics(
                header: true,
                child: Text('Theo tháng',
                    style: Theme.of(context).textTheme.titleLarge)),
            const Text(
                'Doanh thu từ thanh toán thành công. Phí nền tảng lấy từ sổ tài chính chưa bị đảo của các thanh toán trong tháng.'),
            Wrap(spacing: AppSpacing.sm, children: [
              for (final value in [6, 12])
                ChoiceChip(
                    label: Text('$value tháng'),
                    selected: months == value,
                    onSelected: foreground
                        ? (selected) {
                            if (selected) setState(() => months = value);
                          }
                        : null),
            ]),
            _Section<List<AdminMonthlyStatistic>>(
                title: 'Doanh thu theo tháng',
                state: monthly,
                retry: () => ref.invalidate(adminMonthlyProvider(months)),
                content: (rows) => rows.isEmpty
                    ? const _Empty()
                    : Column(children: [
                        for (final row in rows)
                          AdminMetricCard(
                              label: '${row.monthLabel} (${row.monthKey})',
                              value:
                                  'Doanh thu gộp: ${_money(row.grossRevenue)}',
                              description:
                                  'Phí chưa bị đảo: ${_money(row.netRevenue)}\n${row.totalTransactions} giao dịch thành công'),
                      ])),
            _Section<List<AdminStatusStatistic>>(
                title: 'Trạng thái sự kiện',
                state: statuses,
                retry: () => ref.invalidate(adminStatusesProvider),
                content: (rows) => rows.isEmpty
                    ? const _Empty()
                    : Column(children: [
                        for (final row in rows)
                          Card(
                              child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        StatusBadge(
                                            label: row.label,
                                            tone: _tone(row.status)),
                                        const SizedBox(height: AppSpacing.sm),
                                        Text(
                                            '${row.totalEvents} sự kiện · ${row.percentage.localized}%'),
                                      ]))),
                      ])),
            _Section<List<AdminCategoryStatistic>>(
                title: 'Theo danh mục',
                state: categories,
                retry: () => ref.invalidate(adminCategoriesProvider),
                content: (rows) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                              'Doanh thu từ giao dịch thanh toán thành công, không phải số lượng vé.'),
                          if (rows.isEmpty) const _Empty(),
                          for (final row in rows)
                            AdminMetricCard(
                                label: row.categoryName,
                                value: _money(row.grossRevenue),
                                description:
                                    '${row.totalEvents} sự kiện · ${row.totalOrders} đơn đã thanh toán'),
                        ])),
          ]),
        ));
  }
}

String _money(StatisticDecimal? amount) => amount?.vnd ?? 'Chưa có dữ liệu';

StatusTone _tone(String status) => switch (status) {
      'APPROVED' || 'ONGOING' || 'COMPLETED' => StatusTone.success,
      'PENDING_APPROVAL' || 'PENDING_CANCELLATION' => StatusTone.warning,
      'CANCELED' || 'REJECTED' => StatusTone.error,
      _ => StatusTone.neutral,
    };

class _Overview extends StatelessWidget {
  const _Overview(this.data);
  final AdminOverview data;
  @override
  Widget build(BuildContext context) {
    final cards = [
      AdminMetricCard(
          label: 'Tổng người dùng',
          value: '${data.totalUsers}',
          description: 'Tất cả tài khoản'),
      AdminMetricCard(label: 'Tổng sự kiện', value: '${data.totalEvents}'),
      AdminMetricCard(
          label: 'Vé đã bán',
          value: '${data.totalTicketsSold}',
          description: 'Tổng số vé trừ vé còn lại và vé đang giữ'),
      AdminMetricCard(
          label: 'Doanh thu gộp',
          value: _money(data.grossRevenue),
          description: 'Thanh toán thành công'),
      AdminMetricCard(
          label: 'Phí sàn thực thu',
          value: _money(data.netRevenue),
          description: 'Phí nền tảng chưa bị đảo ngược'),
      AdminMetricCard(label: 'Số dư chờ', value: _money(data.pendingBalance)),
      AdminMetricCard(
          label: 'Số dư khả dụng', value: _money(data.availableBalance)),
      AdminMetricCard(
          label: 'Rút tiền chờ xử lý',
          value: _money(data.withdrawalPendingBalance)),
      AdminMetricCard(label: 'Tổng đã rút', value: _money(data.totalWithdrawn)),
      AdminMetricCard(
          label: 'Hoàn tiền ghi nhận',
          value: _money(data.totalRefunded),
          description:
              'Sổ cái ghi nhận hoàn tất; không xác nhận hoàn tiền ngân hàng'),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (data.revenueUnavailableReason != null)
        Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Text(
                'Doanh thu chưa khả dụng: ${data.revenueUnavailableReason}')),
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth >= 360 &&
                MediaQuery.textScalerOf(context).scale(14) <= 18.2
            ? 2
            : 1;
        return Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final card in cards)
                SizedBox(
                    width:
                        (constraints.maxWidth - (columns - 1) * AppSpacing.sm) /
                            columns,
                    child: card),
            ]);
      }),
    ]);
  }
}

class _Section<T> extends StatelessWidget {
  const _Section(
      {required this.title,
      required this.state,
      required this.retry,
      required this.content});
  final String title;
  final AsyncValue<T?> state;
  final VoidCallback retry;
  final Widget Function(T) content;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.lg),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
              header: true,
              child:
                  Text(title, style: Theme.of(context).textTheme.titleLarge)),
          const SizedBox(height: AppSpacing.sm),
          state.when(
              skipLoadingOnRefresh: false,
              skipLoadingOnReload: false,
              loading: () => const LoadingIndicator(),
              error: (error, _) => ErrorStateWidget(
                  title: 'Không thể tải $title',
                  message: _errorMessage(error),
                  onRetry: retry),
              data: (data) => data == null
                  ? const Text('Thống kê tạm dừng hoặc phiên chưa sẵn sàng.')
                  : content(data)),
        ]),
      );
}

String _errorMessage(Object error) => switch (error) {
      ServerException(status: 400) => 'Tham số thống kê không hợp lệ.',
      ServerException(status: 401) =>
        'Phiên đã hết hạn. Vui lòng đăng nhập lại.',
      ServerException(status: 403) => 'Tài khoản không có quyền xem thống kê.',
      NetworkException(kind: NetworkFailureKind.timeout) =>
        'Kết nối quá thời gian chờ. Hãy thử lại.',
      _ => 'Không tải được số liệu. Hãy thử lại.',
    };

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => const EmptyStateWidget(
      title: 'Chưa có số liệu',
      message: 'Không có dữ liệu trong kết quả thống kê này.');
}

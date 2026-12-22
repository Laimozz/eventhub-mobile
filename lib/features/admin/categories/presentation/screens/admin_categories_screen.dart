import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/widgets/app_button.dart';
import '../../../../../core/widgets/empty_state_widget.dart';
import '../../../../../core/widgets/error_state_widget.dart';
import '../../../../../core/widgets/loading_indicator.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/models/admin_category.dart';
import '../controllers/admin_categories_controller.dart';
import '../widgets/admin_category_form.dart';

class AdminCategoriesScreen extends ConsumerStatefulWidget {
  const AdminCategoriesScreen({super.key});
  @override
  ConsumerState<AdminCategoriesScreen> createState() =>
      _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<AdminCategoriesScreen>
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
      ref.read(adminCategoriesForegroundProvider.notifier).state =
          state == AppLifecycleState.resumed;
  void open({AdminCategory? source, bool deleting = false}) {
    ref.read(adminCategoryActionProvider.notifier).prepare();
    showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AdminCategoryForm(source: source, deleting: deleting));
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider),
        state = ref.watch(adminCategoriesProvider),
        action = ref.watch(adminCategoryActionProvider);
    final controller = ref.read(adminCategoriesProvider.notifier),
        actions = ref.read(adminCategoryActionProvider.notifier);
    if (!auth.isAuthenticated || auth.user?.role != UserRole.admin) {
      return const SizedBox.shrink();
    }
    final busy = action.phase == CategoryActionPhase.submitting;
    return RefreshIndicator(
        onRefresh: controller.refresh,
        child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                      header: true,
                      child: Text('Quản lý danh mục',
                          style: Theme.of(context).textTheme.headlineSmall)),
                  const SizedBox(height: AppSpacing.md),
                  AppButton(
                      label: 'Thêm danh mục',
                      onPressed: busy ? null : () => open()),
                  if (action.message != null)
                    Padding(
                        padding:
                            const EdgeInsets.symmetric(vertical: AppSpacing.md),
                        child: Semantics(
                            liveRegion: true, child: Text(action.message!))),
                  if ([CategoryActionPhase.unknown, CategoryActionPhase.blocked]
                      .contains(action.phase))
                    AppButton(
                        label: 'Đã đối chiếu, cho phép thao tác mới',
                        variant: AppButtonVariant.outlined,
                        onPressed: actions.canReconcile
                            ? () => actions.acknowledge()
                            : null),
                  Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                          tooltip: 'Tải lại danh mục',
                          onPressed: controller.refresh,
                          icon: const Icon(Icons.refresh))),
                  state.when(
                      loading: () => const Center(child: LoadingIndicator()),
                      error: (_, __) => ErrorStateWidget(
                          message: 'Không tải được danh mục.',
                          onRetry: controller.refresh),
                      data: (data) {
                        if (data == null) {
                          return const Text(
                              'Danh sách tạm dừng hoặc phiên chưa sẵn sàng.');
                        }
                        final page = data.page;
                        return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('${page.totalElements} danh mục'),
                              if (page.items.isEmpty)
                                const EmptyStateWidget(
                                    title: 'Chưa có danh mục',
                                    message:
                                        'Danh mục mới sẽ xuất hiện sau khi hệ thống xác nhận tạo thành công.'),
                              for (final item in page.items)
                                Card(
                                    key: ValueKey(item.id),
                                    child: Padding(
                                        padding:
                                            const EdgeInsets.all(AppSpacing.md),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              Text(item.name,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleMedium),
                                              const SizedBox(
                                                  height: AppSpacing.sm),
                                              Text(item.description
                                                          ?.isNotEmpty ==
                                                      true
                                                  ? item.description!
                                                  : 'Chưa có mô tả'),
                                              const SizedBox(
                                                  height: AppSpacing.md),
                                              Wrap(
                                                  spacing: AppSpacing.sm,
                                                  runSpacing: AppSpacing.sm,
                                                  children: [
                                                    AppButton(
                                                        label: 'Sửa',
                                                        variant:
                                                            AppButtonVariant
                                                                .outlined,
                                                        onPressed: busy ||
                                                                data.changing
                                                            ? null
                                                            : () => open(
                                                                source: item)),
                                                    AppButton(
                                                        label: 'Xóa',
                                                        variant:
                                                            AppButtonVariant
                                                                .destructive,
                                                        onPressed: busy ||
                                                                data.changing
                                                            ? null
                                                            : () => open(
                                                                source: item,
                                                                deleting:
                                                                    true)),
                                                  ]),
                                            ]))),
                              if (data.message != null) Text(data.message!),
                              if (data.changing)
                                const Center(child: LoadingIndicator()),
                              if (page.totalPages > 0) ...[
                                Text(
                                    'Trang ${page.page + 1}/${page.totalPages}'),
                                const SizedBox(height: AppSpacing.md),
                                Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.sm,
                                    children: [
                                      AppButton(
                                          label: 'Trang trước',
                                          variant: AppButtonVariant.outlined,
                                          onPressed: data.changing ||
                                                  page.page == 0
                                              ? null
                                              : () =>
                                                  controller.go(page.page - 1)),
                                      AppButton(
                                          label: 'Trang sau',
                                          variant: AppButtonVariant.outlined,
                                          onPressed: data.changing ||
                                                  page.page + 1 >=
                                                      page.totalPages
                                              ? null
                                              : () =>
                                                  controller.go(page.page + 1)),
                                    ]),
                              ],
                            ]);
                      }),
                ])));
  }
}

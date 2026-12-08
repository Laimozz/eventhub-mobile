import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/widgets/app_button.dart';
import '../../../../../core/widgets/app_text_field.dart';
import '../../../../../core/widgets/confirmation_dialog.dart';
import '../../../../../core/widgets/empty_state_widget.dart';
import '../../../../../core/widgets/error_state_widget.dart';
import '../../../../../core/widgets/loading_indicator.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/models/admin_user.dart';
import '../controllers/admin_users_controller.dart';
import '../widgets/admin_user_form.dart';
import '../widgets/admin_user_tile.dart';

class AdminUsersScreen extends ConsumerStatefulWidget {
  const AdminUsersScreen({super.key});
  @override
  ConsumerState<AdminUsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<AdminUsersScreen>
    with WidgetsBindingObserver {
  final search = TextEditingController();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    search.clear();
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref.read(adminUsersForegroundProvider.notifier).state =
        state == AppLifecycleState.resumed;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
        authControllerProvider
            .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)),
        (_, __) => search.clear());
    final state = ref.watch(adminUsersProvider),
        query = ref.watch(adminUsersQueryProvider);
    final list = ref.read(adminUsersProvider.notifier);
    final auth = ref.watch(authControllerProvider);
    if (!auth.isAuthenticated || auth.user?.role != UserRole.admin) {
      return const SizedBox.shrink();
    }
    return RefreshIndicator(
        onRefresh: list.refresh,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.md),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(
                header: true,
                child: Text('Quản lý người dùng',
                    style: Theme.of(context).textTheme.headlineSmall)),
            const SizedBox(height: AppSpacing.md),
            AppButton(
                label: 'Thêm người dùng',
                onPressed: () {
                  ref.read(adminUserActionsProvider.notifier).prepareCreate();
                  showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => const AdminUserForm());
                }),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
                controller: search,
                label: 'Tìm tên hoặc email',
                prefix: const Icon(Icons.search),
                onChanged: list.search),
            const SizedBox(height: AppSpacing.sm),
            Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.xs, children: [
              for (final role in <String?>[null, ...adminUserRoles])
                ChoiceChip(
                    label: Text(role == null ? 'Tất cả' : adminRoleLabel(role)),
                    selected: query.role == role,
                    onSelected: (v) {
                      if (v) list.role(role);
                    }),
            ]),
            const SizedBox(height: AppSpacing.md),
            state.when(
                loading: () => const Center(child: LoadingIndicator()),
                error: (_, __) => ErrorStateWidget(
                    message: 'Không tải được danh sách người dùng.',
                    onRetry: list.refresh),
                data: (data) {
                  if (data == null) {
                    return const Text(
                        'Danh sách tạm dừng hoặc phiên chưa sẵn sàng.');
                  }
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('${data.totalElements} người dùng phù hợp'),
                        Align(
                            alignment: Alignment.centerRight,
                            child: IconButton(
                                tooltip: 'Tải lại người dùng',
                                onPressed: list.refresh,
                                icon: const Icon(Icons.refresh))),
                        if (data.items.isEmpty)
                          const EmptyStateWidget(
                              title: 'Không có người dùng',
                              message: 'Thử tên, email hoặc vai trò khác.'),
                        for (final user in data.items)
                          AdminUserTile(
                              key: ValueKey(user.id),
                              user: user,
                              onOpen: () => showDialog<void>(
                                  context: context,
                                  barrierDismissible: false,
                                  builder: (_) => _UserDetails(user: user))),
                        if (data.message != null) Text(data.message!),
                        if (data.hasNext)
                          AppButton(
                              label: 'Tải thêm',
                              isLoading: data.loadingMore,
                              onPressed: list.loadMore,
                              variant: AppButtonVariant.outlined),
                      ]);
                }),
          ]),
        ));
  }
}

class _UserDetails extends ConsumerStatefulWidget {
  const _UserDetails({required this.user});
  final AdminUser user;
  @override
  ConsumerState<_UserDetails> createState() => _UserDetailsState();
}

class _UserDetailsState extends ConsumerState<_UserDetails> {
  late final int? owner, epoch;
  AdminUser? confirming;
  @override
  void initState() {
    super.initState();
    owner = ref.read(authControllerProvider).user?.id;
    epoch = ref.read(apiClientProvider).session?.epoch;
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final users = ref.watch(adminUsersProvider).asData?.value;
    ref.watch(adminUserActionsProvider);
    final actions = ref.read(adminUserActionsProvider.notifier);
    if (!auth.isAuthenticated ||
        auth.user?.id != owner ||
        auth.user?.role != UserRole.admin ||
        ref.read(apiClientProvider).session?.epoch != epoch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
      return const SizedBox.shrink();
    }
    final user =
        users?.items.where((u) => u.id == widget.user.id).firstOrNull ??
            widget.user;
    final action = actions.action(user.id),
        busy = action.phase == UserActionPhase.submitting;
    if (confirming case final AdminUser target) {
      return ConfirmationDialog(
          title: target.status == 'ACTIVE'
              ? 'Xác nhận khóa tài khoản'
              : 'Xác nhận mở khóa',
          message:
              '${target.name}\n${target.email}\n${adminRoleLabel(target.role)}\n${actions.fresh(target) ? 'Đổi trạng thái thành ${target.status == 'ACTIVE' ? 'Đã khóa' : 'Hoạt động'}.' : 'Danh sách đã thay đổi. Đóng xác nhận và kiểm tra lại.'}',
          confirmLabel: 'Xác nhận thay đổi',
          destructive: target.status == 'ACTIVE',
          onConfirm: actions.canStatus(target)
              ? () async {
                  setState(() => confirming = null);
                  await actions.status(target);
                }
              : null,
          onCancel: () => setState(() => confirming = null));
    }
    return PopScope(
        canPop: !busy,
        child: AlertDialog(
          scrollable: true,
          title: const Text('Thông tin tài khoản'),
          content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(user.name),
                Text(user.email),
                Text(user.phone ?? 'Chưa có số điện thoại'),
                Text(adminRoleLabel(user.role)),
                Text(user.statusLabel),
                const SizedBox(height: AppSpacing.md),
                if (user.id == owner)
                  const Text('Không thể khóa tài khoản đang đăng nhập.'),
                if (!actions.fresh(user))
                  const Text(
                      'Thông tin có thể đã cũ. Tải lại danh sách trước thao tác.'),
                if (action.message != null)
                  Semantics(liveRegion: true, child: Text(action.message!)),
                if ([UserActionPhase.unknown, UserActionPhase.blocked]
                    .contains(action.phase))
                  AppButton(
                      label: 'Đã đối chiếu, cho phép xác nhận mới',
                      variant: AppButtonVariant.outlined,
                      onPressed: actions.canReconcile(user.id)
                          ? () => actions.acknowledge(user.id)
                          : null),
                AppButton(
                    label: 'Tải lại danh sách',
                    onPressed: busy
                        ? null
                        : () => ref.read(adminUsersProvider.notifier).refresh(),
                    variant: AppButtonVariant.outlined),
              ]),
          actions: [
            AppButton(
                label: 'Đóng',
                onPressed: busy ? null : () => Navigator.of(context).pop(),
                variant: AppButtonVariant.text),
            AppButton(
                label: user.status == 'LOCKED' ? 'Mở khóa' : 'Khóa tài khoản',
                isLoading: busy,
                onPressed: actions.canStatus(user)
                    ? () => setState(() => confirming = user)
                    : null,
                variant: user.status == 'ACTIVE'
                    ? AppButtonVariant.destructive
                    : AppButtonVariant.primary),
          ],
        ));
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/widgets/app_button.dart';
import '../../../../../core/widgets/app_text_field.dart';
import '../../../../../core/widgets/confirmation_dialog.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/models/admin_user.dart';
import '../controllers/admin_users_controller.dart';

class AdminUserForm extends ConsumerStatefulWidget {
  const AdminUserForm({super.key});
  @override
  ConsumerState<AdminUserForm> createState() => _UserFormState();
}

class _UserFormState extends ConsumerState<AdminUserForm>
    with WidgetsBindingObserver {
  final fields = {
    for (final key in ['fullName', 'email', 'phone', 'password'])
      key: TextEditingController()
  };
  final edited = <String>{};
  final form = GlobalKey<FormState>();
  String role = 'CUSTOMER';
  bool confirming = false;
  late final int? owner, epoch;
  @override
  void initState() {
    super.initState();
    owner = ref.read(authControllerProvider).user?.id;
    epoch = ref.read(apiClientProvider).session?.epoch;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final c in fields.values) {
      c.clear();
      c.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      fields['password']!.clear();
      setState(() => confirming = false);
    }
  }

  bool get owned {
    final auth = ref.read(authControllerProvider);
    return auth.isAuthenticated &&
        auth.user?.id == owner &&
        auth.user?.role == UserRole.admin &&
        ref.read(apiClientProvider).session?.epoch == epoch;
  }

  CreateAdminUser request() => CreateAdminUser(
      fullName: fields['fullName']!.text,
      email: fields['email']!.text,
      phone: fields['phone']!.text,
      password: fields['password']!.text,
      role: role);
  Future<void> submit() async {
    if (!owned || !confirming) return;
    final data = request();
    // Remove the visible credential immediately; only the active request owns it.
    fields['password']!.clear();
    setState(() => confirming = false);
    await ref.read(adminUserActionsProvider.notifier).create(data);
    if (!mounted) return;
    fields['password']!.clear();
    edited.clear();
    if (ref.read(adminUserActionsProvider)[0]?.phase ==
        UserActionPhase.confirmed) {
      for (final c in fields.values) {
        c.clear();
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authControllerProvider);
    ref.watch(adminUserActionsProvider);
    ref.watch(adminUsersProvider);
    final actions = ref.read(adminUserActionsProvider.notifier);
    final action = actions.action(0);
    final busy = action.phase == UserActionPhase.submitting;
    if (!owned) {
      for (final c in fields.values) {
        c.clear();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
      return const SizedBox.shrink();
    }
    if (confirming) {
      return ConfirmationDialog(
          title: 'Xác nhận tạo tài khoản',
          message:
              '${fields['fullName']!.text.trim()}\n${fields['email']!.text.trim().toLowerCase()}\n${adminRoleLabel(role)}\nTạo tài khoản hoạt động với thông tin đã nhập.',
          confirmLabel: 'Xác nhận tạo',
          onConfirm: actions.canCreate ? submit : null,
          onCancel: () => setState(() => confirming = false));
    }
    return PopScope(
        canPop: !busy,
        child: Dialog(
            child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Form(
                key: form,
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Tạo người dùng',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: AppSpacing.md),
                      for (final (key, label) in [
                        ('fullName', 'Họ tên'),
                        ('email', 'Email'),
                        ('phone', 'Số điện thoại'),
                        ('password', 'Mật khẩu')
                      ]) ...[
                        AppTextField(
                            key: ValueKey('create-$key'),
                            controller: fields[key],
                            label: label,
                            enabled: !busy && actions.canCreate,
                            obscureText: key == 'password',
                            keyboardType: key == 'email'
                                ? TextInputType.emailAddress
                                : key == 'phone'
                                    ? TextInputType.phone
                                    : null,
                            validator: (v) => adminUserFieldError(key, v ?? ''),
                            errorText: edited.contains(key)
                                ? null
                                : action.fields[key],
                            onChanged: (_) => setState(() => edited.add(key))),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      const Text('Vai trò'),
                      Wrap(spacing: AppSpacing.sm, children: [
                        for (final value in creatableUserRoles)
                          ChoiceChip(
                              label: Text(adminRoleLabel(value)),
                              selected: role == value,
                              onSelected: !busy && actions.canCreate
                                  ? (selected) {
                                      if (selected) {
                                        setState(() => role = value);
                                      }
                                    }
                                  : null),
                      ]),
                      if (action.message != null)
                        Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.md),
                            child: Semantics(
                                liveRegion: true,
                                child: Text(action.message!))),
                      if ([UserActionPhase.unknown, UserActionPhase.blocked]
                          .contains(action.phase)) ...[
                        AppButton(
                            label: 'Tải lại danh sách',
                            onPressed: () =>
                                ref.read(adminUsersProvider.notifier).refresh(),
                            variant: AppButtonVariant.outlined),
                        const SizedBox(height: AppSpacing.sm),
                        AppButton(
                            label: 'Đã đối chiếu, nhập yêu cầu mới',
                            onPressed: actions.canReconcile(0)
                                ? () {
                                    actions.acknowledge(0);
                                    for (final c in fields.values) {
                                      c.clear();
                                    }
                                    edited.clear();
                                    setState(() {});
                                  }
                                : null,
                            variant: AppButtonVariant.outlined),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      AppButton(
                          label: 'Kiểm tra và tạo',
                          isLoading: busy,
                          onPressed: actions.canCreate
                              ? () {
                                  if (form.currentState!.validate()) {
                                    FocusScope.of(context).unfocus();
                                    setState(() => confirming = true);
                                  }
                                }
                              : null),
                      const SizedBox(height: AppSpacing.sm),
                      AppButton(
                          label: 'Đóng',
                          onPressed:
                              busy ? null : () => Navigator.of(context).pop(),
                          variant: AppButtonVariant.text),
                    ]),
              )),
        )));
  }
}

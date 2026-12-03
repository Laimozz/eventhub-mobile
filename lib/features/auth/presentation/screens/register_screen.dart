import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/router/redirect_policy.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_shadows.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/models/user_role.dart';
import '../controllers/auth_controller.dart';
import '../controllers/auth_form_state.dart';
import 'auth_form_support.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key, this.from});
  final String? from;
  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(),
      _email = TextEditingController(),
      _phone = TextEditingController(),
      _password = TextEditingController(),
      _confirm = TextEditingController();
  var _role = UserRole.customer;
  @override
  void dispose() {
    for (final controller in [_name, _email, _phone, _password, _confirm]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _login({bool registered = false}) {
    ref.read(authControllerProvider.notifier).clearFeedback();
    final from = safeDestination(widget.from);
    context.goNamed(AppRoute.login.name, queryParameters: {
      if (from != null) 'from': from,
      if (registered) 'registered': '1'
    });
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final success = await ref.read(authControllerProvider.notifier).register(
        email: _email.text,
        password: _password.text,
        fullName: _name.text,
        phone: _phone.text,
        role: _role);
    if (mounted && success) _login(registered: true);
  }

  @override
  Widget build(BuildContext context) {
    final submission = ref.watch(authFormStateProvider);
    final feedback = submission.form == AuthForm.register
        ? submission
        : const AuthFormState();
    final busy = submission.busy;
    void changed(String _) =>
        ref.read(authControllerProvider.notifier).clearFeedback();
    return AuthPage(
        registration: true,
        title: 'Tạo tài khoản mới',
        subtitle: 'Tham gia nền tảng mua vé và quản lý sự kiện EventHub.',
        onBack: busy ? null : _login,
        children: [
          Text('Bạn tham gia với tư cách nào?',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final role in [UserRole.customer, UserRole.organizer]) ...[
              if (role == UserRole.organizer)
                const SizedBox(width: AppSpacing.mobileGutter),
              Expanded(
                  child: _RoleCard(
                      role: role,
                      selected: _role == role,
                      onTap: busy
                          ? null
                          : () {
                              setState(() => _role = role);
                              changed('');
                            })),
            ],
          ]),
          AuthFeedback(feedback.fields['role']),
          const SizedBox(height: AppSpacing.md),
          AuthFormCard(
              child: AutofillGroup(
                  child: Form(
                      key: _form,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AuthFeedback(feedback.message),
                            AppTextField(
                                controller: _name,
                                label: _role == UserRole.customer
                                    ? 'Họ và tên'
                                    : 'Tên đơn vị / Họ tên đại diện',
                                validator: AuthValidation.fullName,
                                enabled: !busy,
                                errorText: feedback.fields['fullName'],
                                prefix: const Icon(Icons.person_outline),
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.name],
                                onChanged: changed),
                            const SizedBox(height: AppSpacing.md),
                            AppTextField(
                                controller: _email,
                                label: 'Địa chỉ Email',
                                validator: AuthValidation.email,
                                enabled: !busy,
                                errorText: feedback.fields['email'],
                                prefix: const Icon(Icons.mail_outline),
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.email],
                                onChanged: changed),
                            const SizedBox(height: AppSpacing.md),
                            AppTextField(
                                controller: _phone,
                                label: 'Số điện thoại (không bắt buộc)',
                                validator: AuthValidation.phone,
                                enabled: !busy,
                                errorText: feedback.fields['phone'],
                                keyboardType: TextInputType.phone,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [
                                  AutofillHints.telephoneNumber
                                ],
                                onChanged: changed),
                            const SizedBox(height: AppSpacing.md),
                            AppTextField(
                                controller: _password,
                                label: 'Mật khẩu bảo vệ',
                                enabled: !busy,
                                obscureText: true,
                                validator: (value) => AuthValidation.password(
                                    value,
                                    registration: true),
                                errorText: feedback.fields['password'],
                                prefix: const Icon(Icons.lock_outline),
                                textInputAction: TextInputAction.next,
                                autofillHints: const [
                                  AutofillHints.newPassword
                                ],
                                onChanged: changed),
                            const SizedBox(height: AppSpacing.sm),
                            const Text(
                                'Tối thiểu 8 ký tự, tối đa 72 byte UTF-8.'),
                            const SizedBox(height: AppSpacing.md),
                            AppTextField(
                                controller: _confirm,
                                label: 'Xác nhận mật khẩu',
                                enabled: !busy,
                                obscureText: true,
                                validator: (value) => value != _password.text ||
                                        (value?.isEmpty ?? true)
                                    ? 'Mật khẩu xác nhận chưa khớp'
                                    : null,
                                textInputAction: TextInputAction.done,
                                onChanged: changed,
                                onFieldSubmitted: (_) {
                                  if (!busy) _submit();
                                }),
                            const SizedBox(height: AppSpacing.lg),
                            AppButton(
                                label: 'Đăng ký tài khoản',
                                isLoading: busy,
                                onPressed: _submit,
                                leading: const Icon(Icons.arrow_forward)),
                          ])))),
          const SizedBox(height: AppSpacing.md),
          AppButton(
              label: 'Đã có tài khoản? Đăng nhập ngay',
              variant: AppButtonVariant.text,
              onPressed: busy ? null : _login),
        ]);
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard(
      {required this.role, required this.selected, required this.onTap});
  final UserRole role;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final customer = role == UserRole.customer;
    return Semantics(
        selected: selected,
        button: true,
        child: DecoratedBox(
            decoration: BoxDecoration(
                borderRadius: AppRadius.button,
                boxShadow: selected ? AppShadows.card : null),
            child: Material(
                color: selected
                    ? AppColors.surfaceContainerLowest
                    : AppColors.surfaceContainerLow,
                borderRadius: AppRadius.button,
                child: InkWell(
                    borderRadius: AppRadius.button,
                    onTap: onTap,
                    child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.mobileGutter),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Icon(
                                    customer
                                        ? Icons.confirmation_number_outlined
                                        : Icons.business_outlined,
                                    color: AppColors.primary),
                                const Spacer(),
                                if (selected)
                                  const Icon(Icons.check_circle,
                                      color: AppColors.primary)
                              ]),
                              const SizedBox(height: AppSpacing.md),
                              Text(customer ? 'Khách hàng' : 'Ban tổ chức',
                                  style:
                                      Theme.of(context).textTheme.titleSmall),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                  customer
                                      ? 'Mua vé, tham gia sự kiện'
                                      : 'Đăng bán vé và quản lý sự kiện',
                                  style: Theme.of(context).textTheme.bodySmall),
                            ]))))));
  }
}

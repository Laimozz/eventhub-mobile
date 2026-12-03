import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/router/redirect_policy.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../controllers/auth_controller.dart';
import '../controllers/auth_form_state.dart';
import 'auth_form_support.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.from, this.registered = false});
  final String? from;
  final bool registered;
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController(), _password = TextEditingController();
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    ref
        .read(authControllerProvider.notifier)
        .login(email: _email.text, password: _password.text);
  }

  @override
  Widget build(BuildContext context) {
    final submission = ref.watch(authFormStateProvider);
    final feedback =
        submission.form == AuthForm.login ? submission : const AuthFormState();
    final busy = submission.busy;
    void changed(String _) =>
        ref.read(authControllerProvider.notifier).clearFeedback();
    return AuthPage(
        title: 'EventHub',
        subtitle:
            'Chào mừng trở lại! Nền tảng đặt vé và trải nghiệm sự kiện trực tuyến hàng đầu.',
        children: [
          if (widget.registered)
            const AuthFeedback('Đăng ký thành công. Vui lòng đăng nhập.',
                success: true),
          AuthFormCard(
              child: AutofillGroup(
                  child: Form(
                      key: _form,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AuthFeedback(feedback.message),
                            AppTextField(
                                controller: _email,
                                label: 'Địa chỉ Email',
                                enabled: !busy,
                                validator: AuthValidation.email,
                                errorText: feedback.fields['email'],
                                prefix: const Icon(Icons.mail_outline),
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.username],
                                onChanged: changed),
                            const SizedBox(height: AppSpacing.lg),
                            AppTextField(
                                controller: _password,
                                label: 'Mật khẩu',
                                enabled: !busy,
                                obscureText: true,
                                validator: AuthValidation.password,
                                errorText: feedback.fields['password'],
                                prefix: const Icon(Icons.lock_outline),
                                textInputAction: TextInputAction.done,
                                autofillHints: const [AutofillHints.password],
                                onChanged: changed,
                                onFieldSubmitted: (_) {
                                  if (!busy) _submit();
                                }),
                            const SizedBox(height: AppSpacing.lg),
                            AppButton(
                                label: 'Đăng nhập',
                                isLoading: busy,
                                onPressed: _submit,
                                leading: const Icon(Icons.login)),
                          ])))),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
              label: 'Chưa có tài khoản? Đăng ký ngay',
              variant: AppButtonVariant.text,
              onPressed: busy
                  ? null
                  : () {
                      ref.read(authControllerProvider.notifier).clearFeedback();
                      final from = safeDestination(widget.from);
                      context.goNamed(AppRoute.register.name,
                          queryParameters: {if (from != null) 'from': from});
                    }),
          AppButton(
              label: 'Khám phá sự kiện mà không cần đăng nhập',
              variant: AppButtonVariant.outlined,
              onPressed:
                  busy ? null : () => context.goNamed(AppRoute.home.name)),
        ]);
  }
}

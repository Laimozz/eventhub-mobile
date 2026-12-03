import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/models/user_profile.dart';
import '../controllers/profile_controller.dart';
import 'profile_scaffold.dart';

class ChangePasswordScreen extends StatelessWidget {
  const ChangePasswordScreen({super.key});
  @override
  Widget build(BuildContext context) => ProfileScaffold(
      title: 'Đổi mật khẩu', builder: (s) => _PasswordForm(state: s));
}

class _PasswordForm extends ConsumerStatefulWidget {
  const _PasswordForm({required this.state});
  final ProfileState state;
  @override
  ConsumerState<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends ConsumerState<_PasswordForm> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController(),
      _next = TextEditingController(),
      _confirm = TextEditingController();
  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final ok = await ref
        .read(profileControllerProvider.notifier)
        .changePassword(_current.text, _next.text, _confirm.text);
    if (!mounted) return;
    if (ok ||
        ref.read(profileControllerProvider).valueOrNull?.uncertain == true) {
      _current.clear();
      _next.clear();
      _confirm.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return Form(
        key: _form,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.profile!.user.fullName,
                            style: Theme.of(context).textTheme.titleLarge),
                        Text(s.profile!.user.email)
                      ]))),
          const SizedBox(height: AppSpacing.md),
          const Card(
              child: Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: Text(
                      'Mật khẩu mới phải có 8–72 ký tự, gồm chữ hoa, chữ thường, chữ số và ký tự đặc biệt; khác mật khẩu hiện tại.'))),
          for (final (key, label, controller) in [
            ('currentPassword', 'Mật khẩu hiện tại', _current),
            ('newPassword', 'Mật khẩu mới', _next),
            ('confirmPassword', 'Xác nhận mật khẩu mới', _confirm)
          ])
            Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: AppTextField(
                    key: ValueKey(key),
                    controller: controller,
                    label: label,
                    obscureText: true,
                    enabled: !s.busy && !s.uncertain,
                    errorText: s.fields[key],
                    onChanged: (_) => ref
                        .read(profileControllerProvider.notifier)
                        .clearFeedback(),
                    validator: (_) => ProfileValidation.password(
                        _current.text, _next.text, _confirm.text)[key])),
          const SizedBox(height: AppSpacing.md),
          if (s.message != null)
            Semantics(liveRegion: true, child: Text(s.message!)),
          const SizedBox(height: AppSpacing.md),
          AppButton(
              label: 'Lưu mật khẩu mới',
              isLoading: s.busy,
              onPressed: s.uncertain ? null : _save),
          const SizedBox(height: AppSpacing.md),
          const Text(
              'Thao tác này không xác nhận đăng xuất các thiết bị khác.'),
        ]));
  }
}

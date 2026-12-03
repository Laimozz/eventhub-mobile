import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/models/user_profile.dart';
import '../controllers/profile_controller.dart';
import 'profile_scaffold.dart';

class EditProfileScreen extends StatelessWidget {
  const EditProfileScreen({super.key});
  @override
  Widget build(BuildContext context) => ProfileScaffold(
      title: 'Chỉnh sửa hồ sơ', builder: (s) => _EditForm(state: s));
}

class _EditForm extends ConsumerStatefulWidget {
  const _EditForm({required this.state});
  final ProfileState state;
  @override
  ConsumerState<_EditForm> createState() => _EditFormState();
}

class _EditFormState extends ConsumerState<_EditForm> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _fields = {
    for (final key in ProfileValidation.fields)
      key:
          TextEditingController(text: widget.state.profile!.editable[key] ?? '')
  };
  static const _labels = {
    'fullName': 'Họ và tên',
    'email': 'Email',
    'phone': 'Số điện thoại',
    'dateOfBirth': 'Ngày sinh (YYYY-MM-DD)',
    'gender': 'Giới tính',
    'city': 'Tỉnh / Thành phố',
    'preferredCategories': 'Thể loại quan tâm'
  };
  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final data = {
      for (final e in _fields.entries)
        e.key: e.key == 'dateOfBirth' && e.value.text.trim().isEmpty
            ? null
            : e.value.text.trim()
    };
    data['phone'] = ProfileValidation.phone(_fields['phone']!.text);
    final ok = await ref.read(profileControllerProvider.notifier).save(data);
    if (!mounted || !ok) return;
    final profile = ref.read(profileControllerProvider).valueOrNull?.profile;
    if (profile != null) {
      for (final e in _fields.entries) {
        e.value.text = profile.editable[e.key] ?? '';
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return Form(
        key: _form,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Card(
              child: Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: Text(
                      'Thông tin tài khoản được xác nhận bởi hệ thống. Vai trò không thể thay đổi tại đây.'))),
          for (final key in ProfileValidation.fields)
            Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: AppTextField(
                    key: ValueKey(key),
                    controller: _fields[key],
                    label: _labels[key]!,
                    enabled: !s.busy && !s.uncertain,
                    errorText: s.fields[key],
                    onChanged: (_) => ref
                        .read(profileControllerProvider.notifier)
                        .clearFeedback(),
                    validator: (v) => ProfileValidation.field(key, v ?? ''),
                    keyboardType: key == 'email'
                        ? TextInputType.emailAddress
                        : key == 'phone'
                            ? TextInputType.phone
                            : TextInputType.text)),
          const SizedBox(height: AppSpacing.md),
          if (s.message != null)
            Semantics(liveRegion: true, child: Text(s.message!)),
          const SizedBox(height: AppSpacing.md),
          AppButton(
              label: 'Lưu thay đổi',
              isLoading: s.busy,
              onPressed: s.uncertain ? null : _save),
          if (s.uncertain)
            TextButton(
                onPressed: () =>
                    ref.read(profileControllerProvider.notifier).refresh(),
                child: const Text('Tải lại hồ sơ để kiểm tra')),
        ]));
  }
}

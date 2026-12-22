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
    'dateOfBirth': 'Ngày sinh',
    'gender': 'Giới tính',
    'city': 'Tỉnh / Thành phố',
    'preferredCategories': 'Thể loại quan tâm'
  };
  static const _genders = {
    '': 'Chưa chọn',
    'MALE': 'Nam',
    'FEMALE': 'Nữ',
    'OTHER': 'Khác',
  };
  static const _cities = [
    'An Giang',
    'Bắc Ninh',
    'Cà Mau',
    'Cao Bằng',
    'Cần Thơ',
    'Đà Nẵng',
    'Đắk Lắk',
    'Điện Biên',
    'Đồng Nai',
    'Đồng Tháp',
    'Gia Lai',
    'Hà Nội',
    'Hà Tĩnh',
    'Hải Phòng',
    'Huế',
    'Hưng Yên',
    'Khánh Hòa',
    'Lai Châu',
    'Lâm Đồng',
    'Lạng Sơn',
    'Lào Cai',
    'Nghệ An',
    'Ninh Bình',
    'Phú Thọ',
    'Quảng Ngãi',
    'Quảng Ninh',
    'Quảng Trị',
    'Sơn La',
    'Tây Ninh',
    'Thái Nguyên',
    'Thanh Hóa',
    'Hồ Chí Minh',
    'Tuyên Quang',
    'Vĩnh Long',
  ];

  Future<void> _pickDateOfBirth() async {
    if (widget.state.busy || widget.state.uncertain) return;
    FocusScope.of(context).unfocus();
    final today = DateUtils.dateOnly(DateTime.now());
    final lastDate = today.subtract(const Duration(days: 1));
    final firstDate = DateTime(1);
    final current = DateTime.tryParse(_fields['dateOfBirth']!.text);
    final initial =
        current ?? DateTime(today.year - 18, today.month, today.day);
    final selected = await showDatePicker(
        context: context,
        initialDate: initial.isBefore(firstDate)
            ? firstDate
            : initial.isAfter(lastDate)
                ? lastDate
                : initial,
        firstDate: firstDate,
        lastDate: lastDate,
        initialEntryMode: DatePickerEntryMode.calendarOnly,
        helpText: 'Chọn ngày sinh',
        cancelText: 'Hủy',
        confirmText: 'Chọn');
    if (!mounted ||
        selected == null ||
        widget.state.busy ||
        widget.state.uncertain) {
      return;
    }
    setState(() {
      _fields['dateOfBirth']!.text =
          '${selected.year.toString().padLeft(4, '0')}-${selected.month.toString().padLeft(2, '0')}-${selected.day.toString().padLeft(2, '0')}';
    });
    ref.read(profileControllerProvider.notifier).clearFeedback();
  }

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
          for (final key in ProfileValidation.fields)
            Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: switch (key) {
                  'dateOfBirth' => TextFormField(
                      key: ValueKey(key),
                      controller: _fields[key],
                      readOnly: true,
                      enabled: !s.busy && !s.uncertain,
                      onTap: _pickDateOfBirth,
                      forceErrorText: s.fields[key],
                      validator: (v) => ProfileValidation.field(key, v ?? ''),
                      decoration: InputDecoration(
                          labelText: _labels[key],
                          hintText: 'Chọn ngày sinh',
                          errorMaxLines: 4,
                          prefixIcon: const Icon(Icons.calendar_month_outlined),
                          suffixIcon: _fields[key]!.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Xóa ngày sinh',
                                  onPressed: s.busy || s.uncertain
                                      ? null
                                      : () {
                                          setState(() => _fields[key]!.clear());
                                          ref
                                              .read(profileControllerProvider
                                                  .notifier)
                                              .clearFeedback();
                                        },
                                  icon: const Icon(Icons.close)))),
                  'gender' => DropdownButtonFormField<String>(
                      key: ValueKey((key, _fields[key]!.text)),
                      initialValue: _fields[key]!.text,
                      isExpanded: true,
                      decoration: InputDecoration(
                          labelText: _labels[key], errorMaxLines: 4),
                      forceErrorText: s.fields[key],
                      validator: (v) => ProfileValidation.field(key, v ?? ''),
                      items: [
                        for (final entry in _genders.entries)
                          DropdownMenuItem(
                              value: entry.key, child: Text(entry.value)),
                        if (!_genders.containsKey(_fields[key]!.text))
                          DropdownMenuItem(
                              value: _fields[key]!.text,
                              child: Text(_fields[key]!.text)),
                      ],
                      onChanged: s.busy || s.uncertain
                          ? null
                          : (value) {
                              setState(() => _fields[key]!.text = value ?? '');
                              ref
                                  .read(profileControllerProvider.notifier)
                                  .clearFeedback();
                            }),
                  'city' => DropdownButtonFormField<String>(
                      key: ValueKey((key, _fields[key]!.text)),
                      initialValue: _fields[key]!.text,
                      isExpanded: true,
                      menuMaxHeight: 360,
                      decoration: InputDecoration(
                          labelText: _labels[key], errorMaxLines: 4),
                      forceErrorText: s.fields[key],
                      validator: (v) => ProfileValidation.field(key, v ?? ''),
                      items: [
                        const DropdownMenuItem(
                            value: '', child: Text('Chưa chọn')),
                        for (final city in _cities)
                          DropdownMenuItem(value: city, child: Text(city)),
                        if (_fields[key]!.text.isNotEmpty &&
                            !_cities.contains(_fields[key]!.text))
                          DropdownMenuItem(
                              value: _fields[key]!.text,
                              child: Text(_fields[key]!.text)),
                      ],
                      onChanged: s.busy || s.uncertain
                          ? null
                          : (value) {
                              setState(() => _fields[key]!.text = value ?? '');
                              ref
                                  .read(profileControllerProvider.notifier)
                                  .clearFeedback();
                            }),
                  _ => AppTextField(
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
                              : TextInputType.text),
                }),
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

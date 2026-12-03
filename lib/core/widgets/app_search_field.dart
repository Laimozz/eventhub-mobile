import 'package:flutter/material.dart';
import '../../app/theme/app_radius.dart';

/// Input only; debounce and filter behavior belong to the feature controller.
class AppSearchField extends StatelessWidget {
  const AppSearchField(
      {super.key,
      required this.controller,
      this.hintText = 'Tìm tên sự kiện',
      required this.onChanged,
      required this.onClear});
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  @override
  Widget build(BuildContext context) => TextField(
      controller: controller,
      onChanged: onChanged,
      maxLength: 255,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
          hintText: hintText,
          counterText: '',
          prefixIcon: const Icon(Icons.search),
          border: const OutlineInputBorder(borderRadius: AppRadius.button),
          suffixIcon: IconButton(
              tooltip: 'Xóa tìm kiếm',
              onPressed: onClear,
              icon: const Icon(Icons.close))));
}

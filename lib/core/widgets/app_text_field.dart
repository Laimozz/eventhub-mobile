import 'package:flutter/material.dart';
import '../../app/theme/app_spacing.dart';

class AppTextField extends StatefulWidget {
  const AppTextField(
      {super.key,
      this.controller,
      required this.label,
      this.validator,
      this.errorText,
      this.prefix,
      this.suffix,
      this.obscureText = false,
      this.keyboardType,
      this.onChanged,
      this.onFieldSubmitted,
      this.focusNode,
      this.enabled = true,
      this.autovalidateMode = AutovalidateMode.disabled,
      this.textInputAction,
      this.autofillHints});
  final TextEditingController? controller;
  final String label;
  final FormFieldValidator<String>? validator;
  final String? errorText;
  final Widget? prefix;

  /// When supplied, replaces the built-in password reveal control.
  final Widget? suffix;
  final bool obscureText;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;
  final FocusNode? focusNode;
  final bool enabled;
  final AutovalidateMode autovalidateMode;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  bool _revealed = false;
  @override
  void didUpdateWidget(covariant AppTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.obscureText != widget.obscureText ||
        oldWidget.controller != widget.controller) {
      _revealed = false;
    }
  }

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        validator: widget.validator,
        forceErrorText: widget.errorText,
        focusNode: widget.focusNode,
        enabled: widget.enabled,
        onChanged: widget.onChanged,
        onFieldSubmitted: widget.onFieldSubmitted,
        keyboardType: widget.keyboardType,
        textInputAction: widget.textInputAction,
        autofillHints: widget.autofillHints,
        obscureText: widget.obscureText && !_revealed,
        autocorrect: !widget.obscureText,
        enableSuggestions: !widget.obscureText,
        autovalidateMode: widget.autovalidateMode,
        decoration: InputDecoration(
            labelText: widget.label,
            prefixIcon: widget.prefix,
            errorMaxLines: 4,
            suffixIcon: widget.suffix ??
                (widget.obscureText
                    ? IconButton(
                        tooltip: _revealed ? 'Ẩn mật khẩu' : 'Hiện mật khẩu',
                        constraints: const BoxConstraints(
                            minWidth: AppSpacing.touchTarget,
                            minHeight: AppSpacing.touchTarget),
                        onPressed: widget.enabled
                            ? () => setState(() => _revealed = !_revealed)
                            : null,
                        icon: Icon(_revealed
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined))
                    : null)),
      );
}

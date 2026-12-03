import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/app_radius.dart';
import '../../app/theme/app_spacing.dart';
import '../../app/theme/app_text_styles.dart';

enum AppButtonVariant { primary, secondary, outlined, text, destructive }

enum AppButtonShape { rounded, compact, pill }

class AppButton extends StatelessWidget {
  const AppButton(
      {super.key,
      required this.label,
      required this.onPressed,
      this.leading,
      this.isLoading = false,
      this.variant = AppButtonVariant.primary,
      this.shape = AppButtonShape.rounded,
      this.focusNode});
  final String label;
  final VoidCallback? onPressed;
  final Widget? leading;
  final bool isLoading;
  final AppButtonVariant variant;
  final AppButtonShape shape;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (variant) {
      AppButtonVariant.primary => (
          AppColors.primaryContainer,
          AppColors.onPrimaryContainer
        ),
      AppButtonVariant.secondary => (
          AppColors.secondary,
          AppColors.onSecondary
        ),
      AppButtonVariant.destructive => (AppColors.error, AppColors.onError),
      _ => (Colors.transparent, AppColors.primary),
    };
    final border = switch (shape) {
      AppButtonShape.pill => AppRadius.pill,
      AppButtonShape.compact =>
        const RoundedRectangleBorder(borderRadius: AppRadius.field),
      AppButtonShape.rounded =>
        const RoundedRectangleBorder(borderRadius: AppRadius.button),
    };
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(
          Size(AppSpacing.touchTarget, AppSpacing.touchTarget)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.mobileGutter)),
      textStyle: const WidgetStatePropertyAll(AppTextStyles.labelLg),
      shape: WidgetStatePropertyAll(border),
      backgroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled)
              ? AppColors.surfaceContainerHighest
              : background),
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled)
              ? AppColors.onSurfaceVariant
              : foreground),
      side: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? const BorderSide(color: AppColors.onSurface, width: 2)
              : variant == AppButtonVariant.outlined
                  ? const BorderSide(color: AppColors.outline)
                  : BorderSide.none),
      overlayColor: WidgetStateProperty.resolveWith((states) =>
          states.any({WidgetState.pressed, WidgetState.hovered}.contains)
              ? foreground.withValues(alpha: .08)
              : null),
    );
    final child = Row(mainAxisSize: MainAxisSize.min, children: [
      if (isLoading || leading != null) ...[
        if (isLoading)
          const SizedBox.square(
              dimension: AppSpacing.iconSmall,
              child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.onSurfaceVariant,
                  semanticsLabel: 'Đang xử lý'))
        else
          leading!,
        const SizedBox(width: AppSpacing.sm),
      ],
      Flexible(child: Text(label, textAlign: TextAlign.center)),
    ]);
    final callback = isLoading ? null : onPressed;
    return switch (variant) {
      AppButtonVariant.outlined => OutlinedButton(
          onPressed: callback,
          focusNode: focusNode,
          style: style,
          child: child),
      AppButtonVariant.text => TextButton(
          onPressed: callback,
          focusNode: focusNode,
          style: style,
          child: child),
      _ => FilledButton(
          onPressed: callback,
          focusNode: focusNode,
          style: style,
          child: child),
    };
  }
}

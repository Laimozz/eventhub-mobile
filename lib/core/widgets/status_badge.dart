import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/app_radius.dart';
import '../../app/theme/app_spacing.dart';
import '../../app/theme/app_text_styles.dart';

/// Features choose the label and tone; USED is not intrinsically an error.
enum StatusTone { neutral, success, info, warning, error }

class StatusBadge extends StatelessWidget {
  const StatusBadge(
      {super.key,
      required this.label,
      this.tone = StatusTone.neutral,
      this.icon});
  final String label;
  final StatusTone tone;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (tone) {
      StatusTone.neutral => (
          AppColors.surfaceContainerHighest,
          AppColors.onSurfaceVariant
        ),
      StatusTone.success => (
          AppColors.primaryFixed,
          AppColors.onPrimaryFixedVariant
        ),
      StatusTone.info => (
          AppColors.secondaryFixed,
          AppColors.onSecondaryFixedVariant
        ),
      StatusTone.warning => (
          AppColors.warningContainer,
          AppColors.onWarningContainer
        ),
      StatusTone.error => (
          AppColors.errorContainer,
          AppColors.onErrorContainer
        ),
    };
    return Semantics(
        label: label,
        excludeSemantics: true,
        child: DecoratedBox(
            decoration:
                ShapeDecoration(color: background, shape: AppRadius.pill),
            child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null) ...[
                    Icon(icon, color: foreground, size: AppSpacing.iconSmall),
                    const SizedBox(width: AppSpacing.xs)
                  ],
                  Flexible(
                      child: Text(label,
                          style: AppTextStyles.labelSm
                              .copyWith(color: foreground))),
                ]))));
  }
}

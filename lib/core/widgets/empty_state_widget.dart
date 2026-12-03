import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/app_spacing.dart';

/// Content only. The owning screen supplies scroll, SafeArea and keyboard layout.
class EmptyStateWidget extends StatelessWidget {
  const EmptyStateWidget(
      {super.key,
      required this.title,
      this.message,
      this.action,
      this.icon = Icons.inbox_outlined});
  final String title;
  final String? message;
  final Widget? action;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon,
              size: AppSpacing.heroIcon, color: AppColors.onSurfaceVariant),
          const SizedBox(height: AppSpacing.md),
          Text(title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge),
          if (message != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(message!, textAlign: TextAlign.center),
          ],
          if (action != null) ...[
            const SizedBox(height: AppSpacing.md),
            action!
          ],
        ]),
      );
}

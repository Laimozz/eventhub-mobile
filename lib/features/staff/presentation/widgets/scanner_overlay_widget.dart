import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_spacing.dart';

class ScannerOverlayWidget extends StatelessWidget {
  const ScannerOverlayWidget({super.key});
  @override
  Widget build(BuildContext context) => IgnorePointer(
      child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: DecoratedBox(
              decoration: BoxDecoration(
                  border:
                      Border.all(color: AppColors.primaryContainer, width: 3),
                  borderRadius: AppRadius.button))));
}

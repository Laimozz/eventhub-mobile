import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/widgets/loading_indicator.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
      body: SafeArea(
          child: Center(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.confirmation_number,
                        size: AppSpacing.heroIcon, color: AppColors.primary),
                    const SizedBox(height: AppSpacing.md),
                    Text('EventHub',
                        style: Theme.of(context).textTheme.headlineLarge),
                    const SizedBox(height: AppSpacing.lg),
                    const LoadingIndicator(label: 'Đang kiểm tra phiên'),
                  ])))));
}

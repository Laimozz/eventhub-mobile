import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_spacing.dart';

abstract final class AuthValidation {
  static String? email(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Vui lòng nhập email';
    if (text.length > 255 || !RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(text)) {
      return 'Email không hợp lệ';
    }
    return null; // Server remains authoritative for Jakarta @Email edge cases.
  }

  static String? password(String? value, {bool registration = false}) {
    final text = value ?? '';
    if (text.trim().isEmpty) return 'Vui lòng nhập mật khẩu';
    if (registration && text.length < 8) return 'Mật khẩu tối thiểu 8 ký tự';
    if (text.length > 72 || utf8.encode(text).length > 72) {
      return 'Mật khẩu tối đa 72 byte UTF-8';
    }
    return null;
  }

  static String? fullName(String? value) => (value?.trim().isEmpty ?? true)
      ? 'Vui lòng nhập họ tên'
      : value!.trim().length > 255
          ? 'Tối đa 255 ký tự'
          : null;
  static String? phone(String? value) =>
      (value?.trim().length ?? 0) > 20 ? 'Tối đa 20 ký tự' : null;
}

/// Shared AUTH-01/02 page structure, with scroll/keyboard and system-inset support.
class AuthPage extends StatelessWidget {
  const AuthPage(
      {super.key,
      required this.title,
      required this.subtitle,
      required this.children,
      this.onBack,
      this.registration = false});
  final bool registration;
  final String title, subtitle;
  final List<Widget> children;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => Scaffold(
      body: SafeArea(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Center(
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (registration)
                              Row(children: [
                                IconButton(
                                    onPressed: onBack,
                                    tooltip: 'Quay lại',
                                    icon: const Icon(Icons.arrow_back)),
                                const Expanded(
                                    child: Text('EventHub VN',
                                        textAlign: TextAlign.center)),
                                const SizedBox(width: AppSpacing.touchTarget),
                              ]),
                            const SizedBox(height: AppSpacing.lg),
                            if (!registration)
                              const CircleAvatar(
                                  radius: AppSpacing.xl,
                                  backgroundColor: AppColors.primaryContainer,
                                  child: Icon(Icons.confirmation_number,
                                      size: AppSpacing.heroIcon,
                                      color: AppColors.onPrimaryContainer)),
                            const SizedBox(height: AppSpacing.md),
                            Text(title,
                                textAlign: registration
                                    ? TextAlign.start
                                    : TextAlign.center,
                                style:
                                    Theme.of(context).textTheme.headlineLarge),
                            const SizedBox(height: AppSpacing.sm),
                            Text(subtitle,
                                textAlign: registration
                                    ? TextAlign.start
                                    : TextAlign.center,
                                style: Theme.of(context).textTheme.bodyMedium),
                            const SizedBox(height: AppSpacing.lg),
                            ...children,
                            const SizedBox(height: AppSpacing.lg),
                          ]))))));
}

class AuthFormCard extends StatelessWidget {
  const AuthFormCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
      decoration: const BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: AppRadius.card),
      child:
          Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: child));
}

class AuthFeedback extends StatelessWidget {
  const AuthFeedback(this.message, {super.key, this.success = false});
  final String? message;
  final bool success;
  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox.shrink()
      : Semantics(
          liveRegion: true,
          child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Text(message!,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: success ? AppColors.primary : AppColors.error))));
}

import 'package:flutter/material.dart';
import 'app_button.dart';
import 'empty_state_widget.dart';

class ErrorStateWidget extends StatelessWidget {
  const ErrorStateWidget(
      {super.key,
      required this.message,
      this.onRetry,
      this.title = 'Không thể tải dữ liệu',
      this.retryLabel = 'Thử lại'});
  final String message;
  final String title;
  final String retryLabel;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Semantics(
      liveRegion: true,
      child: EmptyStateWidget(
          title: title,
          message: message,
          icon: Icons.error_outline,
          action: onRetry == null
              ? null
              : AppButton(label: retryLabel, onPressed: onRetry)));
}

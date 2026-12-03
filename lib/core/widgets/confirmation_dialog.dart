import 'package:flutter/material.dart';
import 'app_button.dart';

/// The owner manages async state and closing. Open with barrierDismissible:false
/// so a later busy state cannot be dismissed by tapping outside the dialog.
class ConfirmationDialog extends StatelessWidget {
  const ConfirmationDialog(
      {super.key,
      required this.title,
      required this.message,
      required this.confirmLabel,
      required this.onConfirm,
      required this.onCancel,
      this.cancelLabel = 'Hủy',
      this.busy = false,
      this.destructive = false});
  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final VoidCallback? onConfirm;
  final VoidCallback? onCancel;
  final bool busy;
  final bool destructive;
  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Text(message),
          actions: [
            AppButton(
                label: cancelLabel,
                onPressed: busy ? null : onCancel,
                variant: AppButtonVariant.text),
            AppButton(
                label: confirmLabel,
                onPressed: onConfirm,
                isLoading: busy,
                variant: destructive
                    ? AppButtonVariant.destructive
                    : AppButtonVariant.primary),
          ]));
}

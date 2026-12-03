import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/utils/date_time_formatter.dart';
import '../controllers/qr_scan_controller.dart';

/// Reusable result body; inline in the scanner so back/permission/lifecycle never
/// leave an orphaned modal on a different account or event route.
class CheckInResultModal extends StatelessWidget {
  const CheckInResultModal({super.key, required this.state});
  final QrScanState state;
  @override
  Widget build(BuildContext context) {
    final success = state.phase == ScanPhase.success;
    final unknown = state.phase == ScanPhase.unknown;
    final result = state.result;
    return Card(
        color: success
            ? AppColors.primaryContainer
            : unknown
                ? AppColors.warningContainer
                : AppColors.errorContainer,
        child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                      success
                          ? Icons.check_circle
                          : unknown
                              ? Icons.help_outline
                              : Icons.error_outline,
                      size: 48),
                  Text(
                      success
                          ? 'Check-in thành công'
                          : unknown
                              ? 'Chưa rõ kết quả'
                              : 'Không xác nhận check-in',
                      style: AppTextStyles.headlineSm),
                  Text(state.message),
                  if (state.code != null) Text('Mã vé: ${state.code}'),
                  if (result != null) ...[
                    Text('Vé #${result.ticketId}'),
                    Text(result.attendeeName),
                    Text(result.ticketType),
                    Text('${formatGmt7(result.checkedInAt)} (GMT+7)')
                  ],
                ])));
  }
}

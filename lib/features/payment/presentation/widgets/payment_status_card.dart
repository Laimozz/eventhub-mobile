import 'package:flutter/material.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/widgets/status_badge.dart';
import '../controllers/payment_polling_controller.dart';

class PaymentStatusCard extends StatelessWidget {
  const PaymentStatusCard({super.key, required this.phase, required this.id});
  final PaymentResultPhase phase;
  final int id;
  @override
  Widget build(BuildContext context) {
    final (title, message, tone, icon) = switch (phase) {
      PaymentResultPhase.paid => (
          'Đặt vé thành công!',
          'Máy chủ xác nhận đơn hàng đã thanh toán.',
          StatusTone.success,
          Icons.check_circle
        ),
      PaymentResultPhase.failed => (
          'Giao dịch chưa thành công',
          'Máy chủ ghi nhận lần thanh toán này thất bại. Kiểm tra lại đơn trước khi tiếp tục.',
          StatusTone.error,
          Icons.error_outline
        ),
      PaymentResultPhase.expired => (
          'Đơn hàng đã hết hạn',
          'Trạng thái do máy chủ xác nhận. Bạn có thể kiểm tra lại nếu giao dịch được ghi nhận muộn.',
          StatusTone.warning,
          Icons.timer_off_outlined
        ),
      PaymentResultPhase.cancelled => (
          'Đơn hàng đã hủy',
          'Máy chủ ghi nhận đơn đã hủy. Đóng cửa sổ thanh toán không tự hủy giao dịch.',
          StatusTone.neutral,
          Icons.cancel_outlined
        ),
      PaymentResultPhase.review => (
          'Thanh toán cần đối soát',
          'Giao dịch cần được xác minh thêm. Giữ mã đơn để trao đổi với ban tổ chức. Ứng dụng không xử lý hoàn tiền trực tuyến.',
          StatusTone.warning,
          Icons.fact_check_outlined
        ),
      PaymentResultPhase.confirming => (
          'Đang chờ xác nhận thanh toán',
          'Máy chủ đang chờ xác nhận từ cổng thanh toán. Chưa thể kết luận thành công.',
          StatusTone.info,
          Icons.hourglass_top
        ),
      PaymentResultPhase.pending => (
          'Thanh toán đang xử lý',
          'Đang kiểm tra trạng thái đơn hàng với máy chủ.',
          StatusTone.info,
          Icons.schedule
        ),
      PaymentResultPhase.verificationError => (
          'Chưa xác minh được phản hồi',
          'Phản hồi chưa được chấp nhận. Không thể kết luận thanh toán thành công. Thử xác minh lại hoặc kiểm tra đơn độc lập.',
          StatusTone.error,
          Icons.shield_outlined
        ),
      PaymentResultPhase.networkError => (
          'Kết nối bị gián đoạn',
          'Chưa xác nhận kết quả thanh toán. Kiểm tra lại khi có kết nối; không gửi lại yêu cầu thanh toán.',
          StatusTone.warning,
          Icons.wifi_off
        ),
      PaymentResultPhase.signedOut => (
          'Phiên đã thay đổi',
          'Đăng nhập để kiểm tra lại đơn hàng.',
          StatusTone.neutral,
          Icons.lock_outline
        ),
      PaymentResultPhase.unknown => (
          'Thanh toán chưa được xác nhận',
          'Chưa có kết luận cuối cùng. Bạn có thể kiểm tra lại sau ít phút. Đây không phải thông báo thanh toán thất bại.',
          StatusTone.warning,
          Icons.help_outline
        ),
      _ => (
          'Đang xác minh thanh toán',
          'Kết quả được xác nhận bởi máy chủ.',
          StatusTone.info,
          Icons.sync
        ),
    };
    return Semantics(
        liveRegion: true,
        child: Column(children: [
          CircleAvatar(
              radius: AppSpacing.xl,
              backgroundColor: phase == PaymentResultPhase.paid
                  ? AppColors.primaryContainer
                  : AppColors.surfaceContainer,
              child: Icon(icon,
                  size: AppSpacing.heroIcon,
                  color: phase == PaymentResultPhase.paid
                      ? AppColors.onPrimaryContainer
                      : AppColors.onSurfaceVariant)),
          const SizedBox(height: AppSpacing.md),
          StatusBadge(label: title, tone: tone),
          const SizedBox(height: AppSpacing.sm),
          Text(title,
              style: AppTextStyles.headlineLg, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.sm),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.md),
          if (id > 0)
            SelectableText('Mã đơn: #$id', style: AppTextStyles.labelLg),
        ]));
  }
}

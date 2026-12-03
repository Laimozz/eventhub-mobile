import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../controllers/vnpay_payment_controller.dart';

/// Explicit restart recovery; no automatic POST or signed URL restoration.
class PaymentRecoveryAction extends ConsumerWidget {
  const PaymentRecoveryAction({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (!auth.isAuthenticated || auth.user?.role != UserRole.customer) {
      return const SizedBox.shrink();
    }
    return IconButton(
        tooltip: 'Kiểm tra thanh toán bị gián đoạn',
        icon: const Icon(Icons.history),
        onPressed: () async {
          try {
            final saved = await ref.read(paymentAttemptStoreProvider).read();
            if (!context.mounted || ref.read(authControllerProvider) != auth) {
              return;
            }
            if (saved != null && saved['userId'] == auth.user!.id) {
              await context.pushNamed(AppRoute.paymentResult.name,
                  queryParameters: {'bookingId': '${saved['bookingId']}'});
            } else {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text(
                      'Không có thanh toán đang lưu. Bạn vẫn có thể kiểm tra từ đơn hàng.')));
            }
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text(
                      'Không thể đọc thông tin khôi phục. Vui lòng thử lại.')));
            }
          }
        });
  }
}

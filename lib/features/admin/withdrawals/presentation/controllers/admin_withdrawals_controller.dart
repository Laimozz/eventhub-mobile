import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../core/errors/exceptions.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/admin_withdrawals_repository_impl.dart';
import '../../domain/models/admin_withdrawal.dart';

final adminWithdrawalsQueryProvider =
    StateProvider.autoDispose<(int, String?)>((ref) {
  ref.watch(authControllerProvider
      .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
  return (0, null);
});
final adminWithdrawalsForegroundProvider =
    StateProvider.autoDispose<bool>((_) => true);
bool withdrawalsAllowed(Ref ref) {
  final auth = ref.read(authControllerProvider);
  return auth.isAuthenticated &&
      auth.user?.role == UserRole.admin &&
      ref.read(apiClientProvider).session?.blocked != true;
}

Future<T?> withdrawalRead<T>(Ref ref, Future<T> Function() fetch) async {
  final auth = ref.watch(authControllerProvider
      .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
  ref.watch(sessionInvalidatedEventProvider);
  ref.watch(sessionExpiredEventProvider);
  ref.watch(sessionRecoveryEventProvider);
  final foreground = ref.watch(adminWithdrawalsForegroundProvider);
  if (!withdrawalsAllowed(ref) || !foreground) return null;
  final epoch = ref.read(apiClientProvider).session?.epoch;
  var disposed = false;
  ref.onDispose(() => disposed = true);
  final result = await fetch();
  if (disposed ||
      !withdrawalsAllowed(ref) ||
      ref.read(authControllerProvider).user?.id != auth.$2 ||
      ref.read(apiClientProvider).session?.epoch != epoch) {
    throw const SessionChangedException();
  }
  return result;
}

final adminWithdrawalsProvider =
    FutureProvider.autoDispose<AdminWithdrawalPage?>((ref) {
  final query = ref.watch(adminWithdrawalsQueryProvider);
  return withdrawalRead(
      ref,
      () => ref
          .read(adminWithdrawalsRepositoryProvider)
          .list(query.$1, query.$2));
});

String withdrawalError(Object e) {
  if (e is ServerException) {
    return switch (e.status) {
      400 => 'Thông tin không hợp lệ. Kiểm tra trạng thái và trường nhập.',
      401 => 'Phiên chưa được xác thực. Vui lòng đăng nhập lại.',
      403 => 'Bạn không có quyền xử lý yêu cầu rút tiền.',
      404 => 'Không tìm thấy yêu cầu rút tiền. Chưa xác định kết quả.',
      409 => switch (e.code) {
          'WITHDRAWAL_NOT_PENDING' =>
            'Yêu cầu không còn chờ duyệt. Cần đối chiếu trạng thái.',
          'INSUFFICIENT_RESERVED_BALANCE' =>
            'Số dư chờ rút không đủ. Cần đối soát ví.',
          'PAYOUT_REQUIRES_RECONCILIATION' =>
            'Đã có giao dịch chi trả. Cần đối soát.',
          'TRANSACTION_CODE_IN_USE' =>
            'Mã giao dịch đã được sử dụng. Cần đối soát.',
          _ => 'Dữ liệu xung đột. Cần đối soát trước thao tác mới.',
        },
      _ => 'Không xác định được kết quả. Chỉ tải lại để đối chiếu.',
    };
  }
  return 'Không tải được dữ liệu hoặc chưa xác định được kết quả. Vui lòng tải lại để đối chiếu.';
}

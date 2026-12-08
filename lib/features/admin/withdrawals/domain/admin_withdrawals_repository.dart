import 'models/admin_withdrawal.dart';

abstract interface class AdminWithdrawalsRepository {
  Future<AdminWithdrawalPage> list(int page, String? status);
  Future<AdminWithdrawal> detail(int id);
  Future<AdminWithdrawal> decide(int id,
      {required bool approve, required String value});
}

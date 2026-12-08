import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../domain/admin_withdrawals_repository.dart';
import '../domain/models/admin_withdrawal.dart';
import 'admin_withdrawals_api_service.dart';

final adminWithdrawalsRepositoryProvider = Provider<AdminWithdrawalsRepository>(
    (ref) => AdminWithdrawalsRepositoryImpl(
        AdminWithdrawalsApiService(ref.watch(apiClientProvider))));

class AdminWithdrawalsRepositoryImpl implements AdminWithdrawalsRepository {
  const AdminWithdrawalsRepositoryImpl(this.api);
  final AdminWithdrawalsApiService api;
  Map<String, dynamic> _body(Response<Object?> r) {
    if (r.statusCode != 200 || r.data is! Map<String, dynamic>) {
      throw const FormatException('Unconfirmed withdrawal response');
    }
    return r.data! as Map<String, dynamic>;
  }

  @override
  Future<AdminWithdrawalPage> list(int page, String? status) async {
    if (page < 0 || status != null && !withdrawalStatuses.contains(status)) {
      throw const FormatException('Invalid withdrawal query');
    }
    final result =
        AdminWithdrawalPage.fromJson(_body(await api.list(page, status)));
    if (result.page != page ||
        status != null && result.items.any((v) => v.status != status)) {
      throw const FormatException('Mismatched withdrawal page');
    }
    return result;
  }

  @override
  Future<AdminWithdrawal> detail(int id) async {
    withdrawalId(id);
    final result = AdminWithdrawal.fromJson(_body(await api.detail(id)));
    if (result.id != id) throw const FormatException('Mismatched withdrawal');
    return result;
  }

  @override
  Future<AdminWithdrawal> decide(int id,
      {required bool approve, required String value}) async {
    withdrawalId(id);
    if (withdrawalFieldError(value) != null) {
      throw const FormatException('Invalid decision');
    }
    final result = AdminWithdrawal.fromJson(
        _body(await api.decide(id, approve, value.trim())));
    if (result.id != id ||
        result.status != (approve ? 'APPROVED' : 'REJECTED') ||
        (approve
            ? !result.recordedTransfer || result.transactionCode != value.trim()
            : result.rejectReason != value.trim())) {
      throw const FormatException('Mismatched withdrawal receipt');
    }
    return result;
  }
}

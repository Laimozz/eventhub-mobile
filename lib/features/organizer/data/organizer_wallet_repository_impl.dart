import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../domain/models/organizer_wallet.dart';
import '../domain/models/withdrawal_request.dart';
import '../domain/models/withdrawal_operation.dart';
import '../domain/repositories/organizer_wallet_repository.dart';
export '../domain/repositories/organizer_wallet_repository.dart';

final organizerWalletRepositoryProvider = Provider<OrganizerWalletRepository>(
    (ref) => OrganizerWalletRepositoryImpl(ref.watch(apiClientProvider)));

class OrganizerWalletRepositoryImpl implements OrganizerWalletRepository {
  const OrganizerWalletRepositoryImpl(this.client);
  final ApiClient client;
  @override
  Future<OrganizerWallet> wallet({CancelToken? cancelToken}) async {
    final r = await client.request<Object?>('/api/organizer/wallet',
        cancelToken: cancelToken);
    if (r.statusCode != 200) {
      throw const FormatException('Invalid wallet response');
    }
    return OrganizerWallet.fromJson(r.data);
  }

  @override
  Future<List<WithdrawalRequest>> history({CancelToken? cancelToken}) async {
    final r = await client.request<Object?>('/api/organizer/withdrawals',
        cancelToken: cancelToken);
    if (r.statusCode != 200 || r.data is! List) {
      throw const FormatException('Invalid withdrawal history');
    }
    // API returns a complete ordered list, not a page. Preserve server order.
    final map = {
      for (final item in (r.data! as List).map(WithdrawalRequest.fromJson))
        item.id: item
    };
    return List.unmodifiable(map.values);
  }

  @override
  Future<WithdrawalRequest> submit(WithdrawalDraft draft,
      {required String idempotencyKey, CancelToken? cancelToken}) async {
    if (!withdrawalKeyPattern.hasMatch(idempotencyKey)) {
      throw const FormatException('Invalid operation key');
    }
    final r = await client.request<Object?>('/api/organizer/withdrawals',
        method: 'POST',
        headers: {'Idempotency-Key': idempotencyKey},
        data: draft.toJson(),
        cancelToken: cancelToken,
        retryOnUnauthorized: false);
    if (r.statusCode != 201) {
      throw const FormatException('Unconfirmed withdrawal');
    }
    final item = WithdrawalRequest.fromJson(r.data);
    if (item.availableBalanceAfter == null ||
        item.amount != draft.amount ||
        item.bankName != stripWithdrawalField(draft.bankName) ||
        item.accountNumber != stripWithdrawalField(draft.accountNumber)) {
      throw const FormatException('Mismatched withdrawal response');
    }
    return item;
  }

  @override
  Future<WithdrawalOperationResult> operation(String key,
      {CancelToken? cancelToken}) async {
    if (!withdrawalKeyPattern.hasMatch(key)) {
      throw const FormatException('Invalid operation key');
    }
    final r = await client.request<Object?>(
        '/api/organizer/withdrawals/operations/$key',
        cancelToken: cancelToken);
    if (r.statusCode != 200) {
      throw const FormatException('Unconfirmed operation');
    }
    return WithdrawalOperationResult.fromJson(r.data, key);
  }
}

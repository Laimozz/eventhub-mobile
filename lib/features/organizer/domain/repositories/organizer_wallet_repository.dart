import 'package:dio/dio.dart';
import '../models/organizer_wallet.dart';
import '../models/withdrawal_request.dart';
import '../models/withdrawal_operation.dart';

abstract interface class OrganizerWalletRepository {
  Future<OrganizerWallet> wallet({CancelToken? cancelToken});
  Future<List<WithdrawalRequest>> history({CancelToken? cancelToken});
  Future<WithdrawalRequest> submit(WithdrawalDraft draft,
      {required String idempotencyKey, CancelToken? cancelToken});
  Future<WithdrawalOperationResult> operation(String key,
      {CancelToken? cancelToken});
}

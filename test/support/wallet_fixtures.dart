import 'package:dio/dio.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/storage/cookie_storage.dart';
import 'package:eventhub_mobile/features/organizer/data/withdrawal_operation_store.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/withdrawal_operation.dart';
export 'package:eventhub_mobile/features/organizer/data/withdrawal_operation_store.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/organizer_wallet.dart';
import 'package:eventhub_mobile/features/organizer/domain/models/withdrawal_request.dart';
import 'package:eventhub_mobile/features/organizer/domain/repositories/organizer_wallet_repository.dart';

class WalletMemoryStorage implements SecureCookieBackend {
  final values = <String, String>{};
  Future<void> Function(String, String)? onWrite;
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    await onWrite?.call(key, value);
    values[key] = value;
  }
}

WithdrawalOperationStore testWithdrawalStore() => WithdrawalOperationStore(
    WalletMemoryStorage(), 'http://localhost:8080', 'test');

Map<String, dynamic> walletJson(
        {String available = '1000000.25', bool empty = false}) =>
    {
      'pendingBalance': JsonNumber('125000.25'),
      'availableBalance': JsonNumber(available),
      'withdrawalPendingBalance': JsonNumber('50000.00'),
      'totalWithdrawn': JsonNumber('9007199254740993.25'),
      'eventRevenues': empty
          ? []
          : [
              {
                'eventId': 2,
                'eventName': 'Sự kiện QA',
                'revenue': JsonNumber('125000.25'),
                'soldTickets': 1,
                'totalTickets': 10
              }
            ]
    };
Map<String, dynamic> withdrawalJson(
        {int id = 1,
        String status = 'PENDING',
        String amount = '125000.25',
        String? after}) =>
    {
      'id': id,
      'amount': JsonNumber(amount),
      'bankName': 'QA Bank',
      'accountNumber': '1234567890',
      'status': status,
      'requestedAt': '2026-11-29T03:00:00',
      'availableBalanceAfter': after == null ? null : JsonNumber(after),
      'processedAt': null,
      'rejectReason': null,
      'transactionCode': null,
      'canCancel': status == 'PENDING'
    };

class FakeWallet implements OrganizerWalletRepository {
  OrganizerWallet value = OrganizerWallet.fromJson(walletJson());
  List<WithdrawalRequest> items = [
    WithdrawalRequest.fromJson(withdrawalJson())
  ];
  Future<OrganizerWallet> Function()? fetch;
  Future<List<WithdrawalRequest>> Function()? list;
  Future<WithdrawalRequest> Function(WithdrawalDraft)? create;
  int gets = 0, lists = 0, posts = 0;
  WithdrawalDraft? last;
  String? lastKey;
  int lookups = 0;
  Future<WithdrawalOperationResult> Function(String)? lookup;
  @override
  Future<WithdrawalOperationResult> operation(String key,
      {CancelToken? cancelToken}) async {
    lookups++;
    if (lookup != null) return lookup!(key);
    throw ServerException(
        status: 404,
        message: 'not found',
        code: 'WITHDRAWAL_OPERATION_NOT_FOUND');
  }

  @override
  Future<OrganizerWallet> wallet({CancelToken? cancelToken}) async {
    gets++;
    return fetch == null ? value : await fetch!();
  }

  @override
  Future<List<WithdrawalRequest>> history({CancelToken? cancelToken}) async {
    lists++;
    return list == null ? items : await list!();
  }

  @override
  Future<WithdrawalRequest> submit(WithdrawalDraft draft,
      {required String idempotencyKey, CancelToken? cancelToken}) async {
    posts++;
    lastKey = idempotencyKey;
    last = draft;
    return create == null
        ? WithdrawalRequest.fromJson(withdrawalJson(
            amount: draft.amount.toDecimalString(), after: '875000.00'))
        : await create!(draft);
  }
}

import '../../../../core/network/lossless_money_json.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/date_time_formatter.dart';
import 'withdrawal_operation.dart' show stripWithdrawalField;

class WithdrawalRequest {
  const WithdrawalRequest(
      {required this.id,
      required this.amount,
      required this.bankName,
      required this.accountNumber,
      required this.status,
      required this.requestedAt,
      this.availableBalanceAfter,
      this.processedAt,
      this.rejectReason,
      this.transactionCode,
      this.canCancel = false});
  final int id;
  final Money amount;
  final Money? availableBalanceAfter;
  final String bankName, accountNumber, status;
  final String? rejectReason, transactionCode;
  final DateTime requestedAt;
  final DateTime? processedAt;
  final bool canCancel;
  String get maskedAccount => maskAccount(accountNumber);
  String get statusLabel => withdrawalStatusLabel(status);
  factory WithdrawalRequest.fromJson(Object? value) {
    final j = value! as Map<String, dynamic>;
    final id = j['id'] as int;
    if (id <= 0) throw const FormatException('Invalid withdrawal ID');
    return WithdrawalRequest(
        id: id,
        amount: moneyFromJson(j['amount']),
        bankName: j['bankName'] as String,
        accountNumber: j['accountNumber'] as String,
        status: j['status'] as String,
        requestedAt: parseBackendUtc(j['requestedAt'] as String),
        availableBalanceAfter: j['availableBalanceAfter'] == null
            ? null
            : moneyFromJson(j['availableBalanceAfter']),
        processedAt: j['processedAt'] == null
            ? null
            : parseBackendUtc(j['processedAt'] as String),
        rejectReason: j['rejectReason'] as String?,
        transactionCode: j['transactionCode'] as String?,
        canCancel: j['canCancel'] as bool? ?? false);
  }
}

String maskAccount(String value) =>
    value.length <= 4 ? '••••' : '••••${value.substring(value.length - 4)}';
String withdrawalStatusLabel(String value) => switch (value) {
      'PENDING' => 'Chờ duyệt',
      'APPROVED' => 'Đã duyệt',
      'COMPLETED' => 'Hoàn thành',
      'REJECTED' => 'Bị từ chối',
      'CANCELLED' => 'Đã hủy',
      _ => 'Trạng thái chưa hỗ trợ'
    };

class WithdrawalDraft {
  const WithdrawalDraft(this.amount, this.bankName, this.accountNumber);
  final Money amount;
  final String bankName, accountNumber;
  Map<String, Object> toJson() => {
        'amount': amount,
        'bankName': stripWithdrawalField(bankName),
        'accountNumber': stripWithdrawalField(accountNumber)
      };
  static Money? parseAmount(String input) {
    final value = input.trim();
    if (!RegExp(r'^(0|[1-9]\d*)(?:[.,]\d{1,2})?$').hasMatch(value)) return null;
    try {
      return Money.parse(value.replaceAll(',', '.'));
    } on FormatException {
      return null;
    }
  }

  Map<String, String> validate(Money available) => {
        if (amount.minorUnits <= BigInt.zero)
          'amount': 'Số tiền phải lớn hơn 0'
        else if (amount.compareTo(available) > 0)
          'amount': 'Số tiền rút không được vượt quá số dư khả dụng',
        if (bankName.trim().isEmpty || bankName.trim().length > 255)
          'bankName': 'Tên ngân hàng bắt buộc, tối đa 255 ký tự',
        if (accountNumber.trim().isEmpty || accountNumber.trim().length > 50)
          'accountNumber': 'Số tài khoản bắt buộc, tối đa 50 ký tự',
      };
}

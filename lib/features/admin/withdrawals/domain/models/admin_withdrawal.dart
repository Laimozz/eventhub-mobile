import '../../../../../core/network/lossless_money_json.dart';
import '../../../../../core/utils/money.dart';
import '../../../../../core/utils/date_time_formatter.dart';

const withdrawalStatuses = ['PENDING', 'APPROVED', 'REJECTED', 'CANCELLED'];
String withdrawalStatusLabel(String status) => switch (status) {
      'PENDING' => 'Chờ duyệt',
      'APPROVED' => 'Đã duyệt',
      'REJECTED' => 'Đã từ chối',
      'CANCELLED' => 'Đã hủy',
      _ => 'Trạng thái chưa hỗ trợ',
    };
int withdrawalId(Object? value) {
  if (value is! int || value < 1 || value > 2147483647) {
    throw const FormatException('Invalid withdrawal identifier');
  }
  return value;
}

String? withdrawalFieldError(String value) => value.trim().isEmpty
    ? 'Vui lòng nhập trường này.'
    : value.trim().length > 255
        ? 'Tối đa 255 ký tự.'
        : null;

class AdminPayout {
  AdminPayout.fromJson(Map<String, dynamic> j)
      : id = withdrawalId(j['id']),
        amount = moneyFromJson(j['amount']),
        status = j['status'] as String,
        transactionCode = j['transactionCode'] as String?,
        failureReason = j['failureReason'] as String?,
        initiatedAt = parseBackendUtc(j['initiatedAt'] as String),
        completedAt = j['completedAt'] == null
            ? null
            : parseBackendUtc(j['completedAt'] as String);
  final int id;
  final Money amount;
  final String status;
  final String? transactionCode, failureReason;
  final DateTime initiatedAt;
  final DateTime? completedAt;
}

class AdminWithdrawal {
  AdminWithdrawal.fromJson(Map<String, dynamic> j)
      : id = withdrawalId(j['id']),
        organizerId = withdrawalId((j['organizer'] as Map)['id']),
        organizerName = (j['organizer'] as Map)['fullName'] as String,
        organizerEmail = (j['organizer'] as Map)['email'] as String,
        amount = moneyFromJson(j['amount']),
        bankName = j['bankName'] as String,
        accountNumber = j['accountNumber'] as String?,
        status = j['status'] as String,
        requestedAt = parseBackendUtc(j['requestedAt'] as String),
        processedBy =
            j['processedBy'] == null ? null : withdrawalId(j['processedBy']),
        processedAt = j['processedAt'] == null
            ? null
            : parseBackendUtc(j['processedAt'] as String),
        rejectReason = j['rejectReason'] as String?,
        transactionCode = j['transactionCode'] as String?,
        payouts = List.unmodifiable((j['payouts'] as List)
            .map((p) => AdminPayout.fromJson(p as Map<String, dynamic>)));
  final int id, organizerId;
  final String organizerName, organizerEmail, bankName, status;
  final Money amount;
  final String? accountNumber, rejectReason, transactionCode;
  final int? processedBy;
  final DateTime requestedAt;
  final DateTime? processedAt;
  final List<AdminPayout> payouts;
  bool get pending => status == 'PENDING';
  bool get terminal => ['APPROVED', 'REJECTED', 'CANCELLED'].contains(status);
  bool get recordedTransfer =>
      status == 'APPROVED' &&
      transactionCode != null &&
      payouts.any((p) =>
          p.status == 'COMPLETED' &&
          p.amount == amount &&
          p.transactionCode == transactionCode &&
          p.completedAt != null);
}

class AdminWithdrawalPage {
  AdminWithdrawalPage.fromJson(Map<String, dynamic> j)
      : page = j['page'] as int,
        pageSize = j['pageSize'] as int,
        totalPages = j['totalPages'] as int,
        items = List.unmodifiable((j['items'] as List)
            .map((v) => AdminWithdrawal.fromJson(v as Map<String, dynamic>))) {
    if (page < 0 ||
        pageSize != 20 ||
        totalPages < 0 ||
        items.length > pageSize ||
        items.any((i) => i.accountNumber != null || i.payouts.isNotEmpty)) {
      throw const FormatException('Invalid withdrawal page');
    }
  }
  final int page, pageSize, totalPages;
  final List<AdminWithdrawal> items;
}

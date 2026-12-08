import 'package:eventhub_mobile/features/admin/withdrawals/domain/admin_withdrawals_repository.dart';
import 'package:eventhub_mobile/features/admin/withdrawals/domain/models/admin_withdrawal.dart';

Map<String, dynamic> adminWithdrawalJson(
        {int id = 8,
        String status = 'PENDING',
        bool detail = true,
        String value = 'QA-TRANSFER',
        int owner = 1}) =>
    {
      'id': id,
      'organizer': {
        'id': 20,
        'fullName': 'QA Organizer',
        'email': 'organizer@example.test'
      },
      'amount': 1500000,
      'bankName': 'QA Demo Bank',
      'accountNumber': detail ? '001234567890' : null,
      'status': status,
      'requestedAt': '2026-12-06T20:15:00',
      'processedBy': status == 'PENDING' ? null : owner,
      'processedAt': status == 'PENDING' ? null : '2026-12-07T00:30:00',
      'rejectReason': status == 'REJECTED' ? value : null,
      'transactionCode': status == 'APPROVED' ? value : null,
      'payouts': detail && status == 'APPROVED'
          ? [
              {
                'id': 90,
                'amount': 1500000,
                'status': 'COMPLETED',
                'transactionCode': value,
                'failureReason': null,
                'initiatedAt': '2026-12-07T00:30:00',
                'completedAt': '2026-12-07T00:30:00',
              }
            ]
          : <dynamic>[],
    };
AdminWithdrawal withdrawalFixture(
        {int id = 8,
        String status = 'PENDING',
        String value = 'QA-TRANSFER',
        int owner = 1}) =>
    AdminWithdrawal.fromJson(adminWithdrawalJson(
        id: id, status: status, value: value, owner: owner));
Map<String, dynamic> withdrawalPageJson(
        {int page = 0, String status = 'PENDING', bool empty = false}) =>
    {
      'page': page,
      'pageSize': 20,
      'totalPages': empty ? 0 : 2,
      'totalElements': empty ? 0 : 21,
      'items': empty
          ? <dynamic>[]
          : [adminWithdrawalJson(id: 8 + page, status: status, detail: false)],
    };

class FakeAdminWithdrawals implements AdminWithdrawalsRepository {
  final lists = <(int, String?)>[],
      details = <int>[],
      writes = <(int, bool, String)>[];
  Future<AdminWithdrawalPage> Function(int, String?)? onList;
  Future<AdminWithdrawal> Function(int)? onDetail;
  Future<AdminWithdrawal> Function(int, bool, String)? onDecide;
  @override
  Future<AdminWithdrawalPage> list(int page, String? status) async {
    lists.add((page, status));
    return onList != null
        ? onList!(page, status)
        : AdminWithdrawalPage.fromJson(
            withdrawalPageJson(page: page, status: status ?? 'PENDING'));
  }

  @override
  Future<AdminWithdrawal> detail(int id) async {
    details.add(id);
    return onDetail != null ? onDetail!(id) : withdrawalFixture(id: id);
  }

  @override
  Future<AdminWithdrawal> decide(int id,
      {required bool approve, required String value}) async {
    writes.add((id, approve, value));
    return onDecide != null
        ? onDecide!(id, approve, value)
        : withdrawalFixture(
            id: id, status: approve ? 'APPROVED' : 'REJECTED', value: value);
  }
}

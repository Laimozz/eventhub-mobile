import 'dart:convert';
import 'dart:typed_data';
import '../../../../core/utils/money.dart';
import 'withdrawal_request.dart';

// Java String.strip/Character.isWhitespace; unlike Dart trim, NBSP is retained.
String stripWithdrawalField(String value) => value.replaceAll(
    RegExp(
        r'^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$'),
    '');

List<int> withdrawalCanonicalBytes(WithdrawalDraft draft) {
  final out = BytesBuilder();
  for (final field in [
    'withdrawal:v1',
    draft.amount.toDecimalString(),
    stripWithdrawalField(draft.bankName),
    stripWithdrawalField(draft.accountNumber)
  ]) {
    final bytes = utf8.encode(field);
    out.add((ByteData(4)..setUint32(0, bytes.length)).buffer.asUint8List());
    out.add(bytes);
  }
  return out.takeBytes();
}

final withdrawalKeyPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

enum WithdrawalOperationState { submitting, unknown, succeeded, rejected }

class WithdrawalOperation {
  WithdrawalOperation(Map<String, dynamic> value)
      : data = Map.unmodifiable({
          ...value,
          if (value['receipt'] != null)
            'receipt': Map<String, dynamic>.unmodifiable(
                value['receipt'] as Map<String, dynamic>)
        });
  final Map<String, dynamic> data;
  int get owner => data['owner'] as int;
  String get key => data['key'] as String;
  int get revision => data['revision'] as int;
  WithdrawalOperationState get state =>
      WithdrawalOperationState.values.byName(data['state'] as String);
  bool get terminal =>
      state == WithdrawalOperationState.succeeded ||
      state == WithdrawalOperationState.rejected;
  Money get amount =>
      Money.fromMinorUnits(BigInt.parse(data['minorUnits'] as String));
  String get bankName => data['bankName'] as String;
  WithdrawalRequest? get receipt {
    final r = data['receipt'];
    if (r == null) return null;
    return WithdrawalRequest(
        id: r['id'] as int,
        amount: amount,
        bankName: bankName,
        accountNumber: data['maskedAccount'] as String,
        status: r['status'] as String,
        requestedAt: DateTime.parse(r['requestedAt'] as String),
        availableBalanceAfter:
            Money.fromMinorUnits(BigInt.parse(r['balanceAfter'] as String)));
  }
}

class WithdrawalOperationResult {
  const WithdrawalOperationResult(this.key, this.receipt, this.errorCode);
  final String key;
  final WithdrawalRequest? receipt;
  final String? errorCode;
  factory WithdrawalOperationResult.fromJson(
      Object? value, String expectedKey) {
    final j = value! as Map<String, dynamic>;
    if (j['idempotencyKey'] != expectedKey ||
        !withdrawalKeyPattern.hasMatch(expectedKey)) {
      throw const FormatException('Mismatched operation');
    }
    if (j['state'] == 'SUCCEEDED' && j['responseStatus'] == 201) {
      final receipt = WithdrawalRequest.fromJson(j['responseBody']);
      if (receipt.availableBalanceAfter == null) {
        throw const FormatException('Missing receipt balance');
      }
      return WithdrawalOperationResult(expectedKey, receipt, null);
    }
    final body = j['responseBody'];
    if (j['state'] == 'REJECTED' &&
        j['responseStatus'] == 400 &&
        body is Map &&
        const ['INVALID_AMOUNT', 'INSUFFICIENT_BALANCE']
            .contains(body['code'])) {
      return WithdrawalOperationResult(
          expectedKey, null, body['code'] as String);
    }
    throw const FormatException('Unconfirmed operation');
  }
}

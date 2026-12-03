import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/payment/data/payment_result_repository.dart';
import '../../support/payment_result_fixtures.dart';
import '../core/auth_interceptor_test.dart' show makeClient, seed;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  test(
      'real ApiClient GET preserves signed query order, plus, escapes, duplicates and cookie',
      () async {
    final adapter =
        FakeAdapter((_) async => response(jsonEncode(verifiedJson()), 200));
    final client = makeClient(adapter);
    addTearDown(client.close);
    await seed(client, 'fixture');
    final result = await PaymentResultRepository(client)
        .verify(signedFixtureQuery, CancelToken());
    final request = adapter.requests.single;
    expect(request.method, 'GET');
    expect(request.uri.query, signedFixtureQuery);
    expect(request.uri.path, '/api/payments/vnpay/return');
    expect(request.headers['cookie'], contains('access_token=fixture'));
    expect(result.bookingId, 73);
    expect(result.paymentStatus, 'PENDING');
  });
  test('signature rejection400 remains HTTP failure, no replay', () async {
    final adapter = FakeAdapter((_) async => response('{}', 400));
    final client = makeClient(adapter);
    addTearDown(client.close);
    await expectLater(
        PaymentResultRepository(client)
            .verify(signedFixtureQuery, CancelToken()),
        throwsA(isA<ServerException>().having((e) => e.status, 'status', 400)));
    expect(adapter.requests.length, 1);
  });
  test('return timeout is transport failure, not payment failure', () async {
    final adapter = FakeAdapter((o) async => throw DioException(
        requestOptions: o, type: DioExceptionType.receiveTimeout));
    final client = makeClient(adapter);
    addTearDown(client.close);
    await expectLater(
        PaymentResultRepository(client)
            .verify(signedFixtureQuery, CancelToken()),
        throwsA(isA<NetworkException>()));
    expect(adapter.requests.length, 1);
  });
}

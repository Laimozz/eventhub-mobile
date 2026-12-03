import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/booking/data/booking_api_service.dart';
import 'package:eventhub_mobile/features/payment/data/payment_repository.dart';
import '../../support/payment_fixtures.dart';
import '../core/auth_interceptor_test.dart' show makeClient, rotated, seed;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  test('payment POST actual path, no body, CSRF and parsed backend identifiers',
      () async {
    final adapter =
        FakeAdapter((_) async => response(jsonEncode(paymentJson()), 200));
    final client = makeClient(adapter);
    addTearDown(client.close);
    await seed(client, 'qa-cookie');
    final p = await PaymentRepository(BookingApiService(client)).start(73);
    expect(adapter.requests.single.path, '/api/bookings/73/payments/vnpay');
    expect(adapter.requests.single.method, 'POST');
    expect(adapter.requests.single.data, isNull);
    expect(adapter.requests.single.headers['X-CSRF-Protection'], '1');
    expect(adapter.requests.single.headers['cookie'],
        contains('access_token=qa-cookie'));
    expect(p.bookingId, 73);
    expect(p.paymentId, 9);
    expect(p.transactionId, 'qa-txn');
  });
  test('payment401 cannot replay or refresh', () async {
    final adapter = FakeAdapter((_) async => response('{}', 401));
    final refresh = FakeAdapter((_) async => rotated());
    final client = makeClient(adapter, refresh: refresh);
    addTearDown(client.close);
    await expectLater(PaymentRepository(BookingApiService(client)).start(73),
        throwsA(isA<ServerException>()));
    expect(adapter.requests.length, 1);
    expect(refresh.requests, isEmpty);
  });
  test('payment timeout does not retry', () async {
    final adapter = FakeAdapter((o) async => throw DioException(
        requestOptions: o, type: DioExceptionType.receiveTimeout));
    final client = makeClient(adapter);
    addTearDown(client.close);
    await expectLater(PaymentRepository(BookingApiService(client)).start(73),
        throwsA(isA<NetworkException>()));
    expect(adapter.requests.length, 1);
  });
}

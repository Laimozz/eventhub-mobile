import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/staff/data/staff_api_service.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

void main() {
  test('real guest detail and stats GET401, no representative STAFF claim',
      () async {
    final client = ApiClient(
        baseUrl: 'http://127.0.0.1:8080',
        secureStorage: MemorySecureBackend(),
        enableSession: false);
    addTearDown(client.close);
    final repo = StaffRepositoryImpl(StaffApiService(client));
    final denied =
        throwsA(isA<ServerException>().having((e) => e.status, 'HTTP', 401));
    await expectLater(repo.eventDetail(1), denied);
    await expectLater(repo.ticketStats(1), denied);
  }, skip: Platform.environment['EVENTHUB_RUN_STAFF_QA'] != 'true');
}

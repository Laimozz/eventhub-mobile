import 'dart:io';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/staff/data/staff_api_service.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

void main() {
  test('real guest staff GET rejected with 401; no assigned STAFF evidence',
      () async {
    final client = ApiClient(
        baseUrl: 'http://127.0.0.1:8080',
        secureStorage: MemorySecureBackend(),
        enableSession: false);
    addTearDown(client.close);
    await expectLater(
        StaffRepositoryImpl(StaffApiService(client)).assignedEvents(),
        throwsA(isA<ServerException>().having((e) => e.status, 'status', 401)));
  }, skip: Platform.environment['EVENTHUB_RUN_STAFF_QA'] != 'true');
}

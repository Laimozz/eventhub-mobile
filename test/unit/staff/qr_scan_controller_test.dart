import 'dart:async';
import 'dart:convert';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/staff/data/staff_api_service.dart';
import 'package:eventhub_mobile/features/staff/data/staff_repository_impl.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_check_in_result.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/qr_scan_controller.dart';
import '../../support/scanner_fixtures.dart';
import '../../support/staff_fixtures.dart';
import '../router/app_router_test.dart' show TestAuth, signed;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  ProviderContainer mount(FixtureStaffRepository repo) {
    final c = ProviderContainer(overrides: [
      staffRepositoryProvider.overrideWithValue(repo),
      authControllerProvider
          .overrideWith(() => TestAuth(signed(UserRole.staff)))
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('burst detection one POST; explicit continue never resends same code',
      () async {
    final pending = Completer<StaffCheckInResult>();
    final repo = FixtureStaffRepository()..submit = (_, __) => pending.future;
    final c = mount(repo);
    final n = c.read(qrScanControllerProvider(42).notifier);
    n.start();
    final first = n.detect(qaCode);
    await n.detect(qaCode);
    n.start();
    await n.detect(qaCode);
    expect(repo.submissions, [(42, qaCode)]);
    expect(c.read(qrScanControllerProvider(42)).phase, ScanPhase.submitting);
    pending.complete(checkInResult());
    await first;
    expect(c.read(qrScanControllerProvider(42)).phase, ScanPhase.success);
    n.start();
    await n.detect(qaCode);
    expect(repo.submissions.length, 1);
    expect(c.read(qrScanControllerProvider(42)).phase, ScanPhase.rejected);
  });
  test('Web UUID accepts canonical EH response and never resubmits the token',
      () async {
    const token = '01234567-89ab-cdef-0123-456789abcdef';
    final repo = FixtureStaffRepository()
      ..submit = (_, __) async => checkInResult();
    final c = mount(repo);
    final n = c.read(qrScanControllerProvider(42).notifier);
    n.start();
    await n.detect(token);
    expect(c.read(qrScanControllerProvider(42)).phase, ScanPhase.success);
    expect(c.read(qrScanControllerProvider(42)).result?.ticketCode, qaCode);
    n.start();
    await n.detect(token);
    expect(c.read(qrScanControllerProvider(42)).phase, ScanPhase.rejected);
    expect(repo.submissions, [(42, token)]);
  });
  for (final (code, status) in [
    for (final code in [qaCode, '01234567-89ab-cdef-0123-456789abcdef'])
      for (final status in [400, 401, 403, 404, 409, 500]) (code, status)
  ]) {
    test('HTTP$status for $code classified without automatic retry', () async {
      final repo = FixtureStaffRepository()
        ..submit = (_, __) async => throw ServerException(
            status: status,
            message: status == 400 ? 'Vé đã được soát' : 'Server rejection');
      final c = mount(repo);
      final n = c.read(qrScanControllerProvider(42).notifier);
      n.start();
      await n.detect(code);
      expect(c.read(qrScanControllerProvider(42)).phase,
          status == 500 ? ScanPhase.unknown : ScanPhase.rejected);
      expect(repo.submissions.length, 1);
    });
  }
  test('timeout remains UNKNOWN across route owner leave; no POST retry',
      () async {
    final repo = FixtureStaffRepository()
      ..submit = (_, __) async =>
          throw const NetworkException(NetworkFailureKind.timeout, 'timeout');
    final c = mount(repo);
    final n = c.read(qrScanControllerProvider(42).notifier);
    n.start();
    await n.detect(qaCode);
    expect(c.read(qrScanControllerProvider(42)).phase, ScanPhase.unknown);
    n.leave();
    n.start();
    await n.detect(qaCode);
    expect(repo.submissions.length, 1);
  });
  for (final leave in [false, true]) {
    test(
        'late response after ${leave ? 'route leave' : 'logout'} cannot reactivate success',
        () async {
      final pending = Completer<StaffCheckInResult>();
      final repo = FixtureStaffRepository()..submit = (_, __) => pending.future;
      final c = mount(repo);
      final n = c.read(qrScanControllerProvider(42).notifier);
      n.start();
      final request = n.detect(qaCode);
      if (leave) {
        n.leave();
      } else {
        (c.read(authControllerProvider.notifier) as TestAuth)
            .emit(const AuthState.unauthenticated());
        await c.pump();
      }
      pending.complete(checkInResult());
      await request;
      expect(c.read(qrScanControllerProvider(42)).phase,
          leave ? ScanPhase.unknown : ScanPhase.idle);
    });
  }
  test('invalid payloads never reach repository and pause ignores detections',
      () async {
    final repo = FixtureStaffRepository();
    final c = mount(repo);
    final n = c.read(qrScanControllerProvider(42).notifier);
    for (final raw in ['EH123', '', null]) {
      n.start();
      await n.detect(raw);
      expect(c.read(qrScanControllerProvider(42)).phase, ScanPhase.rejected);
    }
    n.start();
    n.pause();
    await n.detect(qaCode);
    expect(repo.submissions, isEmpty);
  });
  test(
      'exact POST payload, cookie, CSRF, response and no 401 replay through ApiClient',
      () async {
    for (final (code, field, status) in [
      (qaCode, 'ticketCode', 200),
      (qaCode, 'ticketCode', 401),
      ('01234567-89ab-cdef-0123-456789abcdef', 'qrToken', 200),
      ('01234567-89ab-cdef-0123-456789abcdef', 'qrToken', 401),
    ]) {
      final adapter = FakeAdapter((_) async =>
          response(status == 200 ? jsonEncode(checkInJson()) : '{}', status));
      final jar = CookieJar();
      await jar.saveFromResponse(Uri.parse('http://localhost:8080'),
          [Cookie('access_token', 'fixture-only')..httpOnly = true]);
      final refresh = FakeAdapter(
          (_) async => throw StateError('POST must not replay via refresh'));
      final client = ApiClient(
          baseUrl: 'http://localhost:8080',
          cookieJar: jar,
          adapter: adapter,
          refreshAdapter: refresh);
      addTearDown(client.close);
      final repo = StaffRepositoryImpl(StaffApiService(client));
      if (status == 200) {
        final result = await repo.checkIn(42, code);
        expect(result.ticketType, 'QA General');
        expect(result.ticketCode, qaCode);
      } else {
        await expectLater(
            repo.checkIn(42, code), throwsA(isA<ServerException>()));
      }
      expect(adapter.requests.length, 1);
      final req = adapter.requests.single;
      expect(req.method, 'POST');
      expect(req.path, '/api/staff/events/42/check-in');
      expect(req.headers['X-CSRF-Protection'], '1');
      expect(req.headers['cookie'], contains('access_token=fixture-only'));
      expect(refresh.requests, isEmpty);
      expect(jsonDecode(adapter.bodies.single), {field: code});
    }
  });
  test('mismatched successful payload is UNKNOWN, never success', () async {
    final repo = FixtureStaffRepository()
      ..submit = (_, __) async =>
          checkInResult(code: 'EHaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
    final c = mount(repo);
    final n = c.read(qrScanControllerProvider(42).notifier);
    n.start();
    await n.detect(qaCode);
    expect(c.read(qrScanControllerProvider(42)).phase, ScanPhase.unknown);
  });

  for (final name in [null, '', '   ']) {
    test('successful UUID check-in with attendeeName=$name stays successful',
        () async {
      const token = '4b26886a-6635-4ba8-b99c-875874defcd3';
      final adapter = FakeAdapter((_) async =>
          response(jsonEncode({...checkInJson(), 'attendeeName': name}), 200));
      final client = ApiClient(
          baseUrl: 'http://localhost:8080',
          cookieJar: CookieJar(),
          adapter: adapter,
          enableSession: false);
      addTearDown(client.close);
      final c = ProviderContainer(overrides: [
        apiClientProvider.overrideWithValue(client),
        authControllerProvider
            .overrideWith(() => TestAuth(signed(UserRole.staff)))
      ]);
      addTearDown(c.dispose);
      final controller = c.read(qrScanControllerProvider(42).notifier);
      controller.start();
      await controller.detect(token);
      final state = c.read(qrScanControllerProvider(42));
      expect(state.phase, ScanPhase.success);
      expect(state.result?.attendeeName, 'Khán giả');
      expect(state.result?.ticketCode, qaCode);
      controller.start();
      await controller.detect(token);
      expect(adapter.requests.length, 1);
    });
  }

  for (final field in ['success', 'ticketId', 'ticketCode', 'checkedInAt']) {
    test('missing $field still rejects an incomplete check-in response', () {
      expect(
          () => StaffCheckInResult.fromJson(
              {...checkInJson(), 'attendeeName': null, field: null}),
          throwsFormatException);
    });
  }
}

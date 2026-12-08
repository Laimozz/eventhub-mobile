import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/admin/users/domain/models/admin_user.dart';
import 'package:eventhub_mobile/features/admin/users/data/admin_users_api_service.dart';
import 'package:eventhub_mobile/features/admin/users/data/admin_users_repository_impl.dart';
import '../../../support/admin_user_fixtures.dart';
import '../../core/auth_interceptor_test.dart' show makeClient, seed;
import '../../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  test('all DTO fields, legacy nulls, unknown role/status stay read only', () {
    final user = AdminUser.fromJson(adminUserJson());
    expect([
      user.id,
      user.fullName,
      user.email,
      user.phone,
      user.role,
      user.status
    ], [
      2,
      'Nguyễn Minh An',
      'user2@example.test',
      '0901234567',
      'CUSTOMER',
      'ACTIVE'
    ]);
    final unknown =
        AdminUser.fromJson(adminUserJson(role: 'NEW', status: 'FUTURE')
          ..['fullName'] = null
          ..['phone'] = null);
    expect(unknown.name, 'Chưa có tên');
    expect(unknown.phone, isNull);
    expect(unknown.canChangeStatus, isFalse);
  });
  test('page envelope and empty page', () {
    final page = AdminUsersPage.fromJson(usersPageJson(page: 1, pages: 2));
    expect([page.page, page.pageSize, page.totalPages], [1, 20, 2]);
    expect(page.totalElements, BigInt.from(40));
    expect(AdminUsersPage.fromJson(usersPageJson(pages: 0, items: [])).items,
        isEmpty);
    expect(() => AdminUsersPage.fromJson({'content': []}),
        throwsA(isA<Exception>()));
  });
  for (final field in ['fullName', 'email', 'phone']) {
    test('$field required and backend length limit', () {
      expect(adminUserFieldError(field, '   '), isNotNull);
      final max = field == 'phone' ? 20 : 255;
      expect(adminUserFieldError(field, 'a' * (max + 1)), isNotNull);
      if (field != 'email') {
        expect(adminUserFieldError(field, 'a' * max), isNull);
      }
    });
  }
  for (final (value, valid) in [
    ('1234567', false),
    ('12345678', true),
    ('a' * 72, true),
    ('a' * 73, false),
    ('é' * 36, true),
    ('é' * 37, false),
    ('😀' * 18, true),
    ('😀' * 19, false),
    (' ' * 8, false),
    ('  abcdef  ', true)
  ]) {
    test(
        'password chars/UTF8 ${value.length}/${utf8.encode(value).length} valid=$valid',
        () => expect(adminUserFieldError('password', value),
            valid ? isNull : isNotNull));
  }
  test('normalized fields, password untrimmed and diagnostics redacted', () {
    final request = CreateAdminUser(
        fullName: ' Name ',
        email: ' USER@EXAMPLE.TEST ',
        phone: ' +1 ext ',
        password: '  abcdef  ',
        role: 'ORGANIZER');
    expect(request.body, {
      'fullName': 'Name',
      'email': 'user@example.test',
      'phone': '+1 ext',
      'password': '  abcdef  ',
      'role': 'ORGANIZER'
    });
    expect(request.errors, isEmpty);
    expect(request.toString(), isNot(contains('abcdef')));
    expect(adminUserFieldError('email', 'no-email'), isNotNull);
  });
  for (final role in ['ADMIN', 'STAFF', 'unknown', '']) {
    test('create $role refused without network', () async {
      final adapter = FakeAdapter((_) async => response('{}', 201));
      final repo =
          AdminUsersRepositoryImpl(AdminUsersApiService(makeClient(adapter)));
      await expectLater(
          repo.create(createUserFixture(role: role)), throwsFormatException);
      expect(adapter.requests, isEmpty);
    });
  }
  test(
      'server search literal punctuation/all roles/page query no client SQL escaping',
      () async {
    final adapter = FakeAdapter((r) async => response(
        jsonEncode(usersPageJson(page: r.queryParameters['page'] as int)),
        200));
    final repo =
        AdminUsersRepositoryImpl(AdminUsersApiService(makeClient(adapter)));
    for (final role in <String?>[null, ...adminUserRoles]) {
      await repo.list(keyword: 'Name%!_+@test', role: role, page: 2);
    }
    expect(adapter.requests, hasLength(5));
    for (final r in adapter.requests) {
      expect(r.method, 'GET');
      expect(r.path, '/api/admin/users');
      expect(r.queryParameters['keyword'], 'Name%!_+@test');
      expect(r.queryParameters['page'], 2);
      expect(r.queryParameters['pageSize'], 20);
      expect(r.queryParameters.containsKey('status'), isFalse);
    }
    expect(adapter.requests.first.queryParameters.containsKey('role'), isFalse);
    expect(adapter.requests.skip(1).map((r) => r.queryParameters['role']),
        adminUserRoles);
  });
  test('create201/PATCH200 exact bodies, cookie and CSRF', () async {
    final request = createUserFixture();
    final adapter = FakeAdapter((r) async => response(
        jsonEncode(r.method == 'POST'
            ? {'id': 3, ...request.body, 'status': 'ACTIVE'}
            : adminUserJson(status: 'LOCKED')),
        r.method == 'POST' ? 201 : 200));
    final client = makeClient(adapter);
    await seed(client);
    final repo = AdminUsersRepositoryImpl(AdminUsersApiService(client));
    await repo.create(request);
    await repo.status(2, 'LOCKED');
    expect(adapter.requests.map((r) => r.method), ['POST', 'PATCH']);
    expect(adapter.requests.last.path, '/api/admin/users/2/status');
    expect(jsonDecode(adapter.bodies.first), request.body);
    expect(jsonDecode(adapter.bodies.last), {'status': 'LOCKED'});
    for (final r in adapter.requests) {
      expect(r.headers['X-CSRF-Protection'], '1');
      expect(r.headers.toString(), contains('access_token'));
    }
  });
  for (final status in [400, 401, 403, 404, 409, 500]) {
    for (final create in [true, false]) {
      test('${create ? 'POST' : 'PATCH'} $status never auto-replayed',
          () async {
        final adapter = FakeAdapter((_) async => response(
            jsonEncode({
              'code': 'EMAIL_ALREADY_EXISTS',
              'errors': {'email': 'duplicate'}
            }),
            status));
        final refresh = FakeAdapter((_) async => response('{}', 200));
        final repo = AdminUsersRepositoryImpl(
            AdminUsersApiService(makeClient(adapter, refresh: refresh)));
        await expectLater(
            create
                ? repo.create(createUserFixture())
                : repo.status(2, 'LOCKED'),
            throwsA(isA<ServerException>()
                .having((e) => e.status, 'status', status)));
        expect(adapter.requests, hasLength(1));
        expect(refresh.requests, isEmpty);
      });
    }
  }
  test('mismatched receipt and wrong success HTTP code are never success',
      () async {
    for (final code in [200, 201]) {
      final repo = AdminUsersRepositoryImpl(AdminUsersApiService(makeClient(
          FakeAdapter(
              (_) async => response(jsonEncode(adminUserJson()), code)))));
      await expectLater(
          repo.create(createUserFixture()), throwsFormatException);
    }
    final repo = AdminUsersRepositoryImpl(AdminUsersApiService(makeClient(
        FakeAdapter((_) async => response(
            jsonEncode(adminUserJson(id: 9, status: 'LOCKED')), 200)))));
    await expectLater(repo.status(2, 'LOCKED'), throwsFormatException);
  });
}

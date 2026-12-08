import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/admin/categories/data/admin_categories_api_service.dart';
import 'package:eventhub_mobile/features/admin/categories/data/admin_categories_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/categories/domain/models/admin_category.dart';
import '../../../support/admin_category_fixtures.dart';
import '../../core/auth_interceptor_test.dart' show makeClient, seed;
import '../../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  test('DTO nullable and empty description, exact page fields', () {
    for (final description in <String?>[null, '', 'Nội dung']) {
      final c =
          AdminCategory.fromJson(adminCategoryJson(description: description));
      expect(c.description, description);
      expect(c.id, 2);
      expect(c.name, 'Âm nhạc');
    }
    final page =
        AdminCategoryPage.fromJson(categoryPageJson(page: 1, pages: 2));
    expect([page.page, page.pageSize, page.totalPages], [1, 20, 2]);
    expect(page.totalElements, BigInt.from(21));
    expect(
        AdminCategoryPage.fromJson(categoryPageJson(pages: 0, items: [])).items,
        isEmpty);
  });
  test('invalid DTO/envelope and IDs fail rather than fabricate fields', () {
    for (final entry in <(String, Object?)>[
      ('id', 0),
      ('id', 2147483648),
      ('name', ' '),
      ('description', 1)
    ]) {
      expect(
          () => AdminCategory.fromJson(
              adminCategoryJson()..[entry.$1] = entry.$2),
          throwsFormatException);
    }
    expect(() => AdminCategoryPage.fromJson({'content': []}),
        throwsFormatException);
  });
  for (final (value, valid) in [
    ('', false),
    ('  ', false),
    (' a ', true),
    ('a' * 255, true),
    ('a' * 256, false)
  ]) {
    test('both required fields boundary ${value.length}/$valid', () {
      final data = SaveAdminCategory(value, value);
      expect(data.errors.isEmpty, valid);
    });
  }
  test(
      'GET only page/pageSize; POST/PUT exact trimmed fields and DELETE204 empty',
      () async {
    final adapter = FakeAdapter((r) async => response(
        r.method == 'GET'
            ? jsonEncode(categoryPageJson())
            : r.method == 'DELETE'
                ? ''
                : jsonEncode(
                    {'id': 2, 'name': 'Name', 'description': 'Description'}),
        switch (r.method) { 'POST' => 201, 'DELETE' => 204, _ => 200 }));
    final client = makeClient(adapter);
    await seed(client);
    final repo =
        AdminCategoriesRepositoryImpl(AdminCategoriesApiService(client));
    await repo.list(0);
    await repo.save(SaveAdminCategory(' Name ', ' Description '));
    await repo.save(SaveAdminCategory('Name', 'Description'), id: 2);
    await repo.delete(2);
    expect(adapter.requests.map((r) => r.method),
        ['GET', 'POST', 'PUT', 'DELETE']);
    expect(adapter.requests.first.queryParameters, {'page': 0, 'pageSize': 20});
    expect(adapter.requests.first.path, '/api/admin/event-categories');
    expect(adapter.requests.last.path, '/api/admin/event-categories/2');
    for (final r in adapter.requests.skip(1)) {
      expect(r.headers['X-CSRF-Protection'], '1');
      expect(r.headers.toString(), contains('access_token'));
    }
    expect(adapter.requests.last.data, isNull);
    expect(adapter.bodies.map(jsonDecode), [
      {'name': 'Name', 'description': 'Description'},
      {'name': 'Name', 'description': 'Description'}
    ]);
  });
  for (final method in ['POST', 'PUT', 'DELETE']) {
    for (final status in [400, 401, 403, 404, 409, 500]) {
      test('$method/$status preserves error and never replays', () async {
        final adapter = FakeAdapter((_) async => response(
            '{"code":"CATEGORY_IN_USE","errors":{"name":"invalid"}}', status));
        final refresh = FakeAdapter((_) async => response('{}', 200));
        final repo = AdminCategoriesRepositoryImpl(
            AdminCategoriesApiService(makeClient(adapter, refresh: refresh)));
        await expectLater(
            method == 'DELETE'
                ? repo.delete(2)
                : repo.save(SaveAdminCategory('Name', 'Description'),
                    id: method == 'PUT' ? 2 : null),
            throwsA(isA<ServerException>()
                .having((e) => e.status, 'status', status)));
        expect(adapter.requests, hasLength(1));
        expect(refresh.requests, isEmpty);
      });
    }
  }
  test(
      'no local invalid-field writes; no200 deletion or mismatched receipt success',
      () async {
    final adapter = FakeAdapter(
        (_) async => response(jsonEncode(adminCategoryJson(id: 9)), 200));
    final repo = AdminCategoriesRepositoryImpl(
        AdminCategoriesApiService(makeClient(adapter)));
    await expectLater(
        repo.save(SaveAdminCategory('', '')), throwsFormatException);
    expect(adapter.requests, isEmpty);
    await expectLater(repo.delete(2), throwsFormatException);
    await expectLater(
        repo.save(SaveAdminCategory('Name', 'Description'), id: 2),
        throwsFormatException);
  });
}

import 'package:dio/dio.dart';
import 'package:eventhub_mobile/features/admin/users/domain/admin_users_repository.dart';
import 'package:eventhub_mobile/features/admin/users/domain/models/admin_user.dart';

Map<String, dynamic> adminUserJson(
        {int id = 2,
        String role = 'CUSTOMER',
        String status = 'ACTIVE',
        String name = 'Nguyễn Minh An'}) =>
    {
      'id': id,
      'fullName': name,
      'email': 'user$id@example.test',
      'phone': '0901234567',
      'role': role,
      'status': status
    };
Map<String, dynamic> usersPageJson(
        {int page = 0, int pages = 1, List<Map<String, dynamic>>? items}) =>
    {
      'items': items ?? [adminUserJson()],
      'page': page,
      'pageSize': 20,
      'totalPages': pages,
      'totalElements': pages * 20
    };
CreateAdminUser createUserFixture(
        {String role = 'CUSTOMER', String password = 'fixture-only-secret'}) =>
    CreateAdminUser(
        fullName: 'New User',
        email: 'new@example.test',
        phone: '123',
        password: password,
        role: role);

class FakeAdminUsers implements AdminUsersRepository {
  final queries = <(String, String?, int)>[];
  final mutations = <String>[];
  final tokens = <CancelToken?>[];
  Future<AdminUsersPage> Function(String, String?, int)? onList;
  Future<AdminUser> Function(CreateAdminUser)? onCreate;
  Future<AdminUser> Function(int, String)? onStatus;
  @override
  Future<AdminUsersPage> list(
      {required String keyword,
      String? role,
      required int page,
      CancelToken? cancelToken}) async {
    queries.add((keyword, role, page));
    tokens.add(cancelToken);
    return onList == null
        ? AdminUsersPage.fromJson(usersPageJson(page: page))
        : onList!(keyword, role, page);
  }

  @override
  Future<AdminUser> create(CreateAdminUser request,
      {CancelToken? cancelToken}) async {
    mutations.add('create');
    tokens.add(cancelToken);
    return onCreate == null
        ? AdminUser.fromJson({'id': 3, ...request.body}
          ..remove('password')
          ..['status'] = 'ACTIVE')
        : onCreate!(request);
  }

  @override
  Future<AdminUser> status(int id, String status,
      {CancelToken? cancelToken}) async {
    mutations.add('$id/$status');
    tokens.add(cancelToken);
    return onStatus == null
        ? AdminUser.fromJson(adminUserJson(id: id, status: status))
        : onStatus!(id, status);
  }
}

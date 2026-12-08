import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../domain/admin_users_repository.dart';
import '../domain/models/admin_user.dart';
import 'admin_users_api_service.dart';

final adminUsersRepositoryProvider = Provider<AdminUsersRepository>((ref) =>
    AdminUsersRepositoryImpl(
        AdminUsersApiService(ref.watch(apiClientProvider))));

class AdminUsersRepositoryImpl implements AdminUsersRepository {
  const AdminUsersRepositoryImpl(this.api);
  final AdminUsersApiService api;
  Map<String, dynamic> _body(Response<Object?> response, int status) {
    if (response.statusCode != status) {
      throw const FormatException('Unconfirmed user response');
    }
    return userObject(response.data);
  }

  @override
  Future<AdminUsersPage> list(
      {required String keyword,
      String? role,
      required int page,
      CancelToken? cancelToken}) async {
    if (page < 0 || role != null && !adminUserRoles.contains(role)) {
      throw const FormatException('Invalid users query');
    }
    final result = AdminUsersPage.fromJson(
        _body(await api.list(keyword, role, page, cancelToken), 200));
    if (result.page != page || result.pageSize != 20) {
      throw const FormatException('Mismatched users page');
    }
    return result;
  }

  @override
  Future<AdminUser> create(CreateAdminUser request,
      {CancelToken? cancelToken}) async {
    if (request.errors.isNotEmpty) {
      throw const FormatException('Invalid create user');
    }
    final result = AdminUser.fromJson(
        _body(await api.create(request.body, cancelToken), 201));
    if (result.email != request.email ||
        result.fullName != request.fullName ||
        result.phone != request.phone ||
        result.role != request.role ||
        result.status != 'ACTIVE') {
      throw const FormatException('Mismatched created user');
    }
    return result;
  }

  @override
  Future<AdminUser> status(int id, String status,
      {CancelToken? cancelToken}) async {
    if (id < 1 || id > 2147483647 || !['ACTIVE', 'LOCKED'].contains(status)) {
      throw const FormatException('Invalid user status');
    }
    final result = AdminUser.fromJson(
        _body(await api.status(id, status, cancelToken), 200));
    if (result.id != id || result.status != status) {
      throw const FormatException('Mismatched user status');
    }
    return result;
  }
}

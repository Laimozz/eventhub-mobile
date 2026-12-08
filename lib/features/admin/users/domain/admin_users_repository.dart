import 'package:dio/dio.dart';
import 'models/admin_user.dart';

abstract interface class AdminUsersRepository {
  Future<AdminUsersPage> list(
      {required String keyword,
      String? role,
      required int page,
      CancelToken? cancelToken});
  Future<AdminUser> create(CreateAdminUser request, {CancelToken? cancelToken});
  Future<AdminUser> status(int id, String status, {CancelToken? cancelToken});
}

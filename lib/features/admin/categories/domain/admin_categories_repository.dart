import 'package:dio/dio.dart';
import 'models/admin_category.dart';

abstract interface class AdminCategoriesRepository {
  Future<AdminCategoryPage> list(int page, {CancelToken? cancelToken});
  Future<AdminCategory> save(SaveAdminCategory data,
      {int? id, CancelToken? cancelToken});
  Future<void> delete(int id, {CancelToken? cancelToken});
}

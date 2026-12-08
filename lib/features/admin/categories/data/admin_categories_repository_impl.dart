import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../domain/admin_categories_repository.dart';
import '../domain/models/admin_category.dart';
import 'admin_categories_api_service.dart';

final adminCategoriesRepositoryProvider = Provider<AdminCategoriesRepository>(
    (ref) => AdminCategoriesRepositoryImpl(
        AdminCategoriesApiService(ref.watch(apiClientProvider))));

class AdminCategoriesRepositoryImpl implements AdminCategoriesRepository {
  const AdminCategoriesRepositoryImpl(this.api);
  final AdminCategoriesApiService api;
  void _id(int id) {
    if (id < 1 || id > 2147483647) {
      throw const FormatException('Invalid category ID');
    }
  }

  Map<String, dynamic> _body(Response<Object?> response, int code) {
    if (response.statusCode != code) {
      throw const FormatException('Unconfirmed category response');
    }
    return categoryObject(response.data);
  }

  @override
  Future<AdminCategoryPage> list(int page, {CancelToken? cancelToken}) async {
    if (page < 0) throw const FormatException('Invalid category page');
    final result = AdminCategoryPage.fromJson(
        _body(await api.list(page, cancelToken), 200));
    if (result.page != page || result.pageSize != 20) {
      throw const FormatException('Mismatched category page');
    }
    return result;
  }

  @override
  Future<AdminCategory> save(SaveAdminCategory data,
      {int? id, CancelToken? cancelToken}) async {
    if (id != null) _id(id);
    if (data.errors.isNotEmpty) {
      throw const FormatException('Invalid category fields');
    }
    final result = AdminCategory.fromJson(_body(
        await api.save(data.body, id, cancelToken), id == null ? 201 : 200));
    if (id != null && result.id != id ||
        result.name != data.name ||
        result.description != data.description) {
      throw const FormatException('Mismatched category receipt');
    }
    return result;
  }

  @override
  Future<void> delete(int id, {CancelToken? cancelToken}) async {
    _id(id);
    final response = await api.delete(id, cancelToken);
    if (response.statusCode != 204) {
      throw const FormatException('Unconfirmed category deletion');
    }
    //204 has no DTO/body. Never infer deletion from200,404 or a missing row.
  }
}

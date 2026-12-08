import 'package:dio/dio.dart';
import 'package:eventhub_mobile/features/admin/categories/domain/admin_categories_repository.dart';
import 'package:eventhub_mobile/features/admin/categories/domain/models/admin_category.dart';

Map<String, dynamic> adminCategoryJson(
        {int id = 2,
        String name = 'Âm nhạc',
        String? description = 'Sự kiện biểu diễn trực tiếp'}) =>
    {'id': id, 'name': name, 'description': description};
AdminCategory categoryFixture({int id = 2}) =>
    AdminCategory.fromJson(adminCategoryJson(id: id));
Map<String, dynamic> categoryPageJson(
        {int page = 0, int pages = 1, List<Map<String, dynamic>>? items}) =>
    {
      'items': items ?? [adminCategoryJson()],
      'page': page,
      'pageSize': 20,
      'totalPages': pages,
      'totalElements': pages > 1
          ? 21
          : pages == 0
              ? 0
              : (items?.length ?? 1),
    };

class FakeAdminCategories implements AdminCategoriesRepository {
  final reads = <int>[], writes = <String>[], tokens = <CancelToken?>[];
  Future<AdminCategoryPage> Function(int)? onList;
  Future<AdminCategory> Function(SaveAdminCategory, int?)? onSave;
  Future<void> Function(int)? onDelete;
  @override
  Future<AdminCategoryPage> list(int page, {CancelToken? cancelToken}) async {
    reads.add(page);
    tokens.add(cancelToken);
    return onList == null
        ? AdminCategoryPage.fromJson(categoryPageJson(page: page))
        : onList!(page);
  }

  @override
  Future<AdminCategory> save(SaveAdminCategory data,
      {int? id, CancelToken? cancelToken}) async {
    writes.add(id == null ? 'POST' : 'PUT/$id');
    tokens.add(cancelToken);
    return onSave == null
        ? AdminCategory.fromJson({'id': id ?? 3, ...data.body})
        : onSave!(data, id);
  }

  @override
  Future<void> delete(int id, {CancelToken? cancelToken}) async {
    writes.add('DELETE/$id');
    tokens.add(cancelToken);
    await onDelete?.call(id);
  }
}

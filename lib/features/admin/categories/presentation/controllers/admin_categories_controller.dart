import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../core/errors/exceptions.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../../../events/presentation/controllers/explore_events_controller.dart'
    show categoriesProvider;
import '../../../../events/presentation/controllers/home_events_controller.dart';
import '../../data/admin_categories_repository_impl.dart';
import '../../domain/models/admin_category.dart';

final adminCategoriesRevisionProvider = StateProvider<int>((_) => 0);
final adminCategoriesReadSerialProvider = StateProvider<int>((_) => 0);
final adminCategoriesForegroundProvider =
    StateProvider.autoDispose<bool>((_) => true);
bool _allowed(Ref ref) {
  final auth = ref.read(authControllerProvider);
  return auth.isAuthenticated &&
      auth.user?.role == UserRole.admin &&
      ref.read(apiClientProvider).session?.blocked != true;
}

class CategoryListState {
  const CategoryListState(this.page, {this.changing = false, this.message});
  final AdminCategoryPage page;
  final bool changing;
  final String? message;
}

final adminCategoriesProvider = NotifierProvider.autoDispose<
    AdminCategoriesController,
    AsyncValue<CategoryListState?>>(AdminCategoriesController.new);

class AdminCategoriesController
    extends AutoDisposeNotifier<AsyncValue<CategoryListState?>> {
  int _generation = 0, _page = 0;
  Object? _owner;
  CancelToken? _token;
  Future<void> ready = Future.value();
  @override
  AsyncValue<CategoryListState?> build() {
    final owner = ref.watch(authControllerProvider
        .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
    if (owner != _owner) {
      _page = 0;
      _owner = owner;
    }
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    ref.watch(adminCategoriesRevisionProvider);
    final foreground = ref.watch(adminCategoriesForegroundProvider);
    final gen = ++_generation;
    _token?.cancel();
    ref.onDispose(() {
      _generation++;
      _token?.cancel();
    });
    ready = Future.value();
    if (!_allowed(ref) || !foreground) return const AsyncData(null);
    ready = Future.microtask(() async {
      if (gen == _generation) await _load(_page, gen);
    });
    return const AsyncLoading();
  }

  Future<void> _load(int page, int gen, [CategoryListState? old]) async {
    final owner = ref.read(authControllerProvider).user?.id,
        epoch = ref.read(apiClientProvider).session?.epoch;
    bool current() =>
        gen == _generation &&
        _allowed(ref) &&
        ref.read(authControllerProvider).user?.id == owner &&
        ref.read(apiClientProvider).session?.epoch == epoch;
    _token?.cancel();
    final token = _token = CancelToken();
    try {
      // Concurrent deletes can move the last page more than once; bounded GET
      // repair avoids displaying an out-of-range empty page or a retry loop.
      for (var attempt = 0; attempt < 3; attempt++) {
        final result = await ref
            .read(adminCategoriesRepositoryProvider)
            .list(page, cancelToken: token);
        if (!current()) return;
        final last = result.totalPages == 0 ? 0 : result.totalPages - 1;
        if (page > last) {
          page = last;
          continue;
        }
        _page = page;
        state = AsyncData(CategoryListState(result));
        ref.read(adminCategoriesReadSerialProvider.notifier).state++;
        return;
      }
      throw const FormatException('Category pages changed repeatedly');
    } catch (e, st) {
      if (!current()) return;
      state = old == null
          ? AsyncError(e, st)
          : AsyncData(CategoryListState(old.page,
              message:
                  'Không tải được trang đã chọn. Dữ liệu trang trước được giữ lại.'));
    }
  }

  Future<void> refresh() async {
    if (!_allowed(ref) || !ref.read(adminCategoriesForegroundProvider)) return;
    state = const AsyncLoading();
    ready = _load(_page, ++_generation);
    await ready;
  }

  Future<void> go(int page) async {
    final old = state.asData?.value;
    if (old == null ||
        old.changing ||
        page < 0 ||
        page >= old.page.totalPages ||
        page == old.page.page ||
        !_allowed(ref)) {
      return;
    }
    state = AsyncData(CategoryListState(old.page, changing: true));
    ready = _load(page, ++_generation, old);
    await ready;
  }
}

enum CategoryActionPhase {
  idle,
  submitting,
  confirmed,
  failed,
  blocked,
  unknown
}

class CategoryAction {
  const CategoryAction(
      {this.phase = CategoryActionPhase.idle,
      this.message,
      this.fields = const {},
      this.targetId,
      this.readSerial = 0});
  final CategoryActionPhase phase;
  final String? message;
  final Map<String, String> fields;
  final int? targetId;
  final int readSerial;
}

final adminCategoryActionProvider =
    NotifierProvider<AdminCategoryActions, CategoryAction>(
        AdminCategoryActions.new);

class AdminCategoryActions extends Notifier<CategoryAction> {
  int _generation = 0;
  CancelToken? _token;
  @override
  CategoryAction build() {
    ref.watch(authControllerProvider
        .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    _generation++;
    _token?.cancel();
    ref.onDispose(() {
      _generation++;
      _token?.cancel();
    });
    return const CategoryAction();
  }

  bool get available =>
      _allowed(ref) &&
      ![
        CategoryActionPhase.submitting,
        CategoryActionPhase.unknown,
        CategoryActionPhase.blocked
      ].contains(state.phase);
  bool fresh(AdminCategory item) {
    final list = ref.read(adminCategoriesProvider).asData?.value;
    return _allowed(ref) &&
        list != null &&
        !list.changing &&
        list.page.items.any((c) => identical(c, item));
  }

  bool canSubmit(AdminCategory? item) =>
      available && (item == null || fresh(item));
  void prepare() {
    if (available) state = const CategoryAction();
  }

  bool get canReconcile =>
      _allowed(ref) &&
      [CategoryActionPhase.blocked, CategoryActionPhase.unknown]
          .contains(state.phase) &&
      ref.read(adminCategoriesReadSerialProvider) > state.readSerial &&
      ref.read(adminCategoriesProvider).asData?.value?.changing == false;
  bool acknowledge() {
    if (!canReconcile) return false;
    state = const CategoryAction(
        message:
            'Đã đối chiếu danh sách. Thao tác mới cần xác nhận riêng; kết quả yêu cầu trước không được suy diễn từ danh sách.');
    return true;
  }

  Future<void> save(SaveAdminCategory data, {AdminCategory? source}) async {
    if (!canSubmit(source)) return;
    if (data.errors.isNotEmpty) {
      state = CategoryAction(
          phase: CategoryActionPhase.failed, fields: data.errors);
      return;
    }
    await _submit(source?.id, (token) async {
      await ref
          .read(adminCategoriesRepositoryProvider)
          .save(data, id: source?.id, cancelToken: token);
    });
  }

  Future<void> delete(AdminCategory source) async {
    if (!canSubmit(source)) return;
    await _submit(
        source.id,
        (token) => ref
            .read(adminCategoriesRepositoryProvider)
            .delete(source.id, cancelToken: token));
  }

  Future<void> _submit(int? id, Future<void> Function(CancelToken) send) async {
    final gen = _generation, owner = ref.read(authControllerProvider).user!.id;
    final epoch = ref.read(apiClientProvider).session?.epoch,
        serial = ref.read(adminCategoriesReadSerialProvider);
    bool current() =>
        gen == _generation &&
        _allowed(ref) &&
        ref.read(authControllerProvider).user?.id == owner &&
        ref.read(apiClientProvider).session?.epoch == epoch;
    state = CategoryAction(
        phase: CategoryActionPhase.submitting,
        targetId: id,
        readSerial: serial);
    try {
      await send(_token = CancelToken());
      if (!current()) return;
      state = const CategoryAction(
          phase: CategoryActionPhase.confirmed,
          message:
              'Hệ thống đã xác nhận thay đổi. Danh sách đang được tải lại.');
    } catch (e) {
      if (!current()) return;
      var phase = CategoryActionPhase.unknown;
      var message =
          'Kết quả chưa xác định. Tải lại và đối chiếu danh sách trước thao tác mới. Có hoặc không có danh mục trong trang này không chứng minh kết quả. Không tự gửi lại yêu cầu.';
      final fields = <String, String>{};
      if (e is ServerException &&
          e.status >= 400 &&
          e.status < 500 &&
          e.status != 408) {
        phase = CategoryActionPhase.blocked;
        message = switch (e.status) {
          400 => 'Dữ liệu không hợp lệ. Kiểm tra tên và mô tả.',
          401 => 'Phiên chưa được xác thực. Tải lại hoặc đăng nhập lại.',
          403 => 'Bạn không có quyền thay đổi danh mục.',
          404 => 'Không tìm thấy danh mục. Chưa xác nhận được thay đổi.',
          409 => switch (e.code) {
              'CATEGORY_NAME_ALREADY_EXISTS' =>
                'Tên danh mục đã tồn tại. Hãy chọn tên khác.',
              'CATEGORY_IN_USE' =>
                'Danh mục đang được sự kiện sử dụng nên không thể xóa.',
              _ =>
                'Dữ liệu đã thay đổi hoặc đang được sử dụng. Tải lại và kiểm tra trước thao tác mới.',
            },
          _ => 'Yêu cầu không được chấp nhận. Tải lại danh sách.',
        };
        if (e.status == 400 || e.code == 'CATEGORY_NAME_ALREADY_EXISTS') {
          phase = CategoryActionPhase.failed;
          for (final key in e.errors.keys) {
            if (['name', 'description'].contains(key)) {
              fields[key] = 'Trường này không hợp lệ. Vui lòng kiểm tra lại.';
            }
          }
          if (e.code == 'CATEGORY_NAME_ALREADY_EXISTS') {
            fields['name'] = 'Tên danh mục đã tồn tại.';
          }
        }
      }
      state = CategoryAction(
          phase: phase,
          message: message,
          fields: Map.unmodifiable(fields),
          targetId: id,
          readSerial: serial);
    } finally {
      if (current()) {
        if ([CategoryActionPhase.confirmed, CategoryActionPhase.unknown]
            .contains(state.phase)) {
          // Public presentation interfaces only; never import another feature's
          // data layer. Invalidate UNKNOWN too because the write may have landed.
          ref.invalidate(categoriesProvider);
          ref.invalidate(homeEventsControllerProvider);
        }
        if (state.phase != CategoryActionPhase.failed) {
          ref.read(adminCategoriesRevisionProvider.notifier).state++;
        }
      }
    }
  }
}

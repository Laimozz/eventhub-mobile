import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../core/errors/exceptions.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/admin_users_repository_impl.dart';
import '../../domain/models/admin_user.dart';

typedef UsersQuery = ({String keyword, String? role});
final adminUsersQueryProvider = StateProvider.autoDispose<UsersQuery>((ref) {
  ref.watch(authControllerProvider
      .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
  return (keyword: '', role: null);
});
final adminUsersForegroundProvider =
    StateProvider.autoDispose<bool>((_) => true);
final adminUsersRevisionProvider = StateProvider<int>((_) => 0);
// Monotonic in-memory read marker; contains no account data.
final adminUsersReadSerialProvider = StateProvider<int>((_) => 0);
bool _allowed(Ref ref) {
  final auth = ref.read(authControllerProvider);
  return auth.isAuthenticated &&
      auth.user?.role == UserRole.admin &&
      ref.read(apiClientProvider).session?.blocked != true;
}

class AdminUsersState {
  const AdminUsersState(
      this.items, this.page, this.totalPages, this.totalElements,
      {this.loadingMore = false, this.message});
  final List<AdminUser> items;
  final int page, totalPages;
  final BigInt totalElements;
  final bool loadingMore;
  final String? message;
  bool get hasNext => page + 1 < totalPages;
}

final adminUsersProvider = NotifierProvider.autoDispose<AdminUsersController,
    AsyncValue<AdminUsersState?>>(AdminUsersController.new);

class AdminUsersController
    extends AutoDisposeNotifier<AsyncValue<AdminUsersState?>> {
  int _generation = 0;
  CancelToken? _token;
  Timer? _debounce;
  String? _pendingKeyword;
  Future<void> ready = Future.value();
  @override
  AsyncValue<AdminUsersState?> build() {
    ref.watch(authControllerProvider
        .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    ref.watch(adminUsersRevisionProvider);
    final query = ref.watch(adminUsersQueryProvider);
    final foreground = ref.watch(adminUsersForegroundProvider);
    final gen = ++_generation;
    _token?.cancel();
    _debounce?.cancel();
    _pendingKeyword = null;
    ref.onDispose(() {
      _generation++;
      _token?.cancel();
      _debounce?.cancel();
    });
    ready = Future.value();
    if (!_allowed(ref) || !foreground) return const AsyncData(null);
    ready = Future.microtask(() async {
      if (gen == _generation) await _load(query, 0, gen);
    });
    return const AsyncLoading();
  }

  Future<void> _load(UsersQuery query, int page, int gen,
      [AdminUsersState? old]) async {
    final owner = ref.read(authControllerProvider).user?.id;
    final epoch = ref.read(apiClientProvider).session?.epoch;
    bool current() =>
        gen == _generation &&
        _allowed(ref) &&
        ref.read(authControllerProvider).user?.id == owner &&
        ref.read(apiClientProvider).session?.epoch == epoch;
    _token?.cancel();
    try {
      final result = await ref.read(adminUsersRepositoryProvider).list(
          keyword: query.keyword,
          role: query.role,
          page: page,
          cancelToken: _token = CancelToken());
      if (!current()) return;
      final items = {
        for (final u in old?.items ?? <AdminUser>[]) u.id: u,
        for (final u in result.items) u.id: u
      };
      state = AsyncData(AdminUsersState(List.unmodifiable(items.values),
          result.page, result.totalPages, result.totalElements));
      ref.read(adminUsersReadSerialProvider.notifier).state++;
    } catch (e, st) {
      if (!current()) return;
      state = old == null
          ? AsyncError(e, st)
          : AsyncData(AdminUsersState(
              old.items, old.page, old.totalPages, old.totalElements,
              message: 'Không tải được trang tiếp theo. Hãy thử lại.'));
    }
  }

  void search(String keyword) {
    if (!_allowed(ref)) return;
    _debounce?.cancel();
    _token?.cancel();
    ++_generation;
    _pendingKeyword = keyword.trim();
    state = const AsyncLoading();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      final query = ref.read(adminUsersQueryProvider);
      final next =
          (keyword: _pendingKeyword ?? query.keyword, role: query.role);
      _pendingKeyword = null;
      if (next == query) {
        unawaited(refresh());
      } else {
        ref.read(adminUsersQueryProvider.notifier).state = next;
      }
    });
  }

  void role(String? value) {
    if (!_allowed(ref) || value != null && !adminUserRoles.contains(value)) {
      return;
    }
    final query = ref.read(adminUsersQueryProvider);
    final next = (keyword: _pendingKeyword ?? query.keyword, role: value);
    _pendingKeyword = null;
    _debounce?.cancel();
    _token?.cancel();
    ++_generation;
    if (next == query) {
      unawaited(refresh());
    } else {
      ref.read(adminUsersQueryProvider.notifier).state = next;
    }
  }

  Future<void> refresh() async {
    if (!_allowed(ref) || !ref.read(adminUsersForegroundProvider)) return;
    _debounce?.cancel();
    final query = ref.read(adminUsersQueryProvider);
    if (_pendingKeyword != null && _pendingKeyword != query.keyword) {
      ref.read(adminUsersQueryProvider.notifier).state =
          (keyword: _pendingKeyword!, role: query.role);
      _pendingKeyword = null;
      return;
    }
    final gen = ++_generation;
    state = const AsyncLoading();
    ready = _load(query, 0, gen);
    await ready;
  }

  Future<void> loadMore() async {
    final old = state.asData?.value;
    if (old == null || old.loadingMore || !old.hasNext || !_allowed(ref)) {
      return;
    }
    state = AsyncData(AdminUsersState(
        old.items, old.page, old.totalPages, old.totalElements,
        loadingMore: true));
    await _load(
        ref.read(adminUsersQueryProvider), old.page + 1, ++_generation, old);
  }
}

enum UserActionPhase { idle, submitting, confirmed, failed, blocked, unknown }

class UserAction {
  const UserAction(
      {this.phase = UserActionPhase.idle,
      this.message,
      this.fields = const {},
      this.readSerial = 0});
  final UserActionPhase phase;
  final String? message;
  final Map<String, String> fields;
  final int readSerial;
}

// Key0 is create; positive keys are existing account IDs. No passwords or
// request bodies retained. Actions outlive route disposal until session change.
final adminUserActionsProvider =
    NotifierProvider<AdminUserActions, Map<int, UserAction>>(
        AdminUserActions.new);

class AdminUserActions extends Notifier<Map<int, UserAction>> {
  int _generation = 0;
  final _tokens = <CancelToken>{};
  @override
  Map<int, UserAction> build() {
    ref.watch(authControllerProvider
        .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    _generation++;
    for (final t in _tokens) {
      t.cancel();
    }
    _tokens.clear();
    ref.onDispose(() {
      _generation++;
      for (final t in _tokens) {
        t.cancel();
      }
      _tokens.clear();
    });
    return const {};
  }

  UserAction action(int id) => state[id] ?? const UserAction();
  void _put(int id, UserAction value) =>
      state = Map.unmodifiable({...state, id: value});
  bool _free(int id) => ![
        UserActionPhase.submitting,
        UserActionPhase.unknown,
        UserActionPhase.blocked
      ].contains(action(id).phase);
  bool get canCreate => _allowed(ref) && _free(0);
  void prepareCreate() {
    if (canCreate) _put(0, const UserAction());
  }

  bool fresh(AdminUser user) =>
      _allowed(ref) &&
      (ref
              .read(adminUsersProvider)
              .asData
              ?.value
              ?.items
              .any((u) => identical(u, user)) ??
          false);
  bool canStatus(AdminUser user) =>
      fresh(user) &&
      user.canChangeStatus &&
      _free(user.id) &&
      !(user.id == ref.read(authControllerProvider).user?.id &&
          user.status == 'ACTIVE');
  bool canReconcile(int id) =>
      _allowed(ref) &&
      [UserActionPhase.unknown, UserActionPhase.blocked]
          .contains(action(id).phase) &&
      ref.read(adminUsersReadSerialProvider) > action(id).readSerial &&
      ref.read(adminUsersProvider).asData?.value != null &&
      (id == 0 ||
          ref
              .read(adminUsersProvider)
              .asData!
              .value!
              .items
              .any((u) => u.id == id));
  // Explicit operator acknowledgement after a fresh list; never inferred success.
  bool acknowledge(int id) {
    if (!canReconcile(id)) return false;
    _put(
        id,
        const UserAction(
            message:
                'Đã đối chiếu danh sách. Yêu cầu trước chưa được xác nhận; thao tác mới cần xác nhận riêng.'));
    return true;
  }

  Future<void> create(CreateAdminUser request) async {
    if (!canCreate) return;
    if (request.errors.isNotEmpty) {
      _put(
          0, UserAction(phase: UserActionPhase.failed, fields: request.errors));
      return;
    }
    await _submit(
        0,
        (token) => ref
            .read(adminUsersRepositoryProvider)
            .create(request, cancelToken: token));
  }

  Future<void> status(AdminUser user) async {
    if (!canStatus(user)) return;
    final target = user.status == 'ACTIVE' ? 'LOCKED' : 'ACTIVE';
    await _submit(
        user.id,
        (token) => ref
            .read(adminUsersRepositoryProvider)
            .status(user.id, target, cancelToken: token));
  }

  Future<void> _submit(
      int id, Future<AdminUser> Function(CancelToken) send) async {
    final gen = _generation, owner = ref.read(authControllerProvider).user!.id;
    final epoch = ref.read(apiClientProvider).session?.epoch;
    final serial = ref.read(adminUsersReadSerialProvider);
    final token = CancelToken();
    _tokens.add(token);
    bool current() =>
        gen == _generation &&
        _allowed(ref) &&
        ref.read(authControllerProvider).user?.id == owner &&
        ref.read(apiClientProvider).session?.epoch == epoch;
    _put(id, UserAction(phase: UserActionPhase.submitting, readSerial: serial));
    try {
      await send(token);
      if (!current()) return;
      _put(
          id,
          const UserAction(
              phase: UserActionPhase.confirmed,
              message:
                  'Backend đã xác nhận thay đổi. Danh sách đang được tải lại.'));
    } catch (e) {
      if (!current()) return;
      var phase = UserActionPhase.unknown;
      var message =
          'Kết quả chưa xác định. Tải lại và đối chiếu danh sách trước thao tác mới. '
          'Không tự gửi lại yêu cầu. ${id == 0 ? 'Tài khoản xuất hiện không chứng minh lần tạo trước đã thành công.' : 'Trạng thái hiện tại không xác nhận yêu cầu trước đã được xử lý.'}';
      final fields = <String, String>{};
      if (e is ServerException &&
          e.status >= 400 &&
          e.status < 500 &&
          e.status != 408) {
        phase = UserActionPhase.blocked;
        message = switch (e.status) {
          400 => 'Dữ liệu không hợp lệ. Kiểm tra các trường đã nhập.',
          401 => 'Phiên chưa được xác thực. Tải lại hoặc đăng nhập lại.',
          403 => 'Bạn không có quyền thay đổi tài khoản này.',
          404 => 'Không tìm thấy người dùng. Tải lại danh sách.',
          409 => e.code == 'EMAIL_ALREADY_EXISTS'
              ? 'Email đã được sử dụng.'
              : e.code == 'CANNOT_LOCK_SELF'
                  ? 'Không thể khóa tài khoản đang đăng nhập.'
                  : 'Dữ liệu đã thay đổi. Tải lại danh sách và xác nhận lại.',
          _ => 'Yêu cầu không được chấp nhận. Tải lại danh sách.',
        };
        if (id == 0 && (e.status == 400 || e.code == 'EMAIL_ALREADY_EXISTS')) {
          phase = UserActionPhase.failed;
          for (final key in e.errors.keys) {
            if (['fullName', 'email', 'phone', 'password', 'role']
                .contains(key)) {
              fields[key] = 'Trường này không hợp lệ. Vui lòng kiểm tra lại.';
            }
            if (key == 'passwordWithinByteLimit') {
              fields['password'] = 'Mật khẩu tối đa 72 byte UTF-8.';
            }
          }
          if (e.code == 'EMAIL_ALREADY_EXISTS') {
            fields['email'] = 'Email đã được sử dụng.';
          }
        }
      }
      _put(
          id,
          UserAction(
              phase: phase,
              message: message,
              fields: Map.unmodifiable(fields),
              readSerial: serial));
    } finally {
      _tokens.remove(token);
      if (current()) ref.read(adminUsersRevisionProvider.notifier).state++;
    }
  }
}

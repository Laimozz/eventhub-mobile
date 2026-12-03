import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/network/api_client.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/profile_repository_impl.dart';
import '../../domain/models/user_profile.dart';

class ProfileState {
  const ProfileState(this.profile,
      {this.busy = false,
      this.message,
      this.fields = const {},
      this.uncertain = false});
  final UserProfile? profile;
  final bool busy, uncertain;
  final String? message;
  final Map<String, String> fields;
}

final profileControllerProvider =
    NotifierProvider.autoDispose<ProfileController, AsyncValue<ProfileState?>>(
        ProfileController.new);

class ProfileController extends AutoDisposeNotifier<AsyncValue<ProfileState?>> {
  int _generation = 0;
  CancelToken? _token;
  bool _busy = false;
  Future<void> ready = Future.value();
  @override
  AsyncValue<ProfileState?> build() {
    final identity = ref.watch(authControllerProvider
        .select((a) => (a.isAuthenticated, a.user?.id, a.user?.role)));
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    final generation = ++_generation;
    _token?.cancel();
    _busy = false;
    ref.onDispose(() {
      _generation++;
      _token?.cancel();
    });
    if (!identity.$1 || !profileRole(identity.$3)) {
      ready = Future.value();
      return const AsyncData(null);
    }
    ready = Future.microtask(() async {
      if (generation == _generation) await _load(generation);
    });
    return const AsyncLoading();
  }

  bool _current(int gen, int? id, int? epoch) =>
      gen == _generation &&
      ref.read(authControllerProvider).isAuthenticated &&
      ref.read(authControllerProvider).user?.id == id &&
      ref.read(apiClientProvider).session?.epoch == epoch;
  Future<void> _load(int gen) async {
    final auth = ref.read(authControllerProvider);
    final epoch = ref.read(apiClientProvider).session?.epoch;
    try {
      final p = await ref
          .read(profileRepositoryProvider)
          .get(cancelToken: _token = CancelToken());
      if (!_current(gen, auth.user?.id, epoch)) return;
      if (p.user.id != auth.user?.id || p.user.role != auth.user?.role) {
        throw const FormatException('Profile identity mismatch');
      }
      state = AsyncData(ProfileState(p));
      if (epoch != null) {
        ref
            .read(authControllerProvider.notifier)
            .updateProfileIdentity(p.user, epoch);
      }
    } catch (e, st) {
      if (_current(gen, auth.user?.id, epoch)) state = AsyncError(e, st);
    }
  }

  Future<void> refresh() async {
    if (_busy || !profileRole(ref.read(authControllerProvider).user?.role)) {
      return;
    }
    _token?.cancel();
    final gen = ++_generation;
    state = const AsyncLoading();
    await _load(gen);
  }

  Future<bool> save(Map<String, String?> fields) async {
    final errors = <String, String>{};
    for (final key in ProfileValidation.fields) {
      final error = ProfileValidation.field(key, fields[key] ?? '');
      if (error != null) errors[key] = error;
    }
    if (errors.isNotEmpty) {
      _validation(errors);
      return false;
    }
    return _submit(fields: fields);
  }

  void clearFeedback() {
    final previous = state.valueOrNull;
    if (!_busy && previous != null && !previous.uncertain) {
      state = AsyncData(ProfileState(previous.profile));
    }
  }

  Future<bool> changePassword(
      String current, String next, String confirm) async {
    final errors = ProfileValidation.password(current, next, confirm);
    if (errors.isNotEmpty) {
      _validation(errors);
      return false;
    }
    return _submit(password: (current, next, confirm));
  }

  void _validation(Map<String, String> errors) {
    final previous = state.valueOrNull;
    if (!_busy && previous != null) {
      state = AsyncData(ProfileState(previous.profile,
          fields: errors, uncertain: previous.uncertain));
    }
  }

  Future<bool> _submit(
      {Map<String, String?>? fields,
      (String, String, String)? password}) async {
    final previous = state.valueOrNull;
    final auth = ref.read(authControllerProvider);
    if (_busy ||
        previous?.profile == null ||
        previous!.uncertain ||
        !auth.isAuthenticated ||
        previous.profile!.user.id != auth.user?.id) {
      return false;
    }
    final gen = _generation;
    final epoch = ref.read(apiClientProvider).session?.epoch;
    final keep = ref.keepAlive();
    final token = _token = CancelToken();
    _busy = true;
    state = AsyncData(ProfileState(previous.profile, busy: true));
    var saved = false;
    try {
      final repo = ref.read(profileRepositoryProvider);
      if (password != null) {
        await repo.changePassword(password.$1, password.$2, password.$3,
            cancelToken: token);
        if (!_current(gen, auth.user?.id, epoch)) return false;
        state = AsyncData(ProfileState(previous.profile,
            message: 'Đổi mật khẩu thành công.'));
      } else {
        final result = await repo.save(fields!, cancelToken: token);
        if (!_current(gen, auth.user?.id, epoch)) return false;
        if (result.user.id != auth.user?.id ||
            result.user.role != auth.user?.role) {
          throw const FormatException('Profile identity mismatch');
        }
        saved = true;
        final p = await repo.get(cancelToken: token);
        if (!_current(gen, auth.user?.id, epoch)) return false;
        if (p.user.id != auth.user?.id || p.user.role != auth.user?.role) {
          throw const FormatException('Profile identity mismatch');
        }
        if (epoch != null) {
          ref
              .read(authControllerProvider.notifier)
              .updateProfileIdentity(p.user, epoch);
        }
        state = AsyncData(ProfileState(p, message: 'Đã lưu hồ sơ.'));
      }
      return true;
    } catch (e) {
      if (!_current(gen, auth.user?.id, epoch)) return false;
      final known = !saved &&
          e is ServerException &&
          [400, 403, 404, 409, 422].contains(e.status);
      final errors = <String, String>{};
      var message = saved
          ? 'Đã gửi cập nhật nhưng chưa tải lại được hồ sơ. Hãy làm mới.'
          : 'Chưa xác định kết quả. Không tự gửi lại yêu cầu; hãy kiểm tra tài khoản.';
      if (known) {
        message = 'Không thể cập nhật. Vui lòng kiểm tra thông tin.';
        for (final key in e.errors.keys) {
          if ([
            ...ProfileValidation.fields,
            'currentPassword',
            'newPassword',
            'confirmPassword'
          ].contains(key)) {
            errors[key] = 'Thông tin không hợp lệ. Vui lòng kiểm tra lại.';
          }
        }
        if (e.status == 409) {
          message = 'Email đã được sử dụng.';
          errors['email'] = message;
        }
        if (e.status == 403) {
          message = 'Bạn không được phép thực hiện yêu cầu này.';
        }
        if (password != null &&
            e.status == 400 &&
            e.message == 'Mật khẩu hiện tại không chính xác') {
          message = 'Mật khẩu hiện tại không đúng';
          errors['currentPassword'] = message;
        }
      }
      state = AsyncData(ProfileState(previous.profile,
          message: message, fields: errors, uncertain: !known));
      return false;
    } finally {
      if (gen == _generation) _busy = false;
      keep.close();
    }
  }
}

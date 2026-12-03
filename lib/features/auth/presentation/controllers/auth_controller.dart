import 'package:dio/dio.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/auth_interceptor.dart';
import '../../../../core/errors/exceptions.dart';
import '../../data/auth_repository_impl.dart';
import '../../domain/models/user_role.dart';
import 'auth_form_state.dart';
import '../../domain/models/auth_state.dart';
import '../../domain/models/user.dart';
import '../../domain/models/logout_outcome.dart';

final logoutOutcomeProvider = StateProvider<LogoutOutcome?>((_) => null);

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);

/// Authentication presentation over the existing core session coordinator.
class AuthController extends Notifier<AuthState> {
  bool _submitting = false;
  bool _disposed = false;
  int _restoreRevision = 0;
  int _formGeneration = 0;
  Future<void>? _restoring;
  Future<LogoutOutcome>? _loggingOut;
  @override
  AuthState build() {
    ref.onDispose(() => _disposed = true);
    ref.listen(sessionInvalidatedEventProvider, (_, __) {
      _restoreRevision++;
      state = const AuthState.unauthenticated();
    });
    ref.listen(sessionExpiredEventProvider, (_, __) {
      _restoreRevision++;
      ref.invalidate(authFormStateProvider);
      state = const AuthState.unauthenticated();
    });
    ref.listen(sessionRecoveryEventProvider,
        (_, __) => state = const AuthState.recoveryRequired());
    // main starts restoreSession before runApp; no network side effects in build.
    return const AuthState.unauthenticated();
  }

  Future<void> restoreSession({bool retryStorage = false}) {
    if (_restoring != null) return _restoring!;
    if (_disposed ||
        _submitting ||
        _loggingOut != null ||
        state.isAuthenticated) {
      return Future.value();
    }
    if (ref.read(apiClientProvider).session?.blocked != false) {
      return Future.value();
    }
    final revision = ++_restoreRevision;
    state = const AuthState.initial();
    final done = Completer<void>();
    _restoring = done.future;
    unawaited(_restore(revision, retryStorage).whenComplete(() {
      _restoring = null;
      done.complete();
    }));
    return done.future;
  }

  Future<void> _restore(int revision, bool retryStorage) async {
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .restore(retryStorage: retryStorage);
      if (_disposed || revision != _restoreRevision) return;
      if (result == null) {
        state = const AuthState.unauthenticated();
      } else if (!acceptVerifiedUser(result.user,
          RequestOptions(path: '', extra: {sessionEpochKey: result.epoch}))) {
        state = const AuthState.unauthenticated();
      }
    } catch (error) {
      if (_disposed || revision != _restoreRevision) return;
      state = error is ServerException && error.status == 401 ||
              error is SessionChangedException
          ? const AuthState.unauthenticated()
          : const AuthState.recoveryRequired();
    }
  }

  Future<LogoutOutcome> logout() {
    if (_loggingOut != null) return _loggingOut!;
    if (_disposed) return Future.value(const LogoutOutcome());
    final done = Completer<LogoutOutcome>();
    _loggingOut = done.future;
    _restoreRevision++;
    _formGeneration++;
    // ApiClient reaches coordinator.logout synchronously: block and advance epoch
    // before returning to the UI; no await before this invalidation.
    final request = ref.read(authRepositoryProvider).logout();
    state = const AuthState.unauthenticated();
    ref.invalidate(authFormStateProvider);
    ref.read(logoutOutcomeProvider.notifier).state =
        const LogoutOutcome(busy: true);
    unawaited(_finishLogout(request).then((outcome) {
      _loggingOut = null;
      done.complete(outcome);
    }));
    return done.future;
  }

  Future<LogoutOutcome> _finishLogout(Future<void> request) async {
    var outcome =
        const LogoutOutcome(cookiesCleared: true, serverAcknowledged: true);
    try {
      await request;
    } catch (error) {
      var cleared = error is! SessionStorageException;
      if (!cleared && !_disposed) {
        // A retry may fail to load cookies for HTTP, yet its coordinator finally
        // successfully erases storage. Distinguish that from failed erasure.
        try {
          final session = ref.read(apiClientProvider).session!;
          cleared = await session.cookies.access((jar) async => (await jar
                  .loadForRequest(session.origin.resolve('/api/auth/refresh')))
              .isEmpty);
        } catch (_) {
          cleared = false;
        }
      }
      outcome = LogoutOutcome(cookiesCleared: cleared);
    }
    if (!_disposed) {
      // Storage recovery callbacks must not turn an explicitly logged-out session
      // back into a restorable identity; retry logout to erase failed storage.
      state = const AuthState.unauthenticated();
      ref.read(logoutOutcomeProvider.notifier).state = outcome;
    }
    return outcome;
  }

  /// Future repository consumers must pass the actual verified response's
  /// requestOptions, not an epoch captured before starting a login transition.
  bool acceptVerifiedUser(User user, RequestOptions source) {
    final session = ref.read(apiClientProvider).session;
    if (session == null || session.blocked || !session.current(source)) {
      return false;
    }
    state = AuthState.authenticated(user);
    return true;
  }

  void clearFeedback() {
    if (!_submitting) {
      ref.read(authFormStateProvider.notifier).state = const AuthFormState();
    }
  }

  /// Profile may refresh display fields only within the same authenticated epoch.
  bool updateProfileIdentity(User user, int epoch) {
    final session = ref.read(apiClientProvider).session;
    if (_disposed ||
        !state.isAuthenticated ||
        state.user?.id != user.id ||
        state.user?.role != user.role ||
        session == null ||
        session.blocked ||
        session.epoch != epoch) {
      return false;
    }
    state = AuthState.authenticated(user);
    return true;
  }

  Future<bool> login({required String email, required String password}) =>
      _submit(AuthForm.login, () async {
        final result = await ref
            .read(authRepositoryProvider)
            .login(email: email, password: password);
        if (_disposed) return false;
        return acceptVerifiedUser(result.user,
            RequestOptions(path: '', extra: {sessionEpochKey: result.epoch}));
      });

  Future<bool> register(
          {required String email,
          required String password,
          required String fullName,
          required UserRole role,
          String? phone}) =>
      _submit(AuthForm.register, () async {
        final session = ref.read(apiClientProvider).session;
        final epoch = session?.epoch;
        await ref.read(authRepositoryProvider).register(
            email: email,
            password: password,
            fullName: fullName,
            role: role,
            phone: phone);
        // Registration must not navigate on a stale completion either.
        return !_disposed &&
            session != null &&
            session.current(
                RequestOptions(path: '', extra: {sessionEpochKey: epoch}));
      });

  Future<bool> _submit(AuthForm form, Future<bool> Function() action) async {
    if (_submitting || _disposed || _loggingOut != null) return false;
    _restoreRevision++;
    final generation = _formGeneration;
    ref.read(logoutOutcomeProvider.notifier).state = null;
    _submitting = true;
    ref.read(authFormStateProvider.notifier).state =
        AuthFormState(form: form, busy: true);
    try {
      final accepted = await action();
      if (!_disposed && generation == _formGeneration) {
        ref.read(authFormStateProvider.notifier).state = AuthFormState(
            form: form,
            message: accepted ? null : 'Phiên đã thay đổi. Vui lòng thử lại.');
      }
      return accepted;
    } catch (error) {
      if (!_disposed && generation == _formGeneration) {
        ref.read(authFormStateProvider.notifier).state = _feedback(form, error);
      }
      return false;
    } finally {
      _submitting = false;
    }
  }

  AuthFormState _feedback(AuthForm form, Object error) {
    var message = 'Không thể hoàn tất yêu cầu. Vui lòng thử lại.';
    final fields = <String, String>{};
    if (error is ServerException) {
      if (error.status == 401) {
        message = 'Email hoặc mật khẩu không chính xác';
      } else if (form == AuthForm.register && error.status == 409) {
        message = 'Email đã được sử dụng';
        fields['email'] = message;
      } else if (error.status == 400) {
        message = 'Vui lòng kiểm tra thông tin đã nhập.';
        for (final key in error.errors.keys) {
          // Never echo arbitrary server content or submitted secrets.
          final field = key == 'passwordWithinByteLimit' ? 'password' : key;
          if (const {'email', 'password', 'fullName', 'phone', 'role'}
              .contains(field)) {
            fields[field] = 'Thông tin không hợp lệ. Vui lòng kiểm tra lại.';
          }
        }
      } else if (error.status >= 500) {
        message = 'Dịch vụ tạm thời gián đoạn. Vui lòng thử lại sau.';
      } else if (error.status == 403) {
        message = 'Yêu cầu không được phép. Vui lòng thử lại.';
      }
    } else if (error is NetworkException) {
      message = error.kind == NetworkFailureKind.invalidResponse
          ? 'Phản hồi không hợp lệ. Vui lòng thử lại.'
          : 'Không thể kết nối. Kiểm tra mạng và thử lại.';
    } else if (error is SessionChangedException ||
        error is SessionStorageException) {
      message = (error as AppException).message;
    }
    return AuthFormState(
        form: form, message: message, fields: Map.unmodifiable(fields));
  }
}

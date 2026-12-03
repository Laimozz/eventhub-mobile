import 'user.dart';

enum AuthStatus { initial, authenticated, unauthenticated, recoveryRequired }

class AuthState {
  const AuthState.initial()
      : status = AuthStatus.initial,
        user = null;
  const AuthState.unauthenticated()
      : status = AuthStatus.unauthenticated,
        user = null;
  const AuthState.recoveryRequired()
      : status = AuthStatus.recoveryRequired,
        user = null;
  const AuthState.authenticated(User this.user)
      : status = AuthStatus.authenticated;
  final AuthStatus status;
  final User? user;
  bool get isAuthenticated =>
      status == AuthStatus.authenticated && user != null;
}

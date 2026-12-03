import '../models/user.dart';
import '../models/user_role.dart';

/// Epoch comes from the completed transport request, never from a pre-login read.
class LoginResult {
  const LoginResult(this.user, this.epoch);
  final User user;
  final int epoch;
}

abstract interface class AuthRepository {
  Future<LoginResult?> restore({bool retryStorage = false});
  Future<void> logout();
  Future<LoginResult> login({required String email, required String password});
  Future<void> register(
      {required String email,
      required String password,
      required String fullName,
      required UserRole role,
      String? phone});
}

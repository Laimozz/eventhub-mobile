import 'user_role.dart';

/// Verified UserResponse identity. Profile's UserDetailDto is a separate model.
class User {
  const User(
      {required this.id,
      required this.role,
      this.email = '',
      this.fullName = '',
      this.phone,
      this.avatarUrl});
  final int id;
  final UserRole role;
  final String email;
  final String fullName;
  final String? phone;
  final String? avatarUrl;

  factory User.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! int ||
        (value['id'] as int) <= 0 ||
        value['email'] is! String ||
        value['fullName'] is! String ||
        value['role'] is! String ||
        (value['phone'] != null && value['phone'] is! String) ||
        (value['avatarUrl'] != null && value['avatarUrl'] is! String)) {
      throw const FormatException('Invalid UserResponse');
    }
    return User(
        id: value['id'] as int,
        role: UserRole.fromWire(value['role'] as String),
        email: value['email'] as String,
        fullName: value['fullName'] as String,
        phone: value['phone'] as String?,
        avatarUrl: value['avatarUrl'] as String?);
  }
}

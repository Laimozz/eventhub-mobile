import '../../../auth/domain/models/user.dart';
import '../../../auth/domain/models/user_role.dart';

class UserProfile {
  const UserProfile(this.user,
      {this.status,
      this.dateOfBirth,
      this.gender,
      this.city,
      this.preferredCategories});
  final User user;
  final String? status, dateOfBirth, gender, city, preferredCategories;
  factory UserProfile.fromJson(Object? value) {
    final user = User.fromJson(value);
    final j = value! as Map<String, dynamic>;
    for (final key in [
      'status',
      'dateOfBirth',
      'gender',
      'city',
      'preferredCategories'
    ]) {
      if (j[key] != null && j[key] is! String) {
        throw const FormatException('Invalid profile');
      }
    }
    if (j['dateOfBirth'] != null &&
        ProfileValidation.date(j['dateOfBirth'] as String, past: false) !=
            null) {
      throw const FormatException('Invalid date');
    }
    return UserProfile(user,
        status: j['status'] as String?,
        dateOfBirth: j['dateOfBirth'] as String?,
        gender: j['gender'] as String?,
        city: j['city'] as String?,
        preferredCategories: j['preferredCategories'] as String?);
  }
  Map<String, String?> get editable => {
        'fullName': user.fullName,
        'email': user.email,
        'phone': user.phone,
        'dateOfBirth': dateOfBirth,
        'gender': gender,
        'city': city,
        'preferredCategories': preferredCategories
      };
}

bool profileRole(UserRole? role) => const [
      UserRole.admin,
      UserRole.customer,
      UserRole.staff,
      UserRole.organizer
    ].contains(role);

abstract final class ProfileValidation {
  static const fields = [
    'fullName',
    'email',
    'phone',
    'dateOfBirth',
    'gender',
    'city',
    'preferredCategories'
  ];
  static String phone(String value) =>
      value.trim().replaceAll(RegExp(r'[\s.\-]+'), '');
  static String? field(String key, String value) {
    final v = value.trim();
    return switch (key) {
      'fullName' => v.isEmpty || v.length > 255
          ? 'Họ tên bắt buộc, tối đa 255 ký tự'
          : null,
      'email' => v.length > 255 ||
              !RegExp(r'^[A-Za-z0-9+_.-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$')
                  .hasMatch(v)
          ? 'Email không hợp lệ'
          : null,
      'phone' => !RegExp(r'^(?:\+84|0)[35789][0-9]{8}$').hasMatch(phone(v))
          ? 'Số điện thoại Việt Nam không hợp lệ'
          : null,
      'dateOfBirth' => date(v),
      'gender' => v.length > 20 ? 'Tối đa 20 ký tự' : null,
      'city' => v.length > 100 ? 'Tối đa 100 ký tự' : null,
      'preferredCategories' => v.length > 255 ? 'Tối đa 255 ký tự' : null,
      _ => null,
    };
  }

  static String? date(String v, {bool past = true}) {
    if (v.isEmpty) return null;
    final d = DateTime.tryParse(v);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v) ||
        d == null ||
        d.toIso8601String().substring(0, 10) != v) {
      return 'Dùng ngày hợp lệ YYYY-MM-DD';
    }
    final now = DateTime.now();
    if (past && !d.isBefore(DateTime(now.year, now.month, now.day))) {
      return 'Ngày sinh phải trước hôm nay';
    }
    return null;
  }

  static Map<String, String> password(
          String current, String next, String confirm) =>
      {
        if (current.trim().isEmpty)
          'currentPassword': 'Vui lòng nhập mật khẩu hiện tại',
        if (next.length < 8 ||
            next.length > 72 ||
            !RegExp(r'^(?=.*[a-z])(?=.*[A-Z])(?=.*[0-9])(?=.*[^A-Za-z0-9]).{8,72}$')
                .hasMatch(next))
          'newPassword':
              'Mật khẩu 8–72 ký tự, có chữ hoa, chữ thường, số và ký tự đặc biệt'
        else if (current == next)
          'newPassword': 'Mật khẩu mới phải khác mật khẩu hiện tại',
        if (confirm.isEmpty || confirm != next)
          'confirmPassword': 'Xác nhận mật khẩu không khớp',
      };
}

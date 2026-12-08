import 'dart:convert';
import '../../../../../core/network/lossless_money_json.dart';

const adminUserRoles = ['CUSTOMER', 'ORGANIZER', 'STAFF', 'ADMIN'];
const creatableUserRoles = ['CUSTOMER', 'ORGANIZER'];
String adminRoleLabel(String role) => switch (role) {
      'CUSTOMER' => 'Khách hàng',
      'ORGANIZER' => 'Ban tổ chức',
      'STAFF' => 'Nhân viên',
      'ADMIN' => 'Quản trị viên',
      _ => role,
    };
Map<String, dynamic> userObject(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Invalid user object');
  }
  return value;
}

int _int(Object? value, {int min = 0}) {
  if (value is! int || value < min || value > 2147483647) {
    throw const FormatException('Invalid user integer');
  }
  return value;
}

String _string(Object? value) {
  if (value is! String || value.isEmpty) {
    throw const FormatException('Invalid user string');
  }
  return value;
}

String? _optional(Object? value) {
  if (value == null) return null;
  if (value is! String) throw const FormatException('Invalid user string');
  return value;
}

class AdminUser {
  AdminUser.fromJson(Map<String, dynamic> j)
      : id = _int(j['id'], min: 1),
        fullName = _optional(j['fullName']),
        email = _string(j['email']),
        phone = _optional(j['phone']),
        role = _string(j['role']),
        status = _string(j['status']);
  final int id;
  final String? fullName, phone;
  final String email, role, status;
  String get name =>
      fullName?.trim().isNotEmpty == true ? fullName! : 'Chưa có tên';
  bool get canChangeStatus => status == 'ACTIVE' || status == 'LOCKED';
  String get statusLabel => switch (status) {
        'ACTIVE' => 'Hoạt động',
        'LOCKED' => 'Đã khóa',
        _ => status
      };
}

class AdminUsersPage {
  AdminUsersPage.fromJson(Map<String, dynamic> j)
      : page = _int(j['page']),
        pageSize = _int(j['pageSize'], min: 1),
        totalPages = _int(j['totalPages']),
        totalElements = _total(j['totalElements']),
        items = List.unmodifiable((j['items'] as List)
            .map((v) => AdminUser.fromJson(userObject(v)))) {
    if (pageSize > 100 || items.length > pageSize) {
      throw const FormatException('Invalid users page');
    }
  }
  final int page, pageSize, totalPages;
  final BigInt totalElements;
  final List<AdminUser> items;
  static BigInt _total(Object? value) {
    final text = value is int
        ? '$value'
        : value is JsonNumber
            ? value.lexeme
            : '';
    if (!RegExp(r'^\d+$').hasMatch(text)) {
      throw const FormatException('Invalid users total');
    }
    return BigInt.parse(text);
  }
}

/// Matches server field bounds; password is deliberately never trimmed.
String? adminUserFieldError(String field, String value) {
  final text = field == 'password' ? value : value.trim();
  if (text.trim().isEmpty) return 'Vui lòng nhập trường này.';
  if (field == 'password') {
    if (text.length < 8 || text.length > 72 || utf8.encode(text).length > 72) {
      return 'Mật khẩu từ 8–72 ký tự và tối đa 72 byte UTF-8.';
    }
  } else {
    final max = field == 'phone' ? 20 : 255;
    if (text.length > max) return 'Tối đa $max ký tự.';
    if (field == 'email' && !RegExp(r'^[^\s@]+@[^\s@]+$').hasMatch(text)) {
      return 'Email không hợp lệ.';
    }
  }
  return null;
}

/// Request-local only; never retained by a provider, route, draft or log.
class CreateAdminUser {
  CreateAdminUser(
      {required String fullName,
      required String email,
      required String phone,
      required this.password,
      required this.role})
      : fullName = fullName.trim(),
        email = email.trim().toLowerCase(),
        phone = phone.trim();
  final String fullName, email, phone, password, role;
  Map<String, String> get errors => {
        for (final field in ['fullName', 'email', 'phone', 'password'])
          if (adminUserFieldError(field, body[field]!) case final String error)
            field: error,
        if (!creatableUserRoles.contains(role))
          'role': 'Chỉ tạo Khách hàng hoặc Ban tổ chức.',
      };
  Map<String, String> get body => {
        'fullName': fullName,
        'email': email,
        'phone': phone,
        'password': password,
        'role': role
      };
  @override
  String toString() => 'CreateAdminUser[REDACTED]';
}

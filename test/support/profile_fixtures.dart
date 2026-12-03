import 'package:dio/dio.dart';
import 'package:eventhub_mobile/features/profile/domain/models/user_profile.dart';
import 'package:eventhub_mobile/features/profile/domain/repositories/profile_repository.dart';

Map<String, dynamic> profileJson(
        {int id = 1,
        String name = 'Nguyễn Minh An',
        String role = 'CUSTOMER'}) =>
    {
      'id': id,
      'fullName': name,
      'email': 'qa@example.test',
      'phone': '0908123456',
      'role': role,
      'status': 'ACTIVE',
      'dateOfBirth': '1996-08-15',
      'gender': 'Nam',
      'avatarUrl': null,
      'city': 'Hà Nội',
      'preferredCategories': 'Âm nhạc'
    };

class FakeProfile implements ProfileRepository {
  Future<UserProfile> Function()? fetch;
  Future<UserProfile> Function(Map<String, String?>)? write;
  Future<void> Function()? password;
  int gets = 0, saves = 0, passwords = 0;
  Map<String, String?>? lastFields;
  List<String>? lastPassword;
  UserProfile value = UserProfile.fromJson(profileJson());
  @override
  Future<UserProfile> get({CancelToken? cancelToken}) async {
    gets++;
    return fetch == null ? value : await fetch!();
  }

  @override
  Future<UserProfile> save(Map<String, String?> fields,
      {CancelToken? cancelToken}) async {
    saves++;
    lastFields = fields;
    return write == null ? value : await write!(fields);
  }

  @override
  Future<void> changePassword(String current, String next, String confirm,
      {CancelToken? cancelToken}) async {
    passwords++;
    lastPassword = [current, next, confirm];
    await password?.call();
  }
}

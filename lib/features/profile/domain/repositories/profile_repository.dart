import 'package:dio/dio.dart';
import '../models/user_profile.dart';

abstract interface class ProfileRepository {
  Future<UserProfile> get({CancelToken? cancelToken});
  Future<UserProfile> save(Map<String, String?> fields,
      {CancelToken? cancelToken});
  Future<void> changePassword(String current, String next, String confirm,
      {CancelToken? cancelToken});
}

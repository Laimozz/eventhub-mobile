import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../domain/models/user_profile.dart';
import '../domain/repositories/profile_repository.dart';
export '../domain/repositories/profile_repository.dart';

final profileRepositoryProvider = Provider<ProfileRepository>(
    (ref) => ProfileRepositoryImpl(ref.watch(apiClientProvider)));

class ProfileRepositoryImpl implements ProfileRepository {
  const ProfileRepositoryImpl(this.client);
  final ApiClient client;
  UserProfile _profile(Response<Object?> r) {
    if (r.statusCode != 200) throw const FormatException('Unconfirmed profile');
    return UserProfile.fromJson(r.data);
  }

  @override
  Future<UserProfile> get({CancelToken? cancelToken}) async => _profile(
      await client.request<Object?>('/api/users/me', cancelToken: cancelToken));
  @override
  Future<UserProfile> save(Map<String, String?> fields,
          {CancelToken? cancelToken}) async =>
      _profile(await client.request<Object?>('/api/users/me',
          method: 'PUT',
          data: {for (final key in ProfileValidation.fields) key: fields[key]},
          cancelToken: cancelToken,
          retryOnUnauthorized: false));
  @override
  Future<void> changePassword(String current, String next, String confirm,
      {CancelToken? cancelToken}) async {
    final r = await client.request<Object?>('/api/users/me/password',
        method: 'PUT',
        data: {
          'currentPassword': current,
          'newPassword': next,
          'confirmPassword': confirm
        },
        cancelToken: cancelToken,
        retryOnUnauthorized: false);
    if (r.statusCode != 200 ||
        r.data is! Map<String, dynamic> ||
        (r.data! as Map<String, dynamic>)['message'] is! String) {
      throw const FormatException('Unconfirmed password change');
    }
  }
}

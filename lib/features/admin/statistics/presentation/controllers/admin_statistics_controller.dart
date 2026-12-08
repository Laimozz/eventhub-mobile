import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../core/errors/exceptions.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/admin_statistics_repository_impl.dart';
import '../../domain/admin_statistics_repository.dart';
import '../../domain/models/admin_statistics.dart';

final statisticsForegroundProvider =
    StateProvider.autoDispose<bool>((_) => true);

// FutureProvider owns each generation: dependency changes/disposal cancel reads
// and discard old completions. No account data is retained in a global cache.
Future<T?> _load<T>(Ref ref,
    Future<T> Function(AdminStatisticsRepository, CancelToken) fetch) async {
  final auth = ref.watch(authControllerProvider
      .select((s) => (s.isAuthenticated, s.user?.id, s.user?.role)));
  ref.watch(sessionInvalidatedEventProvider);
  ref.watch(sessionExpiredEventProvider);
  ref.watch(sessionRecoveryEventProvider);
  final foreground = ref.watch(statisticsForegroundProvider);
  final client = ref.watch(apiClientProvider);
  if (!foreground ||
      !auth.$1 ||
      auth.$3 != UserRole.admin ||
      client.session?.blocked == true) {
    return null;
  }
  final epoch = client.session?.epoch;
  final token = CancelToken();
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    token.cancel();
  });
  final result =
      await fetch(ref.watch(adminStatisticsRepositoryProvider), token);
  if (disposed) throw const SessionChangedException();
  final current = ref.read(authControllerProvider);
  if (!current.isAuthenticated ||
      current.user?.id != auth.$2 ||
      current.user?.role != UserRole.admin ||
      client.session?.epoch != epoch ||
      client.session?.blocked == true) {
    throw const SessionChangedException();
  }
  return result;
}

final adminOverviewProvider = FutureProvider.autoDispose<AdminOverview?>(
    (ref) => _load(ref, (repo, token) => repo.overview(cancelToken: token)));
final adminMonthlyProvider = FutureProvider.autoDispose
    .family<List<AdminMonthlyStatistic>?, int>((ref, months) =>
        _load(ref, (repo, token) => repo.monthly(months, cancelToken: token)));
final adminStatusesProvider =
    FutureProvider.autoDispose<List<AdminStatusStatistic>?>((ref) =>
        _load(ref, (repo, token) => repo.statuses(cancelToken: token)));
final adminCategoriesProvider =
    FutureProvider.autoDispose<List<AdminCategoryStatistic>?>((ref) =>
        _load(ref, (repo, token) => repo.categories(cancelToken: token)));

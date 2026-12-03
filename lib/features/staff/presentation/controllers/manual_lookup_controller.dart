import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/staff_repository_impl.dart';
import '../../domain/models/staff_event_detail.dart';
import '../../domain/models/staff_ticket_item.dart';

class ManualLookupData {
  const ManualLookupData(this.page, this.customers, this.types);
  final StaffTicketPage page;
  final List<StaffCustomer> customers;
  final List<StaffTicketType> types;
}

final manualLookupControllerProvider = AsyncNotifierProvider.autoDispose
    .family<ManualLookupController, ManualLookupData?, int>(
        ManualLookupController.new);

class ManualLookupController
    extends AutoDisposeFamilyAsyncNotifier<ManualLookupData?, int> {
  int _generation = 0;
  CancelToken? _token;
  StaffTicketFilter filter = const StaffTicketFilter();
  @override
  Future<ManualLookupData?> build(int arg) {
    validateStaffEventId(arg);
    state = const AsyncLoading();
    final auth = ref.watch(authControllerProvider);
    ref.watch(sessionInvalidatedEventProvider);
    ref.watch(sessionExpiredEventProvider);
    ref.watch(sessionRecoveryEventProvider);
    _generation++;
    _token?.cancel();
    filter = const StaffTicketFilter();
    ref.onDispose(() {
      _generation++;
      _token?.cancel();
    });
    if (!auth.isAuthenticated || auth.user?.role != UserRole.staff) {
      return Future.value(null);
    }
    return _fetch(filter);
  }

  Future<ManualLookupData> _fetch(StaffTicketFilter f) async {
    final token = _token = CancelToken();
    final repo = ref.read(staffRepositoryProvider);
    final values = await Future.wait<Object>([
      repo.tickets(arg, f, cancelToken: token),
      repo.customers(arg, cancelToken: token),
      repo.ticketTypes(arg, cancelToken: token)
    ]);
    if (token.isCancelled) throw const SessionChangedException();
    return ManualLookupData(values[0] as StaffTicketPage,
        values[1] as List<StaffCustomer>, values[2] as List<StaffTicketType>);
  }

  Future<void> load(StaffTicketFilter next) async {
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthenticated || auth.user?.role != UserRole.staff) return;
    final generation = ++_generation;
    _token?.cancel();
    filter = next;
    state = const AsyncLoading();
    final result = await AsyncValue.guard(() => _fetch(next));
    if (generation == _generation &&
        identical(auth, ref.read(authControllerProvider))) {
      state = result;
    }
  }

  Future<void> refresh() => load(filter);
  Future<void> filters({int? customerId, int? ticketTypeId, String? status}) =>
      load(StaffTicketFilter(
          customerId: customerId, ticketTypeId: ticketTypeId, status: status));
  Future<void> page(int page) => load(StaffTicketFilter(
      customerId: filter.customerId,
      ticketTypeId: filter.ticketTypeId,
      status: filter.status,
      page: page));
}

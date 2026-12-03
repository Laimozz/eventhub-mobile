import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../domain/models/electronic_ticket.dart';
import '../domain/repositories/ticket_repository.dart';
import 'ticket_api_service.dart';

final ticketRepositoryProvider = Provider<TicketRepository>((ref) =>
    TicketRepositoryImpl(TicketApiService(ref.watch(apiClientProvider))));

class TicketRepositoryImpl implements TicketRepository {
  const TicketRepositoryImpl(this.api);
  final TicketApiService api;
  @override
  Future<TicketPage> list(
          {int page = 0,
          TicketFilter filter = TicketFilter.valid,
          int? bookingId,
          CancelToken? cancelToken}) async =>
      TicketPage.fromJson(ticketObject(await api.list(
          page: page,
          filter: filter,
          bookingId: bookingId,
          cancelToken: cancelToken)));
}

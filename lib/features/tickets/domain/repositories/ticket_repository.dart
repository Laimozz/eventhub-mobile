import 'package:dio/dio.dart';
import '../models/electronic_ticket.dart';

abstract interface class TicketRepository {
  Future<TicketPage> list(
      {int page = 0,
      TicketFilter filter = TicketFilter.valid,
      int? bookingId,
      CancelToken? cancelToken});
}

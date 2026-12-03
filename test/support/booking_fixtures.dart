import 'package:dio/dio.dart';
import 'package:eventhub_mobile/features/booking/domain/models/ticket_selection_item.dart';
import 'package:eventhub_mobile/features/booking/domain/repositories/booking_repository.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'package:eventhub_mobile/features/booking/domain/models/ticket_selection_item.dart'
    as models;
import 'package:eventhub_mobile/core/errors/exceptions.dart';

final bookingNow = DateTime.utc(2026, 11, 26);
Map<String, dynamic> bookingTicketMap(
        {int id = 7,
        int stock = 5,
        int price = 120000,
        bool bookable = true}) =>
    {
      'id': id,
      'name': 'Ticket $id',
      'description': 'Admission',
      'imageUrl': null,
      'price': price,
      'currency': 'VND',
      'remainingQuantity': stock,
      'bookable': bookable,
      'saleStartTime': '2026-11-01T00:00:00',
      'saleEndTime': '2026-12-01T00:00:00',
    };
BookingTicketType bookingTicket(
        {int id = 7,
        int stock = 5,
        int price = 120000,
        bool bookable = true}) =>
    BookingTicketType.fromJson(bookingTicketMap(
        id: id, stock: stock, price: price, bookable: bookable));

class FixtureBookingRepository implements BookingRepository {
  Future<BookingDetail> Function(models.BookingDraft)? create;
  Future<BookingDetail> Function(int)? detail;
  Future<BookingHistoryPage> Function(int)? history;
  int createCalls = 0, detailCalls = 0, historyCalls = 0;
  @override
  Future<BookingDetail> createBooking(models.BookingDraft draft) async {
    createCalls++;
    if (create != null) return create!(draft);
    throw StateError('Unexpected booking creation');
  }

  @override
  Future<BookingDetail> getBooking(int id, {CancelToken? cancelToken}) async {
    detailCalls++;
    if (detail != null) return detail!(id);
    throw ServerException(status: 404, message: 'Fixture booking missing');
  }

  @override
  Future<BookingHistoryPage> getHistory(
      {int page = 0, CancelToken? cancelToken}) async {
    historyCalls++;
    if (history != null) return history!(page);
    return BookingHistoryPage.fromJson({
      'items': [],
      'page': page,
      'totalPages': 0,
      'size': 20,
      'totalElements': 0
    });
  }

  List<BookingTicketType> tickets = [];
  Future<List<BookingTicketType>> Function(int)? fetch;
  final calls = <int>[];
  @override
  Future<List<BookingTicketType>> getTicketTypes(int eventId) async {
    calls.add(eventId);
    return fetch == null ? tickets : fetch!(eventId);
  }
}

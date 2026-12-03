import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import 'booking_fixtures.dart';

Map<String, dynamic> bookingDetailMap(
        {int id = 73,
        int eventId = 42,
        String status = 'PENDING',
        String total = '120000',
        DateTime? expiry,
        DateTime? confirmation}) =>
    {
      'id': id,
      'status': status,
      'currency': 'VND',
      'totalAmount': JsonNumber(total),
      'createdAt': bookingNow.toIso8601String(),
      'expiredAt': (expiry ?? bookingNow.add(const Duration(minutes: 5)))
          .toIso8601String(),
      'paymentConfirmationDeadline': confirmation?.toIso8601String(),
      'event': {
        'id': eventId,
        'name': 'QA Event $eventId',
        'thumbnailImageUrl': null,
        'status': 'APPROVED',
        'startTime': '2026-12-01T00:00:00',
        'endTime': '2026-12-01T02:00:00',
        'city': 'QA',
        'address': 'QA'
      },
      'items': [
        {
          'id': 1,
          'ticketTypeId': 7,
          'ticketTypeName': 'Ticket 7',
          'quantity': 1,
          'unitPrice': JsonNumber(total),
          'subtotal': JsonNumber(total),
          'tickets': []
        }
      ],
      'payments': [],
    };
BookingDetail bookingDetail(
        {int id = 73,
        String status = 'PENDING',
        String total = '120000',
        DateTime? expiry,
        DateTime? confirmation}) =>
    BookingDetail.fromJson(bookingDetailMap(
        id: id,
        status: status,
        total: total,
        expiry: expiry,
        confirmation: confirmation));

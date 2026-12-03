import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/network/lossless_money_json.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/features/tickets/data/ticket_api_service.dart';
import 'package:eventhub_mobile/features/tickets/data/ticket_repository_impl.dart';
import 'package:eventhub_mobile/features/tickets/domain/models/electronic_ticket.dart';
import '../../support/ticket_fixtures.dart';
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  TicketRepositoryImpl repository(FakeAdapter adapter) {
    final client = ApiClient(
        baseUrl: 'https://api.test',
        cookieJar: CookieJar(),
        adapter: adapter,
        enableSession: false);
    addTearDown(client.close);
    return TicketRepositoryImpl(TicketApiService(client));
  }

  test('real decoder preserves decimal and sends only supported GET filters',
      () async {
    final adapter = FakeAdapter((_) async => response(
        encodeLosslessJson({
          'items': [
            electronicTicketJson()
              ..['unitPrice'] = JsonNumber('90071992547409.25')
          ],
          'page': 1,
          'size': 20,
          'totalElements': 21,
          'totalPages': 2
        }),
        200));
    final repo = repository(adapter);
    final page =
        await repo.list(page: 1, filter: TicketFilter.used, bookingId: 73);
    expect(page.items.single.unitPrice.minorUnits,
        BigInt.parse('9007199254740925'));
    expect(adapter.requests.single.uri.path, '/api/tickets');
    expect(adapter.requests.single.queryParameters,
        {'page': 1, 'size': 20, 'status': 'USED', 'bookingId': 73});
    await repo.list(filter: TicketFilter.all);
    expect(
        adapter.requests.last.queryParameters.containsKey('status'), isFalse);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });
  for (final status in [400, 401, 403, 404, 500]) {
    test('HTTP $status preserved without mutations', () async {
      final adapter = FakeAdapter((_) async => response('{}', status));
      await expectLater(
          repository(adapter).list(),
          throwsA(isA<ServerException>()
              .having((e) => e.status, 'status', status)));
      expect(adapter.requests.map((r) => r.method), ['GET']);
    });
  }
}

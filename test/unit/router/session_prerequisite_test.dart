import 'package:eventhub_mobile/core/network/api_endpoints.dart';
import 'package:flutter_test/flutter_test.dart';

import '../core/auth_interceptor_test.dart' show makeClient, rotated;
import '../core/network_error_test.dart' show FakeAdapter, response;

void main() {
  test('TASK-005 prerequisite: queued login cannot reopen session after logout',
      () async {
    final client = makeClient(FakeAdapter((request) async {
      if (request.path == ApiEndpoints.login) return rotated('fixture');
      return response('', 204);
    }));

    // Deliberately do not yield between the two user intents. The existing
    // in-flight-login test waits until the login adapter has already started.
    final login = client.request<Object?>(ApiEndpoints.login, method: 'POST');
    final logout = client.request<Object?>(ApiEndpoints.logout, method: 'POST');
    // A superseded login may either finish or be rejected; logout must win.
    await login.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    await logout;

    expect(client.session!.blocked, isTrue,
        reason: 'Completed logout must keep private requests blocked; an older '
            'queued login must not reopen the session used by route guards.');
  });
}

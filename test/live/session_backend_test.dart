import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/config/env_config.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import '../unit/core/auth_interceptor_test.dart' show MemorySecureBackend;

class _RealHttp extends HttpOverrides {}

void main() {
  const enabled = bool.fromEnvironment('RUN_BACKEND_SESSION');
  test(
      'live restore, access-only validation, rotation, logout revocation and re-login',
      () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final base = EnvConfig.apiBaseUrl;
      expect(base == 'http://127.0.0.1:8080' || base == 'http://localhost:8080',
          isTrue);
      final storage = MemorySecureBackend();
      final random = Random.secure();
      final run =
          '${DateTime.now().microsecondsSinceEpoch}-${random.nextInt(1000000)}';
      final email = 'task007-$run@example.test';
      final password =
          List.generate(32, (_) => String.fromCharCode(33 + random.nextInt(90)))
              .join();
      (ApiClient, ProviderContainer) create(MemorySecureBackend backend) {
        late ProviderContainer container;
        final client = ApiClient(
            baseUrl: base,
            secureStorage: backend,
            onSessionInvalidated: () => container
                .read(sessionInvalidatedEventProvider.notifier)
                .state++,
            onSessionExpired: () =>
                container.read(sessionExpiredEventProvider.notifier).state++,
            onSessionRecovery: () =>
                container.read(sessionRecoveryEventProvider.notifier).state++);
        container = ProviderContainer(
            overrides: [apiClientProvider.overrideWithValue(client)]);
        addTearDown(container.dispose);
        addTearDown(client.close);
        return (client, container);
      }

      Future<List<Cookie>> saved(ApiClient client) =>
          client.session!.cookies.access(
              (jar) => jar.loadForRequest(Uri.parse('$base/api/auth/refresh')));
      final (original, first) = create(storage);
      final auth = first.read(authControllerProvider.notifier);
      expect(
          await auth.register(
              email: email,
              password: password,
              fullName: 'TASK007 disposable lifecycle',
              role: UserRole.customer),
          isTrue);
      expect(first.read(authControllerProvider).isAuthenticated, isFalse);
      expect(await auth.login(email: email, password: password), isTrue);
      final originalCookies = await saved(original);
      expect(originalCookies.any((c) => c.name == 'refresh_token'), isTrue);
      original.close();

      final (accessOnly, accessContainer) = create(MemorySecureBackend());
      await accessOnly.session!.cookies.access((jar) => jar.saveFromResponse(
          Uri.parse('$base/api/auth/login'),
          originalCookies.where((c) => c.name == 'access_token').toList()));
      await accessContainer
          .read(authControllerProvider.notifier)
          .restoreSession();
      expect(accessContainer.read(authControllerProvider).user?.email == email,
          isTrue);
      accessOnly.close();

      final (restored, second) = create(storage);
      final controller = second.read(authControllerProvider.notifier);
      final restoring = controller.restoreSession();
      expect(second.read(authControllerProvider).status, AuthStatus.initial);
      await restoring;
      expect(second.read(authControllerProvider).user?.email == email, isTrue);
      final rotated = await saved(restored);
      expect(
          rotated.firstWhere((c) => c.name == 'refresh_token').value !=
              originalCookies
                  .firstWhere((c) => c.name == 'refresh_token')
                  .value,
          isTrue);
      expect(
          (await restored.request<dynamic>('/api/users/me')).statusCode, 200);

      Future<void> rejectedRefresh(List<Cookie> oldCookies) async {
        final (replay, _) = create(MemorySecureBackend());
        await replay.session!.cookies.access((jar) => jar.saveFromResponse(
            Uri.parse('$base/api/auth/login'), oldCookies));
        int? status;
        try {
          await replay.request<dynamic>('/api/auth/refresh', method: 'POST');
        } on ServerException catch (error) {
          status = error.status;
        }
        expect(status, 401);
        replay.close();
      }

      await rejectedRefresh(originalCookies);
      final logout = controller.logout();
      expect(second.read(authControllerProvider).isAuthenticated, isFalse);
      expect(restored.session!.blocked, isTrue);
      final outcome = await logout;
      expect(outcome.serverAcknowledged, isTrue);
      expect(outcome.cookiesCleared, isTrue);
      expect((await saved(restored)).isEmpty, isTrue);
      await rejectedRefresh(rotated);
      final (empty, emptyContainer) = create(storage);
      await emptyContainer
          .read(authControllerProvider.notifier)
          .restoreSession();
      expect(emptyContainer.read(authControllerProvider).status,
          AuthStatus.unauthenticated);
      empty.close();
      expect(await controller.login(email: email, password: password), isTrue);
      expect(second.read(authControllerProvider).user?.email == email, isTrue);
      expect((await controller.logout()).serverAcknowledged, isTrue);
      debugPrint(
          'LIVE SESSION PASS: access-only /users/me, persisted refresh rotation, old-token401, logout204/local erasure, post-logout token401, empty restart and re-login. Retained account: $email');
    }, _RealHttp());
  }, skip: !enabled, timeout: const Timeout(Duration(minutes: 2)));
}

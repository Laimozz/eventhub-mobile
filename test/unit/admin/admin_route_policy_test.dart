import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/router/route_names.dart';
import 'package:eventhub_mobile/app/router/redirect_policy.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/profile/domain/models/user_profile.dart';
import 'package:eventhub_mobile/features/notifications/presentation/controllers/notifications_controller.dart';
import '../router/app_router_test.dart' show signed, settle, location;
import '../auth/session_restore_test.dart' show SessionHarness;
import '../auth/auth_flow_test.dart' show loginResponse;
import '../core/auth_interceptor_test.dart' show MemorySecureBackend, cookies;
import '../core/network_error_test.dart' show response;
import 'package:dio/dio.dart';

void main() {
  final routes = AppRoute.values.where((r) => r.isAdmin).toList();
  for (final role in UserRole.values) {
    test('$role every Admin and shared destination', () {
      final auth = signed(role);
      for (final route in routes) {
        expect(
            settle(auth, location(route)),
            role == UserRole.admin
                ? route == AppRoute.adminRoot
                    ? AppRoute.adminPending.path
                    : location(route)
                : landingFor(auth));
      }
      for (final route in [
        AppRoute.profile,
        AppRoute.editProfile,
        AppRoute.password,
        AppRoute.notifications
      ]) {
        expect(
            canAccess(route, role),
            role != UserRole.unknown &&
                !(role == UserRole.staff && route == AppRoute.notifications));
      }
      expect(profileRole(role), role != UserRole.unknown);
      expect(
          notificationsAllowed(auth),
          [UserRole.customer, UserRole.organizer, UserRole.admin]
              .contains(role));
    });
  }
  for (final route in routes) {
    test('guest initial recovery and restored detail ${route.name}', () {
      final path = location(route);
      for (final (auth, target) in [
        (const AuthState.unauthenticated(), '/login'),
        (const AuthState.initial(), '/'),
        (const AuthState.recoveryRequired(), '/recovery'),
      ]) {
        final result = Uri.parse(settle(auth, path));
        expect(result.path, target);
        expect(result.queryParameters['from'], path);
        expect(settle(signed(UserRole.admin), result.toString()),
            route == AppRoute.adminRoot ? AppRoute.adminPending.path : path);
        expect(settle(signed(UserRole.customer), result.toString()),
            AppRoute.home.path);
      }
    });
  }
  test('Admin denied all other private workflows; public reads allowed', () {
    for (final route in AppRoute.values.where((r) => [
          RouteAccess.customer,
          RouteAccess.staff,
          RouteAccess.organizer
        ].contains(r.access))) {
      expect(settle(signed(UserRole.admin), location(route)),
          AppRoute.adminPending.path);
    }
    for (final route in [AppRoute.home, AppRoute.explore, AppRoute.event]) {
      expect(settle(signed(UserRole.admin), location(route)), location(route));
    }
  });
  test('Admin ID limits and unsafe destinations fail closed', () {
    for (final prefix in ['/admin/events/pending/', '/admin/withdrawals/']) {
      for (final id in ['1', '2147483647']) {
        expect(safeDestination('$prefix$id'), '$prefix$id');
      }
      for (final id in [
        '0',
        '-1',
        '01',
        '2147483648',
        '9999999999999999999999',
        'abc',
        '1/extra'
      ]) {
        expect(safeDestination('$prefix$id'), isNull);
        expect(settle(signed(UserRole.admin), '$prefix$id'),
            AppRoute.notFound.path);
      }
    }
    for (final bad in [
      '/admin/users?x=1',
      '/admin/more?from=/admin/users',
      '/admin/users#x',
      'https://evil.test/admin/users',
      '//evil.test',
      '/admin/%75sers',
      '/admin/events/pending/%31'
    ]) {
      expect(safeDestination(bad), isNull);
    }
    expect(
        settle(signed(UserRole.admin),
            '/login?from=/admin/users&from=/admin/categories'),
        AppRoute.adminPending.path);
  });
  test('real auth pipeline ADMIN login persisted restore logout and CSRF',
      () async {
    final storage = MemorySecureBackend();
    final first = SessionHarness(
        storage: storage, send: (_) async => loginResponse('ADMIN'));
    expect(
        await first.controller
            .login(email: 'admin@example.test', password: 'fixture'),
        isTrue);
    expect(first.state.user?.role, UserRole.admin);
    expect(landingFor(first.state), AppRoute.adminPending.path);
    first.client.close();
    final restored = SessionHarness(
        storage: storage, refresh: (_) async => loginResponse('ADMIN'));
    await restored.controller.restoreSession();
    expect(restored.state.user?.role, UserRole.admin);
    expect(settle(restored.state, '/'), AppRoute.adminPending.path);
    expect(
        restored.refresher.requests.single.headers['X-CSRF-Protection'], '1');
    await restored.controller.logout();
    expect(restored.state.isAuthenticated, isFalse);
    expect(await cookies(restored.client), isEmpty);
    expect(restored.adapter.requests.single.headers['X-CSRF-Protection'], '1');
  });
  test('late ADMIN login cannot restore identity after logout', () async {
    final started = Completer<void>(), gate = Completer<ResponseBody>();
    final h = SessionHarness(send: (r) {
      if (r.path.endsWith('/login')) {
        started.complete();
        return gate.future;
      }
      return Future.value(response('', 204));
    });
    final login =
        h.controller.login(email: 'admin@example.test', password: 'fixture');
    await started.future;
    final logout = h.controller.logout();
    gate.complete(loginResponse('ADMIN'));
    expect(await login, isFalse);
    await logout;
    expect(h.state.isAuthenticated, isFalse);
    expect(await cookies(h.client), isEmpty);
  });
}

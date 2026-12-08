import '../../features/auth/domain/models/auth_state.dart';
import '../../features/auth/domain/models/user_role.dart';
import 'route_names.dart';

String landingFor(AuthState auth) => switch (auth.user?.role) {
      UserRole.staff => AppRoute.staffEvents.path,
      UserRole.organizer => AppRoute.wallet.path,
      UserRole.admin => AppRoute.adminPending.path,
      UserRole.unknown => AppRoute.unsupported.path,
      _ => AppRoute.home.path,
    };

bool canAccess(AppRoute route, UserRole? role) {
  if (role == UserRole.unknown) {
    return route == AppRoute.unsupported;
  }
  return switch (route.access) {
    RouteAccess.public => true,
    RouteAccess.customer => role == UserRole.customer,
    RouteAccess.staff => role == UserRole.staff,
    RouteAccess.organizer => role == UserRole.organizer,
    RouteAccess.admin => role == UserRole.admin,
    RouteAccess.shared => role != null,
    RouteAccess.notifications => role == UserRole.customer ||
        role == UserRole.organizer ||
        role == UserRole.admin,
    RouteAccess.system => false,
  };
}

/// Strict return allowlist: no auth/system destinations, nested from, signed
/// callbacks, arbitrary query parameters, encoded path tricks or external URLs.
String? safeDestination(String? raw) {
  if (raw == null ||
      raw.length > 2048 ||
      RegExp(r'[\\\s\x00-\x1F]').hasMatch(raw)) {
    return null;
  }
  try {
    final uri = Uri.parse(raw);
    if (!raw.startsWith('/') ||
        raw.startsWith('//') ||
        uri.hasScheme ||
        uri.hasAuthority ||
        uri.hasFragment ||
        uri.path.contains('%') ||
        uri.path != raw.split('?').first ||
        uri.pathSegments.any((s) => s == '.' || s == '..')) {
      return null;
    }
    final route = AppRoute.match(uri.path);
    if (route == null ||
        route.isAuthPage ||
        route.access == RouteAccess.system) {
      return null;
    }
    if (route.isPayment || (route == AppRoute.tickets && uri.hasQuery)) {
      if (uri.queryParametersAll.length != 1 ||
          uri.queryParametersAll['bookingId']?.length != 1 ||
          !RegExp(r'^[1-9][0-9]*$')
              .hasMatch(uri.queryParameters['bookingId'] ?? '')) {
        return null;
      }
      if (route == AppRoute.tickets) {
        final id = int.tryParse(uri.queryParameters['bookingId']!);
        if (id == null || id > 2147483647) return null;
      }
    } else if (uri.hasQuery) {
      return null;
    }
    return uri.toString();
  } on FormatException {
    return null;
  }
}

String _withFrom(AppRoute route, String? destination) => Uri(
        path: route.path,
        queryParameters: destination == null ? null : {'from': destination})
    .toString();

/// Pure, deterministic policy. Null means stay; no network or provider writes.
String? redirectFor(AuthState auth, Uri uri) {
  final route = AppRoute.match(uri.path);
  final from = uri.queryParametersAll['from']?.length == 1
      ? safeDestination(uri.queryParameters['from'])
      : null;
  final destination = safeDestination(uri.toString());
  String? result;
  if (auth.status == AuthStatus.initial) {
    result = route == AppRoute.splash
        ? null
        : _withFrom(AppRoute.splash, destination ?? from);
  } else if (auth.user?.role == UserRole.unknown) {
    result = AppRoute.unsupported.path;
  } else if (uri.path == '/admin' || uri.path.startsWith('/admin/')) {
    if (auth.status == AuthStatus.recoveryRequired) {
      result = _withFrom(AppRoute.recovery, destination);
    } else if (!auth.isAuthenticated) {
      result = _withFrom(AppRoute.login, destination);
    } else if (auth.user?.role != UserRole.admin) {
      result = landingFor(auth);
    } else if (route == null || destination == null) {
      result = AppRoute.notFound.path;
    } else if (route == AppRoute.adminRoot) {
      result = AppRoute.adminPending.path;
    }
  } else if (route == AppRoute.splash || route == AppRoute.recovery) {
    if (auth.status == AuthStatus.recoveryRequired) {
      result = route == AppRoute.recovery
          ? null
          : _withFrom(AppRoute.recovery, from);
    } else {
      final target = from == null ? null : AppRoute.match(Uri.parse(from).path);
      // Guest may continue to a known protected target; its next redirect
      // applies the login policy, never grants access.
      result = target != null &&
              (!auth.isAuthenticated || canAccess(target, auth.user!.role))
          ? from
          : landingFor(auth);
    }
  } else if (route == null) {
    result = AppRoute.notFound.path;
  } else if (route == AppRoute.unsupported || route == AppRoute.notFound) {
    result = null;
  } else if (route.isAuthPage && auth.isAuthenticated) {
    final target = from == null ? null : AppRoute.match(Uri.parse(from).path);
    result = target != null && canAccess(target, auth.user!.role)
        ? from
        : landingFor(auth);
  } else if (!canAccess(route, auth.user?.role)) {
    if (auth.status == AuthStatus.recoveryRequired) {
      result = _withFrom(AppRoute.recovery, destination);
    } else if (!auth.isAuthenticated) {
      result = _withFrom(AppRoute.login,
          canAccess(route, UserRole.customer) ? destination : null);
    } else {
      result = landingFor(auth);
    }
  }
  return result == uri.toString() ? null : result;
}

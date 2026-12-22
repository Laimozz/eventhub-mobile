import '../../features/notifications/presentation/screens/notifications_screen.dart';
import '../../features/organizer/presentation/screens/organizer_wallet_screen.dart';
import '../../features/organizer/presentation/screens/withdrawal_request_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/profile/presentation/screens/edit_profile_screen.dart';
import '../../features/profile/presentation/screens/change_password_screen.dart';
import '../../features/notifications/presentation/widgets/notification_bell.dart';
import '../../features/staff/presentation/screens/manual_ticket_lookup_screen.dart';
import '../../features/booking/presentation/screens/booking_history_screen.dart';
import '../../features/staff/presentation/screens/staff_events_screen.dart';
import '../../features/staff/presentation/screens/staff_event_detail_screen.dart';
import '../../features/staff/presentation/screens/qr_scanner_screen.dart';
import 'app_route_observer.dart';
import '../../features/booking/presentation/screens/booking_detail_screen.dart';
import '../../features/booking/presentation/screens/checkout_screen.dart';
import '../../features/payment/presentation/screens/vnpay_webview_screen.dart';
import '../../features/payment/presentation/screens/payment_result_screen.dart';
import '../../features/tickets/presentation/screens/my_tickets_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/domain/models/auth_state.dart';
import '../../features/auth/presentation/controllers/auth_controller.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/empty_state_widget.dart';
import '../../features/auth/presentation/screens/splash_screen.dart';
import '../../features/auth/presentation/screens/session_controls.dart';
import 'route_names.dart';
import 'redirect_policy.dart';
import 'scaffold_with_bottom_nav.dart';
import 'admin_shell.dart';
import '../../features/admin/events/presentation/screens/admin_pending_events_screen.dart';
import '../../features/admin/statistics/presentation/screens/admin_statistics_screen.dart';
import '../../features/admin/users/presentation/screens/admin_users_screen.dart';
import '../../features/admin/categories/presentation/screens/admin_categories_screen.dart';
import '../../features/admin/events/presentation/screens/admin_event_review_screen.dart';
import '../../features/admin/presentation/screens/admin_more_screen.dart';
import '../../features/admin/presentation/screens/admin_placeholder_screen.dart';
import '../../features/admin/withdrawals/presentation/screens/admin_withdrawals_screen.dart';
import '../../features/admin/withdrawals/presentation/screens/admin_withdrawal_detail_screen.dart';
import '../../features/events/presentation/screens/home_screen.dart';
import '../../features/events/presentation/screens/explore_screen.dart';
import '../../features/events/presentation/screens/event_detail_screen.dart';
import '../../features/booking/presentation/screens/ticket_selection_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh();
  final router = GoRouter(
    initialLocation: AppRoute.splash.path,
    observers: [appRouteObserver],
    redirectLimit: 5,
    refreshListenable: refresh,
    redirect: (_, state) =>
        redirectFor(ref.read(authControllerProvider), state.uri),
    errorBuilder: (_, __) =>
        _RouteFrame(child: _NotFound(onHome: () => routerHome(ref))),
    routes: [
      ShellRoute(
          builder: (_, state, child) =>
              ScaffoldWithBottomNav(location: state.uri.path, child: child),
          routes: [
            for (final route in AppRoute.values.where((r) => r.isCustomerTab))
              GoRoute(
                  path: route.path,
                  name: route.name,
                  builder: (_, state) => route == AppRoute.home
                      ? const HomeScreen()
                      : route == AppRoute.explore
                          ? const ExploreScreen()
                          : route == AppRoute.tickets
                              ? safeDestination(state.uri.toString()) == null
                                  ? _NotFound(onHome: () => routerHome(ref))
                                  : MyTicketsScreen(
                                      bookingId: int.tryParse(state.uri
                                              .queryParameters['bookingId'] ??
                                          ''))
                              : const ProfileScreen(embedded: true))
          ]),
      ShellRoute(
        builder: (_, state, child) =>
            AdminShell(location: state.uri.path, child: child),
        routes: [
          for (final route in AppRoute.values.where((r) => r.isAdmin))
            GoRoute(
                path: route.path,
                name: route.name,
                builder: (_, state) => route == AppRoute.adminPending
                    ? const AdminPendingEventsScreen()
                    : route == AppRoute.adminReview
                        ? AdminEventReviewScreen(
                            key: ValueKey(state.pathParameters['eventId']),
                            eventId:
                                int.parse(state.pathParameters['eventId']!))
                        : route == AppRoute.adminStatistics
                            ? const AdminStatisticsScreen()
                            : route == AppRoute.adminUsers
                                ? const AdminUsersScreen()
                                : route == AppRoute.adminCategories
                                    ? const AdminCategoriesScreen()
                                    : route == AppRoute.adminMore
                                        ? const AdminMoreScreen()
                                        : route == AppRoute.adminWithdrawals
                                            ? const AdminWithdrawalsScreen()
                                            : route == AppRoute.adminWithdrawal
                                                ? AdminWithdrawalDetailScreen(
                                                    requestId: int.parse(
                                                        state.pathParameters[
                                                            'requestId']!))
                                                : AdminPlaceholderScreen(
                                                    route: route)),
        ],
      ),
      for (final route
          in AppRoute.values.where((r) => !r.isCustomerTab && !r.isAdmin))
        GoRoute(
            path: route.path,
            name: route.name,
            builder: (_, state) => switch (route) {
                  AppRoute.notifications => const NotificationsScreen(),
                  AppRoute.wallet => const OrganizerWalletScreen(),
                  AppRoute.withdrawal => const WithdrawalRequestScreen(),
                  AppRoute.profile => const ProfileScreen(),
                  AppRoute.editProfile => const EditProfileScreen(),
                  AppRoute.password => const ChangePasswordScreen(),
                  AppRoute.staffEvents => const StaffEventsScreen(),
                  AppRoute.scan || AppRoute.lookup => switch (
                        int.tryParse(state.pathParameters['id'] ?? '')) {
                      final int id when id > 0 && id <= 2147483647 =>
                        route == AppRoute.scan
                            ? QrScannerScreen(key: ValueKey(id), eventId: id)
                            : ManualTicketLookupScreen(
                                key: ValueKey(id), eventId: id),
                      _ => _RouteFrame(
                          child: _NotFound(onHome: () => routerHome(ref))),
                    },
                  AppRoute.staffEvent => StaffEventDetailScreen(
                      eventId: state.pathParameters['id'] ?? ''),
                  AppRoute.bookings => const BookingHistoryScreen(),
                  AppRoute.booking => BookingDetailScreen(
                      bookingId: state.pathParameters['id'] ?? ''),
                  AppRoute.payment => VnPayWebViewScreen(
                      bookingId: state.uri.queryParameters['bookingId'] ?? ''),
                  AppRoute.paymentResult =>
                    safeDestination(state.uri.toString()) == null
                        ? _RouteFrame(
                            child: _NotFound(onHome: () => routerHome(ref)))
                        : PaymentResultScreen(
                            bookingId:
                                state.uri.queryParameters['bookingId'] ?? ''),
                  AppRoute.selectTickets => TicketSelectionScreen(
                      eventId: state.pathParameters['id'] ?? ''),
                  AppRoute.draftCheckout => CheckoutScreen(
                      eventId: state.pathParameters['eventId'] ?? ''),
                  AppRoute.checkout => CheckoutScreen(
                      bookingId: state.pathParameters['bookingId'] ?? ''),
                  AppRoute.event => EventDetailScreen(
                      eventId: state.pathParameters['id'] ?? ''),
                  AppRoute.splash => const SplashScreen(),
                  AppRoute.recovery => const SessionRecoveryScreen(),
                  AppRoute.login => LoginScreen(
                      from: state.uri.queryParameters['from'],
                      registered:
                          state.uri.queryParameters['registered'] == '1'),
                  AppRoute.register =>
                    RegisterScreen(from: state.uri.queryParameters['from']),
                  _ => _RouteFrame(
                      child: _Destination(route: route, state: state)),
                }),
    ],
  );
  ref.listen(authControllerProvider,
      (_, auth) => _syncAuthNavigation(router, refresh, auth));
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

bool _anyMatch(
    List<RouteMatchBase> matches, bool Function(RouteMatchBase) predicate) {
  for (final match in matches) {
    if (predicate(match)) return true;
    if (match is ShellRouteMatch && _anyMatch(match.matches, predicate)) {
      return true;
    }
  }
  return false;
}

bool _hasImperativeMatch(RouteMatchList list) =>
    _anyMatch(list.matches, (match) => match is ImperativeRouteMatch);

bool _hasDisallowedMatch(AuthState auth, RouteMatchList list) =>
    list.isNotEmpty &&
    (redirectFor(auth, list.uri) != null ||
        _anyMatch(
            list.matches,
            (match) =>
                match is ImperativeRouteMatch &&
                redirectFor(auth, match.matches.uri) != null));

void _syncAuthNavigation(
    GoRouter router, _RouterRefresh refresh, AuthState auth) {
  final info = router.routeInformationProvider.value;
  final pending = info.state;
  if (pending is RouteInformationState) {
    if (pending.type != NavigatingType.go) {
      final base = pending.baseRouteMatchList;
      final topPendingUri = pending.type == NavigatingType.restore &&
              base != null &&
              base.lastOrNull is ImperativeRouteMatch
          ? (base.last as ImperativeRouteMatch).matches.uri
          : info.uri;
      final target = redirectFor(auth, topPendingUri);
      if (target != null) {
        router.go(target);
        return;
      }
      if (base != null && _hasDisallowedMatch(auth, base)) {
        router.go(topPendingUri.toString());
        return;
      }
    }
    refresh.changed();
    return;
  }
  final current = router.routerDelegate.currentConfiguration;
  if (current.isEmpty || !_hasImperativeMatch(current)) {
    refresh.changed();
    return;
  }
  final topUri = router.state.uri;
  final target = redirectFor(auth, topUri);
  if (target != null) {
    router.go(target);
  } else if (_hasDisallowedMatch(auth, current)) {
    router.go(topUri.toString());
  } else {
    refresh.changed();
  }
}

void routerHome(Ref ref) => ref
    .read(appRouterProvider)
    .go(landingFor(ref.read(authControllerProvider)));

class _RouterRefresh extends ChangeNotifier {
  void changed() => notifyListeners();
}

class _RouteFrame extends StatelessWidget {
  const _RouteFrame({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(body: child);
}

class _NotFound extends StatelessWidget {
  const _NotFound({required this.onHome});
  final VoidCallback onHome;
  @override
  Widget build(BuildContext context) => SafeArea(
      child: SingleChildScrollView(
          child: EmptyStateWidget(
              title: 'Không tìm thấy trang',
              message: 'Đường dẫn không hợp lệ hoặc chưa được hỗ trợ.',
              action: AppButton(label: 'Về trang chính', onPressed: onHome))));
}

/// Fallback destinations for unsupported routes and unavailable screens.
class _Destination extends ConsumerWidget {
  const _Destination({required this.route, required this.state});
  final AppRoute route;
  final GoRouterState state;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (route == AppRoute.notFound) {
      return _NotFound(
          onHome: () =>
              context.go(landingFor(ref.read(authControllerProvider))));
    }
    if (route.isPayment && safeDestination(state.uri.toString()) == null) {
      return _NotFound(onHome: () => context.goNamed(AppRoute.bookings.name));
    }
    if (route == AppRoute.unsupported) {
      return const SafeArea(
          child: SingleChildScrollView(
              child: EmptyStateWidget(
                  title: 'Vai trò chưa được hỗ trợ',
                  message: 'Ứng dụng chưa hỗ trợ vai trò của tài khoản này.',
                  action: LogoutButton())));
    }
    const message =
        'Màn hình tạm cho kiểm thử điều hướng. Chức năng này chưa được triển khai.';
    final parameters = state.pathParameters.entries
        .map((e) => '${e.key}: ${e.value}')
        .join(', ');
    final bookingId =
        route.isPayment ? state.uri.queryParameters['bookingId'] : null;
    return SafeArea(
        child: SingleChildScrollView(
            child: EmptyStateWidget(
      title: route == AppRoute.home ? 'EventHub Mobile' : route.label,
      message:
          '$message${parameters.isEmpty ? '' : '\n$parameters'}${bookingId == null ? '' : '\nbookingId: $bookingId — Chưa xác minh thanh toán.'}',
      action: const {
                AppRoute.customerProfile,
                AppRoute.profile,
                AppRoute.staffEvents,
                AppRoute.wallet
              }.contains(route) &&
              ref.watch(authControllerProvider).isAuthenticated
          ? Column(mainAxisSize: MainAxisSize.min, children: [
              if (route == AppRoute.wallet) const NotificationBell(),
              if (route == AppRoute.wallet)
                TextButton(
                    onPressed: () => context.pushNamed(AppRoute.profile.name),
                    child: const Text('Hồ sơ')),
              const LogoutButton()
            ])
          : route.isAuthPage
              ? AppButton(
                  label: 'Khám phá sự kiện',
                  onPressed: () => context.goNamed(AppRoute.home.name))
              : null,
    )));
  }
}

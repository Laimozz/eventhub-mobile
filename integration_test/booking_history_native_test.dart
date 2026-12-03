import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/booking/data/booking_repository_impl.dart';
import 'package:eventhub_mobile/features/booking/domain/models/booking_detail.dart';
import '../test/support/booking_fixtures.dart';
import '../test/support/checkout_fixtures.dart';

class _Auth extends AuthController {
  @override
  AuthState build() =>
      const AuthState.authenticated(User(id: 1, role: UserRole.customer));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'Android history opens authoritative fixture detail without mutations',
      (tester) async {
    final repo = FixtureBookingRepository();
    repo.history = (_) async => BookingHistoryPage.fromJson({
          'items': [bookingDetailMap(status: 'EXPIRED')],
          'page': 0,
          'size': 20,
          'totalElements': 1,
          'totalPages': 1
        });
    repo.detail = (id) async =>
        bookingDetail(id: id, status: 'EXPIRED', total: '125000.25');
    final c = ProviderContainer(overrides: [
      authControllerProvider.overrideWith(_Auth.new),
      bookingRepositoryProvider.overrideWithValue(repo)
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go('/customer/bookings');
    await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Chi tiết đơn #73'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chi tiết đơn #73'));
    await tester.pumpAndSettle();
    expect(find.text('Đơn #73'), findsOneWidget);
    expect(find.textContaining('125.000,25'), findsWidgets);
    expect(find.text('Tiếp tục thanh toán'), findsNothing);
    expect(repo.createCalls, 0);
    expect(repo.detailCalls, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}

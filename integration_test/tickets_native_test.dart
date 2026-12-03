import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/tickets/data/ticket_repository_impl.dart';
import 'package:eventhub_mobile/features/tickets/presentation/controllers/my_tickets_controller.dart';
import 'package:eventhub_mobile/features/tickets/presentation/widgets/ticket_qr_modal.dart';
import '../test/support/ticket_fixtures.dart';

class _NativeAuth extends AuthController {
  @override
  AuthState build() =>
      const AuthState.authenticated(User(id: 1, role: UserRole.customer));
}

/// Native rendering/navigation with fixtures only, no backend issuance or scan.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android ticket card opens and closes enlarged QR',
      (tester) async {
    final c = ProviderContainer(overrides: [
      authControllerProvider.overrideWith(_NativeAuth.new),
      ticketRepositoryProvider.overrideWithValue(FixtureTicketRepository()),
      ticketClockProvider.overrideWithValue(() => ticketNow),
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go('/customer/my-tickets');
    await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Phóng to mã QR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Phóng to mã QR'));
    await tester.pumpAndSettle();
    expect(find.byType(TicketQrModal), findsOneWidget);
    expect(tester.widget<QrImageView>(find.byType(QrImageView).last).size, 280);
    expect(
        find.descendant(
            of: find.byType(TicketQrModal), matching: find.text(fixtureCode)),
        findsOneWidget);
    await tester.tap(find.byTooltip('Đóng mã QR'));
    await tester.pumpAndSettle();
    expect(find.byType(TicketQrModal), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}

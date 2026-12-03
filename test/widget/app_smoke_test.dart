import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';

void main() {
  testWidgets(
      'entrypoint restores empty storage before opening the EventHub shell', (
    WidgetTester tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    app.main();
    await tester.pump();
    final scope = tester.widget<UncontrolledProviderScope>(
        find.byType(UncontrolledProviderScope));
    await tester.runAsync(() =>
        scope.container.read(authControllerProvider.notifier).restoreSession());
    await tester.pump();
    // Home now has a live loading animation. This entrypoint test checks the
    // restored guest shell; repository completion is covered by Home tests.

    expect(find.byType(UncontrolledProviderScope), findsOneWidget);
    expect(find.byType(EventHubApp), findsOneWidget);
    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.text('EventHub Mobile'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}

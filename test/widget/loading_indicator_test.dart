import 'package:eventhub_mobile/core/widgets/loading_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final width in [320.0, 390.0, 430.0]) {
    for (final fillRegion in [false, true]) {
      for (final layout in ['list', 'stretch', 'expanded']) {
        testWidgets(
            'loading stays square in $layout at $width, fill=$fillRegion',
            (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 600);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          final loading = LoadingIndicator(fillRegion: fillRegion);
          final body = switch (layout) {
            'list' => ListView(children: [loading]),
            'stretch' => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [loading]),
            _ => Column(children: [Expanded(child: loading)]),
          };
          await tester.pumpWidget(MaterialApp(home: Scaffold(body: body)));

          final spinner = find.byType(CircularProgressIndicator);
          expect(tester.getSize(spinner), const Size(24, 24));
          expect(tester.getCenter(spinner),
              tester.getCenter(find.byType(LoadingIndicator)));
          if (layout == 'list' || layout == 'stretch') {
            expect(tester.getSize(find.byType(LoadingIndicator)).height, 24);
          }
          if (layout == 'expanded') {
            expect(tester.getCenter(spinner), Offset(width / 2, 300));
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('loading preserves its accessible label', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: LoadingIndicator(label: 'Đang tải vé'))));
    expect(find.bySemanticsLabel('Đang tải vé'), findsOneWidget);
    semantics.dispose();
  });
}

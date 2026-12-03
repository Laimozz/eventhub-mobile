import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import '../support/event_fixtures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/theme/app_colors.dart';
import 'package:eventhub_mobile/app/theme/app_theme.dart';
import 'package:eventhub_mobile/app/theme/app_text_styles.dart';
import 'package:eventhub_mobile/core/widgets/app_button.dart';
import 'package:eventhub_mobile/core/widgets/app_text_field.dart';
import 'package:eventhub_mobile/core/widgets/status_badge.dart';
import 'package:eventhub_mobile/core/widgets/loading_indicator.dart';
import 'package:eventhub_mobile/core/widgets/error_state_widget.dart';
import 'package:eventhub_mobile/core/widgets/empty_state_widget.dart';
import 'package:eventhub_mobile/core/widgets/confirmation_dialog.dart';

Widget host(Widget child) => MaterialApp(
    theme: AppTheme.lightTheme,
    home: Scaffold(
        body: SafeArea(
            child: SingleChildScrollView(
                child: Padding(
                    padding: const EdgeInsets.all(16), child: child)))));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
        .load();
    for (final (family, asset) in [
      (AppTextStyles.headlineFamily, 'PlusJakartaSans'),
      (AppTextStyles.bodyFamily, 'Inter')
    ]) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/fonts/$asset.ttf')))
          .load();
    }
  });

  testWidgets('app applies exact M3 palette and real font families',
      (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      eventRepositoryProvider
          .overrideWithValue(FixtureEventRepository(empty: true))
    ], child: const EventHubApp()));
    await tester.pumpAndSettle();
    final theme = Theme.of(tester.element(find.text('EventHub Mobile')));
    expect(theme.useMaterial3, isTrue);
    expect(theme.colorScheme.primary, const Color(0xFF006D3D));
    expect(theme.colorScheme.primaryContainer, const Color(0xFF2DC275));
    expect(theme.colorScheme.secondary, const Color(0xFF006591));
    expect(theme.colorScheme.error, const Color(0xFFBA1A1A));
    expect(theme.scaffoldBackgroundColor, const Color(0xFFF8F9FC));
    expect(theme.textTheme.headlineLarge!.fontFamily,
        AppTextStyles.headlineFamily);
    expect(theme.textTheme.bodyMedium!.fontFamily, AppTextStyles.bodyFamily);
  });

  for (final variant in AppButtonVariant.values) {
    testWidgets('$variant invokes once, disabled and loading prevent taps',
        (tester) async {
      var calls = 0;
      Future<void> render({bool loading = false, bool enabled = true}) =>
          tester.pumpWidget(host(AppButton(
              label: 'Tiếp tục',
              variant: variant,
              isLoading: loading,
              onPressed: enabled ? () => calls++ : null)));
      await render();
      await tester.tap(find.text('Tiếp tục'));
      expect(calls, 1);
      await render(enabled: false);
      await tester.tap(find.text('Tiếp tục'));
      expect(calls, 1);
      await render(loading: true);
      await tester.tap(find.text('Tiếp tục'));
      expect(calls, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.getSize(find.byType(AppButton)).height,
          greaterThanOrEqualTo(48));
    });
  }

  testWidgets('button has visible keyboard focus and Enter activation',
      (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var calls = 0;
    await tester.pumpWidget(host(AppButton(
        label: 'Tiếp tục', focusNode: focus, onPressed: () => calls++)));
    focus.requestFocus();
    await tester.pump();
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.style!.side!.resolve({WidgetState.focused})!.width, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(calls, 1);
  });

  testWidgets('validation, password reveal and server error are visible',
      (tester) async {
    final key = GlobalKey<FormState>();
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(Form(
        key: key,
        child: AppTextField(
            controller: controller,
            label: 'Mật khẩu',
            obscureText: true,
            validator: (value) =>
                (value?.length ?? 0) < 8 ? 'Cần ít nhất 8 ký tự' : null))));
    expect(key.currentState!.validate(), isFalse);
    await tester.pump();
    expect(find.text('Cần ít nhất 8 ký tự'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'password123');
    expect(key.currentState!.validate(), isTrue);
    await tester.pump();
    expect(tester.widget<EditableText>(find.byType(EditableText)).obscureText,
        isTrue);
    await tester.tap(find.byTooltip('Hiện mật khẩu'));
    await tester.pump();
    expect(tester.widget<EditableText>(find.byType(EditableText)).obscureText,
        isFalse);
    expect(controller.text, 'password123');
    await tester.pumpWidget(host(
        const AppTextField(label: 'Email', errorText: 'Email đã tồn tại')));
    expect(find.text('Email đã tồn tại'), findsOneWidget);
  });

  testWidgets('all badge tones expose labels, neutral USED is not an error',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host(Column(children: [
      for (final tone in StatusTone.values)
        StatusBadge(label: tone.name, tone: tone)
    ])));
    for (final tone in StatusTone.values) {
      expect(find.bySemanticsLabel(tone.name), findsOneWidget);
    }
    final boxes = tester
        .widgetList<DecoratedBox>(find.descendant(
            of: find.byType(StatusBadge), matching: find.byType(DecoratedBox)))
        .toList();
    expect((boxes.first.decoration as ShapeDecoration).color,
        AppColors.surfaceContainerHighest);
    expect((boxes[3].decoration as ShapeDecoration).color,
        AppColors.warningContainer);
    expect((boxes.last.decoration as ShapeDecoration).color,
        AppColors.errorContainer);
    semantics.dispose();
  });

  test('text color pairs meet 4.5:1 contrast, focus outline meets 3:1', () {
    double ratio(Color a, Color b) {
      final x = a.computeLuminance();
      final y = b.computeLuminance();
      return (x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05));
    }

    for (final pair in [
      (AppColors.primaryContainer, AppColors.onPrimaryContainer),
      (AppColors.secondary, AppColors.onSecondary),
      (AppColors.error, AppColors.onError),
      (AppColors.primaryFixed, AppColors.onPrimaryFixedVariant),
      (AppColors.secondaryFixed, AppColors.onSecondaryFixedVariant),
      (AppColors.warningContainer, AppColors.onWarningContainer),
      (AppColors.errorContainer, AppColors.onErrorContainer),
      (AppColors.surfaceContainerHighest, AppColors.onSurfaceVariant),
    ]) {
      expect(ratio(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
    }
    expect(ratio(AppColors.primary, AppColors.surfaceContainerLow),
        greaterThanOrEqualTo(3));
  });

  testWidgets('loading semantics, optional empty action and error retry',
      (tester) async {
    final semantics = tester.ensureSemantics();
    var retries = 0;
    await tester.pumpWidget(host(Column(children: [
      const SizedBox(height: 80, child: LoadingIndicator(fillRegion: true)),
      const EmptyStateWidget(
          title: 'Chưa có vé', message: 'Vé sẽ xuất hiện tại đây'),
      ErrorStateWidget(message: 'Mất kết nối', onRetry: () => retries++),
    ])));
    expect(find.bySemanticsLabel('Đang tải'), findsOneWidget);
    expect(find.text('Chưa có vé'), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    expect(retries, 1);
    await tester
        .pumpWidget(host(const ErrorStateWidget(message: 'Không có quyền')));
    expect(find.byType(AppButton), findsNothing);
    semantics.dispose();
  });

  testWidgets('confirmation actions and busy dismissal guard', (tester) async {
    var confirms = 0;
    var cancels = 0;
    Future<void> render(bool busy) => tester.pumpWidget(host(ConfirmationDialog(
        title: 'Đăng xuất',
        message: 'Bạn muốn kết thúc phiên?',
        confirmLabel: 'Đăng xuất',
        busy: busy,
        destructive: true,
        onConfirm: () => confirms++,
        onCancel: () => cancels++)));
    await render(false);
    await tester.tap(find.text('Hủy'));
    expect(cancels, 1);
    await tester.tap(find.widgetWithText(AppButton, 'Đăng xuất'));
    expect(confirms, 1);
    await render(true);
    await tester.tap(find.text('Hủy'));
    await tester.tap(find.widgetWithText(AppButton, 'Đăng xuất'));
    expect((confirms, cancels), (1, 1));
    expect(tester.widget<PopScope>(find.byType(PopScope)).canPop, isFalse);
  });

  testWidgets('busy dialog cannot be dismissed by barrier or system back',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!),
        home: Builder(
            builder: (context) => Scaffold(
                body: AppButton(
                    label: 'Mở',
                    onPressed: () {
                      showDialog<void>(
                          context: context,
                          barrierDismissible: false,
                          builder: (context) => const ConfirmationDialog(
                              title: 'Xác nhận',
                              message: 'Đang xử lý yêu cầu của bạn.',
                              confirmLabel: 'Tiếp tục',
                              busy: true,
                              onConfirm: null,
                              onCancel: null));
                    })))));
    await tester.tap(find.text('Mở'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(const Offset(5, 5));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(ConfirmationDialog), findsOneWidget);
    expect(
        DefaultTextStyle.of(tester.element(find.text('Xác nhận'))).style.color,
        AppColors.onSurface);
    expect(
        DefaultTextStyle.of(
                tester.element(find.text('Đang xử lý yêu cầu của bạn.')))
            .style
            .color,
        AppColors.onSurface);
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('goldens/dialog_busy_320_2.0.png'));
  });

  testWidgets('focused controls and loading states golden', (tester) async {
    final fieldFocus = FocusNode();
    addTearDown(fieldFocus.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
        host(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppTextField(label: 'Email', focusNode: fieldFocus),
      const SizedBox(height: 16),
      const AppButton(label: 'Đang xử lý', onPressed: null, isLoading: true),
      const SizedBox(height: 16),
      const Center(child: LoadingIndicator()),
    ])));
    fieldFocus.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(fieldFocus.hasFocus, isTrue);
    expect(
        AppTheme
            .lightTheme.inputDecorationTheme.focusedBorder!.borderSide.width,
        2);
    await expectLater(find.byType(Scaffold),
        matchesGoldenFile('goldens/focus_loading_390.png'));
  });

  for (final width in [320.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('layout and real-font golden width $width scale $scale',
          (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 2400);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(MaterialApp(
            theme: AppTheme.lightTheme,
            home: MediaQuery(
                data: MediaQueryData(
                    size: Size(width, 2400),
                    textScaler: TextScaler.linear(scale),
                    padding: const EdgeInsets.only(top: 24, bottom: 24)),
                child: Scaffold(
                    body: SafeArea(
                        child: SingleChildScrollView(
                            child: RepaintBoundary(
                                key: const ValueKey('gallery'),
                                child: ColoredBox(
                                    color: AppColors.background,
                                    child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              const Text('EventHub',
                                                  style:
                                                      AppTextStyles.headlineXl),
                                              const SizedBox(height: 16),
                                              for (final variant
                                                  in AppButtonVariant.values)
                                                Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                            bottom: 8),
                                                    child: AppButton(
                                                        label:
                                                            'Tiếp tục • ${variant.name}',
                                                        variant: variant,
                                                        onPressed: () {})),
                                              const AppButton(
                                                  label: 'Đã vô hiệu hóa',
                                                  onPressed: null),
                                              const SizedBox(height: 8),
                                              AppButton(
                                                  label: 'Thanh toán',
                                                  shape: AppButtonShape.pill,
                                                  onPressed: () {}),
                                              const SizedBox(height: 16),
                                              const AppTextField(
                                                  label: 'Email'),
                                              const SizedBox(height: 16),
                                              const AppTextField(
                                                  label: 'Mật khẩu',
                                                  obscureText: true,
                                                  errorText:
                                                      'Cần ít nhất 8 ký tự'),
                                              const SizedBox(height: 16),
                                              Wrap(
                                                  spacing: 8,
                                                  runSpacing: 8,
                                                  children: [
                                                    for (final tone
                                                        in StatusTone.values)
                                                      StatusBadge(
                                                          label: tone.name,
                                                          tone: tone,
                                                          icon: Icons
                                                              .info_outline)
                                                  ]),
                                              const EmptyStateWidget(
                                                  title: 'Chưa có vé',
                                                  message:
                                                      'Khám phá sự kiện yêu thích của bạn.'),
                                              ErrorStateWidget(
                                                  message:
                                                      'Vui lòng kiểm tra kết nối mạng.',
                                                  onRetry: () {}),
                                            ]))))))))));
        await tester.pump();
        expect(tester.takeException(), isNull);
        await expectLater(
            find.byKey(const ValueKey('gallery')),
            matchesGoldenFile(
                'goldens/components_${width.toInt()}_$scale.png'));
      });
    }
  }

  testWidgets('320px 2x keyboard and SafeArea permit scrolling to field/action',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
            data: const MediaQueryData(
                size: Size(320, 700),
                textScaler: TextScaler.linear(2),
                padding: EdgeInsets.only(top: 24, bottom: 20),
                viewInsets: EdgeInsets.only(bottom: 300)),
            child: Scaffold(
                body: SafeArea(
                    child: SingleChildScrollView(
                        child: Column(children: [
              const SizedBox(height: 200),
              const AppTextField(label: 'Mật khẩu', obscureText: true),
              AppButton(label: 'Đăng nhập an toàn', onPressed: () {}),
            ])))))));
    await tester.ensureVisible(find.byType(AppTextField));
    await tester.tap(find.byType(TextFormField));
    await tester.pump();
    await tester.ensureVisible(find.byType(AppButton));
    await tester.pump();
    expect(tester.getBottomRight(find.byType(AppButton)).dy,
        lessThanOrEqualTo(400));
    expect(tester.takeException(), isNull);
  });
}

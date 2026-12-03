import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/app.dart';
import 'package:eventhub_mobile/app/router/app_router.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/widgets/app_text_field.dart';
import 'package:eventhub_mobile/core/widgets/loading_indicator.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/profile/data/profile_repository_impl.dart';
import 'package:eventhub_mobile/features/profile/domain/models/user_profile.dart';
import 'package:eventhub_mobile/features/profile/presentation/controllers/profile_controller.dart';
import 'package:eventhub_mobile/features/notifications/data/notification_repository.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import '../../support/profile_fixtures.dart';
import '../../support/notification_fixtures.dart';
import '../../support/event_fixtures.dart';
import '../../unit/router/app_router_test.dart' show TestAuth, signed;

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      ('Plus Jakarta Sans', 'assets/fonts/PlusJakartaSans.ttf'),
      ('Inter', 'assets/fonts/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf')
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  Future<ProviderContainer> mount(WidgetTester t, FakeProfile repo,
      {String path = '/common/profile',
      UserRole role = UserRole.customer,
      bool settle = true}) async {
    final c = ProviderContainer(overrides: [
      profileRepositoryProvider.overrideWithValue(repo),
      notificationRepositoryProvider.overrideWithValue(FakeNotifications()),
      eventRepositoryProvider.overrideWithValue(FixtureEventRepository()),
      authControllerProvider.overrideWith(() => TestAuth(signed(role)))
    ]);
    addTearDown(c.dispose);
    c.read(appRouterProvider).go(path);
    await t.pumpWidget(
        UncontrolledProviderScope(container: c, child: const EventHubApp()));
    if (settle) await t.pumpAndSettle();
    return c;
  }

  Future<void> tap(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text));
    await t.tap(find.text(text));
    await t.pumpAndSettle();
  }

  Future<void> enter(WidgetTester t, String key, String value) async {
    final field = find.descendant(
        of: find.byKey(ValueKey(key)), matching: find.byType(TextFormField));
    await t.ensureVisible(field);
    await t.enterText(field, value);
    await t.pump();
  }

  testWidgets('loading real fields no fabricated stats role switch or upload',
      (t) async {
    final gate = Completer<UserProfile>();
    final repo = FakeProfile()..fetch = () => gate.future;
    await mount(t, repo, settle: false);
    expect(find.byType(LoadingIndicator), findsOneWidget);
    gate.complete(repo.value);
    await t.pumpAndSettle();
    expect(find.text('Nguyễn Minh An'), findsOneWidget);
    expect(find.text('qa@example.test'), findsOneWidget);
    expect(find.text('Khách hàng'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.text('06'), findsNothing);
  });
  testWidgets('error retry and404 empty are explicit', (t) async {
    final repo = FakeProfile()
      ..fetch = () => Future.error(StateError('offline'));
    await mount(t, repo);
    expect(find.text('Không tải được hồ sơ.'), findsOneWidget);
    repo.fetch =
        () => Future.error(ServerException(status: 404, message: 'not found'));
    await tap(t, 'Thử lại');
    expect(find.text('Không tìm thấy hồ sơ'), findsOneWidget);
    expect(find.text('Nguyễn Minh An'), findsNothing);
  });
  testWidgets(
      'edit validation server field error clears and duplicate save locked',
      (t) async {
    final repo = FakeProfile();
    await mount(t, repo, path: '/common/profile/edit');
    await enter(t, 'phone', '123');
    await tap(t, 'Lưu thay đổi');
    expect(repo.saves, 0);
    expect(find.text('Số điện thoại Việt Nam không hợp lệ'), findsOneWidget);
    await enter(t, 'phone', '0908123456');
    repo.write =
        (_) => Future.error(ServerException(status: 409, message: 'duplicate'));
    await tap(t, 'Lưu thay đổi');
    expect(find.text('Email đã được sử dụng.'), findsWidgets);
    await enter(t, 'email', 'changed@example.test');
    expect(find.text('Email đã được sử dụng.'), findsNothing);
    final gate = Completer<UserProfile>();
    repo.write = (_) => gate.future;
    t.testTextInput.hide();
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Lưu thay đổi'));
    await t.pumpAndSettle();
    await t.tap(find.text('Lưu thay đổi'));
    await t.pump();
    expect(repo.saves, 2);
    expect(t.widget<AppTextField>(find.byKey(const ValueKey('email'))).enabled,
        isFalse);
    repo.value = UserProfile.fromJson(
        {...profileJson(), 'email': 'server@example.test'});
    gate.complete(repo.value);
    await t.pumpAndSettle();
    expect(find.text('Đã lưu hồ sơ.'), findsOneWidget);
    expect(find.text('server@example.test'), findsOneWidget);
    expect(repo.gets, 2);
  });
  testWidgets(
      'password exact three fields reveal validation success clears secrets',
      (t) async {
    final repo = FakeProfile();
    await mount(t, repo, path: '/common/profile/password');
    await tap(t, 'Lưu mật khẩu mới');
    expect(repo.passwords, 0);
    await enter(t, 'currentPassword', 'Old123!x');
    await enter(t, 'newPassword', 'New123!x');
    await enter(t, 'confirmPassword', 'New123!x');
    await tap(t, 'Lưu mật khẩu mới');
    expect(repo.lastPassword, ['Old123!x', 'New123!x', 'New123!x']);
    expect(find.text('Đổi mật khẩu thành công.'), findsOneWidget);
    expect(find.text('Old123!x'), findsNothing);
    expect(find.text('New123!x'), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
  });
  testWidgets('wrong current password maps safely without success', (t) async {
    final repo = FakeProfile()
      ..password = () => Future.error(ServerException(
          status: 400, message: 'Mật khẩu hiện tại không chính xác'));
    await mount(t, repo, path: '/common/profile/password');
    await enter(t, 'currentPassword', 'Old123!x');
    await enter(t, 'newPassword', 'New123!x');
    await enter(t, 'confirmPassword', 'New123!x');
    await tap(t, 'Lưu mật khẩu mới');
    expect(find.text('Mật khẩu hiện tại không đúng'), findsWidgets);
    expect(find.text('Đổi mật khẩu thành công.'), findsNothing);
  });
  testWidgets('account switch discards typed private form and late result',
      (t) async {
    final repo = FakeProfile();
    final c = await mount(t, repo, path: '/common/profile/edit');
    await enter(t, 'fullName', 'Private unsaved');
    repo.value =
        UserProfile.fromJson(profileJson(id: 2, name: 'Other account'));
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(AuthState.authenticated(repo.value.user));
    await t.pumpAndSettle();
    expect(find.text('Private unsaved'), findsNothing);
    expect(find.text('Other account'), findsOneWidget);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.unauthenticated());
    await t.pumpAndSettle();
    expect(find.text('Other account'), findsNothing);
    expect(c.read(profileControllerProvider).valueOrNull, isNull);
  });
  testWidgets('Staff profile omits Customer notifications and transactions',
      (t) async {
    final repo = FakeProfile()
      ..value = UserProfile.fromJson(profileJson(role: 'STAFF'));
    await mount(t, repo, role: UserRole.staff);
    expect(find.text('Sự kiện phân công'), findsOneWidget);
    expect(find.text('Trung tâm thông báo'), findsNothing);
    expect(find.text('Vé của tôi'), findsNothing);
  });
  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (430.0, 1.3)]) {
    for (final page in ['profile', 'edit', 'password']) {
      testWidgets('$page real-font layout $width/$scale', (t) async {
        t.view.physicalSize = Size(width, 1100);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          t.view.resetPhysicalSize();
          t.view.resetDevicePixelRatio();
          t.platformDispatcher.clearTextScaleFactorTestValue();
        });
        await mount(t, FakeProfile(),
            path: page == 'profile'
                ? '/common/profile'
                : '/common/profile/$page');
        expect(t.takeException(), isNull);
        await expectLater(find.byType(MaterialApp),
            matchesGoldenFile('goldens/${page}_${width.toInt()}_$scale.png'));
        if (page != 'profile') {
          t.view.viewInsets = const FakeViewPadding(bottom: 300);
          await t.pump();
          await t.drag(
              find.byType(SingleChildScrollView).first, const Offset(0, -1600));
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          t.view.resetViewInsets();
        }
      });
    }
  }
}

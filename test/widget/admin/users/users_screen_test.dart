import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/theme/app_theme.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/widgets/app_text_field.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/admin/users/data/admin_users_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/users/domain/models/admin_user.dart';
import 'package:eventhub_mobile/features/admin/users/presentation/controllers/admin_users_controller.dart';
import 'package:eventhub_mobile/features/admin/users/presentation/screens/admin_users_screen.dart';
import '../../../support/admin_user_fixtures.dart';
import '../../../unit/router/app_router_test.dart' show TestAuth, signed;
import '../../../unit/core/auth_interceptor_test.dart' show makeClient;
import '../../../unit/core/network_error_test.dart' show FakeAdapter, response;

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
  Future<ProviderContainer> mount(WidgetTester t, FakeAdminUsers repo,
      {double width = 390,
      double scale = 1,
      double keyboard = 0,
      bool settle = true}) async {
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final c = ProviderContainer(overrides: [
      adminUsersRepositoryProvider.overrideWithValue(repo),
      apiClientProvider.overrideWithValue(
          makeClient(FakeAdapter((_) async => response('', 204)))),
      authControllerProvider
          .overrideWith(() => TestAuth(signed(UserRole.admin)))
    ]);
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    viewInsets: EdgeInsets.only(bottom: keyboard)),
                child: child!),
            home: const Scaffold(body: SafeArea(child: AdminUsersScreen())))));
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
    }
    return c;
  }

  Future<void> tap(WidgetTester t, String label) async {
    final target = find.text(label).last;
    await t.ensureVisible(target);
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Finder field(String key) => find.descendant(
      of: find.byKey(ValueKey('create-$key')),
      matching: find.byType(TextFormField));
  Future<void> fill(WidgetTester t) async {
    for (final (key, value) in [
      ('fullName', 'New User'),
      ('email', 'NEW@EXAMPLE.TEST'),
      ('phone', '123'),
      ('password', 'fixture-only-secret')
    ]) {
      await t.ensureVisible(field(key));
      await t.enterText(field(key), value);
    }
    await t.pumpAndSettle();
  }

  testWidgets('server search all filters local detail no extra GET', (t) async {
    final repo = FakeAdminUsers();
    await mount(t, repo);
    await t.enterText(find.byType(TextFormField).first, 'Name%!_');
    await t.pump(const Duration(milliseconds: 399));
    expect(repo.queries, hasLength(1));
    await t.pump(const Duration(milliseconds: 1));
    await t.pumpAndSettle();
    expect(repo.queries.last, ('Name%!_', null, 0));
    for (final role in adminUserRoles) {
      final chip = find.widgetWithText(ChoiceChip, adminRoleLabel(role));
      await t.ensureVisible(chip);
      await t.tap(chip);
      await t.pumpAndSettle();
      expect(repo.queries.last, ('Name%!_', role, 0));
    }
    final reads = repo.queries.length;
    await tap(t, 'Xem tài khoản');
    expect(repo.queries, hasLength(reads));
    expect(repo.mutations, isEmpty);
  });
  testWidgets('create validation confirmation and password cleanup', (t) async {
    final repo = FakeAdminUsers();
    CreateAdminUser? submitted;
    repo.onCreate = (r) async {
      submitted = r;
      return AdminUser.fromJson({'id': 3, ...r.body, 'status': 'ACTIVE'});
    };
    await mount(t, repo);
    await tap(t, 'Thêm người dùng');
    await tap(t, 'Kiểm tra và tạo');
    expect(find.text('Vui lòng nhập trường này.'), findsNWidgets(4));
    expect(repo.mutations, isEmpty);
    await fill(t);
    await tap(t, 'Kiểm tra và tạo');
    expect(repo.mutations, isEmpty);
    expect(find.text('Xác nhận tạo tài khoản'), findsOneWidget);
    expect(find.textContaining('fixture-only-secret'), findsNothing);
    await tap(t, 'Xác nhận tạo');
    expect(repo.mutations, ['create']);
    expect(submitted!.email, 'new@example.test');
    expect(
        t
            .widget<AppTextField>(find.byKey(const ValueKey('create-password')))
            .controller!
            .text,
        isEmpty);
    expect(
        t
            .widget<AppTextField>(find.byKey(const ValueKey('create-email')))
            .controller!
            .text,
        isEmpty);
    expect(find.textContaining('Backend đã xác nhận'), findsOneWidget);
  });
  testWidgets('cancel sends nothing closing erases draft', (t) async {
    final repo = FakeAdminUsers();
    await mount(t, repo);
    await tap(t, 'Thêm người dùng');
    await fill(t);
    await tap(t, 'Kiểm tra và tạo');
    await tap(t, 'Hủy');
    await tap(t, 'Đóng');
    await tap(t, 'Thêm người dùng');
    expect(
        t
            .widget<AppTextField>(find.byKey(const ValueKey('create-password')))
            .controller!
            .text,
        isEmpty);
    expect(repo.mutations, isEmpty);
  });
  testWidgets('duplicate email field error editing permits confirmation',
      (t) async {
    final repo = FakeAdminUsers()
      ..onCreate = (_) async => throw ServerException(
          status: 409, message: 'private', code: 'EMAIL_ALREADY_EXISTS');
    await mount(t, repo);
    await tap(t, 'Thêm người dùng');
    await fill(t);
    await tap(t, 'Kiểm tra và tạo');
    await tap(t, 'Xác nhận tạo');
    expect(find.text('Email đã được sử dụng.'), findsWidgets);
    expect(
        t
            .widget<AppTextField>(find.byKey(const ValueKey('create-password')))
            .controller!
            .text,
        isEmpty);
    await t.enterText(field('email'), 'different@example.test');
    await t.enterText(field('password'), 'new-fixture-secret');
    await tap(t, 'Kiểm tra và tạo');
    expect(find.text('Xác nhận tạo tài khoản'), findsOneWidget);
    expect(repo.mutations, hasLength(1));
  });
  testWidgets('UNKNOWN survives reopen no replay explicit acknowledgement',
      (t) async {
    final repo = FakeAdminUsers()
      ..onCreate = (_) async =>
          throw const NetworkException(NetworkFailureKind.timeout, 'timeout');
    await mount(t, repo);
    await tap(t, 'Thêm người dùng');
    await fill(t);
    await tap(t, 'Kiểm tra và tạo');
    await tap(t, 'Xác nhận tạo');
    expect(find.textContaining('Kết quả chưa xác định'), findsOneWidget);
    expect(repo.mutations, hasLength(1));
    await tap(t, 'Đóng');
    await tap(t, 'Thêm người dùng');
    expect(find.textContaining('Kết quả chưa xác định'), findsOneWidget);
    await tap(t, 'Đã đối chiếu, nhập yêu cầu mới');
    expect(repo.mutations, hasLength(1));
    expect(
        t
            .widget<AppTextField>(find.byKey(const ValueKey('create-password')))
            .controller!
            .text,
        isEmpty);
  });
  testWidgets(
      'lock unlock require confirmations and refresh authoritative status',
      (t) async {
    var status = 'ACTIVE';
    final repo = FakeAdminUsers();
    repo.onList = (_, __, ___) async => AdminUsersPage.fromJson(
        usersPageJson(items: [adminUserJson(status: status)]));
    repo.onStatus = (id, next) async {
      status = next;
      return AdminUser.fromJson(adminUserJson(id: id, status: next));
    };
    await mount(t, repo);
    await tap(t, 'Xem tài khoản');
    await tap(t, 'Khóa tài khoản');
    expect(repo.mutations, isEmpty);
    await tap(t, 'Hủy');
    expect(repo.mutations, isEmpty);
    await tap(t, 'Khóa tài khoản');
    await tap(t, 'Xác nhận thay đổi');
    expect(repo.mutations, ['2/LOCKED']);
    await tap(t, 'Mở khóa');
    await tap(t, 'Xác nhận thay đổi');
    expect(repo.mutations, ['2/LOCKED', '2/ACTIVE']);
  });
  testWidgets('self lock disabled', (t) async {
    final repo = FakeAdminUsers()
      ..onList = (_, __, ___) async => AdminUsersPage.fromJson(
          usersPageJson(items: [adminUserJson(id: 1, role: 'ADMIN')]));
    await mount(t, repo);
    await tap(t, 'Xem tài khoản');
    expect(
        find.text('Không thể khóa tài khoản đang đăng nhập.'), findsOneWidget);
    await tap(t, 'Khóa tài khoản');
    expect(find.text('Xác nhận khóa tài khoản'), findsNothing);
    expect(repo.mutations, isEmpty);
  });
  testWidgets('stale status confirmation cannot send', (t) async {
    final repo = FakeAdminUsers();
    final c = await mount(t, repo);
    await tap(t, 'Xem tài khoản');
    await tap(t, 'Khóa tài khoản');
    await c.read(adminUsersProvider.notifier).refresh();
    await t.pumpAndSettle();
    expect(find.textContaining('Danh sách đã thay đổi'), findsOneWidget);
    await tap(t, 'Xác nhận thay đổi');
    expect(repo.mutations, isEmpty);
  });
  testWidgets('account switch clears password and PII', (t) async {
    final repo = FakeAdminUsers();
    final c = await mount(t, repo);
    await tap(t, 'Thêm người dùng');
    await fill(t);
    final password = t
        .widget<AppTextField>(find.byKey(const ValueKey('create-password')))
        .controller!;
    (c.read(authControllerProvider.notifier) as TestAuth).emit(
        const AuthState.authenticated(User(id: 9, role: UserRole.customer)));
    await t.pumpAndSettle();
    expect(find.textContaining('NEW@EXAMPLE.TEST'), findsNothing);
    expect(find.text('Tạo người dùng'), findsNothing);
    expect(password.text, isEmpty);
    expect(repo.mutations, isEmpty);
  });
  testWidgets('background clears password and confirmation no resume mutation',
      (t) async {
    final repo = FakeAdminUsers();
    await mount(t, repo);
    await tap(t, 'Thêm người dùng');
    await fill(t);
    await tap(t, 'Kiểm tra và tạo');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(find.text('Xác nhận tạo tài khoản'), findsNothing);
    expect(
        t
            .widget<AppTextField>(find.byKey(const ValueKey('create-password')))
            .controller!
            .text,
        isEmpty);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(repo.mutations, isEmpty);
  });
  for (final mode in ['loading', 'empty', 'error']) {
    testWidgets('$mode state and retry', (t) async {
      final gate = Completer<AdminUsersPage>();
      final repo = FakeAdminUsers();
      repo.onList = (_, __, ___) async => switch (mode) {
            'loading' => gate.future,
            'empty' =>
              AdminUsersPage.fromJson(usersPageJson(pages: 0, items: [])),
            _ => throw const NetworkException(
                NetworkFailureKind.offline, 'offline')
          };
      final c = await mount(t, repo, settle: mode != 'loading');
      await expectLater(
          find.byType(Scaffold), matchesGoldenFile('goldens/$mode.png'));
      if (mode == 'loading') {
        gate.complete(AdminUsersPage.fromJson(usersPageJson()));
        await t.pumpAndSettle();
      }
      if (mode == 'empty') {
        expect(find.text('Không có người dùng'), findsOneWidget);
      }
      if (mode == 'error') {
        repo.onList = null;
        await tap(t, 'Thử lại');
        expect(c.read(adminUsersProvider).hasError, isFalse);
      }
    });
  }
  for (final width in [320.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('responsive list form confirmation ${width.toInt()} $scale',
          (t) async {
        final repo = FakeAdminUsers()
          ..onList = (_, __, ___) async => AdminUsersPage.fromJson(
                  usersPageJson(items: [
                adminUserJson(
                    name:
                        'Nguyễn Minh An — Tên người dùng dài để kiểm tra bố cục')
              ]));
        await mount(t, repo, width: width, scale: scale);
        await expectLater(find.byType(Scaffold),
            matchesGoldenFile('goldens/list_${width.toInt()}_$scale.png'));
        await tap(t, 'Thêm người dùng');
        await fill(t);
        await expectLater(find.byType(Dialog),
            matchesGoldenFile('goldens/form_${width.toInt()}_$scale.png'));
        await tap(t, 'Kiểm tra và tạo');
        await expectLater(find.byType(Dialog),
            matchesGoldenFile('goldens/confirm_${width.toInt()}_$scale.png'));
        expect(t.takeException(), isNull);
        expect(repo.mutations, isEmpty);
      });
    }
  }
  testWidgets('keyboard form scrollable narrow large text', (t) async {
    await mount(t, FakeAdminUsers(), width: 320, scale: 1.3, keyboard: 280);
    await tap(t, 'Thêm người dùng');
    await fill(t);
    await tap(t, 'Kiểm tra và tạo');
    expect(find.text('Xác nhận tạo tài khoản'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/app/theme/app_theme.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/core/widgets/confirmation_dialog.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/admin/categories/data/admin_categories_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/categories/domain/models/admin_category.dart';
import 'package:eventhub_mobile/features/admin/categories/presentation/controllers/admin_categories_controller.dart';
import 'package:eventhub_mobile/features/admin/categories/presentation/screens/admin_categories_screen.dart';
import '../../../support/admin_category_fixtures.dart';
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
  Future<ProviderContainer> mount(WidgetTester t, FakeAdminCategories repo,
      {double width = 390,
      double scale = 1,
      double keyboard = 0,
      bool settle = true}) async {
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final c = ProviderContainer(overrides: [
      adminCategoriesRepositoryProvider.overrideWithValue(repo),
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
            home: const Scaffold(
                body: SafeArea(child: AdminCategoriesScreen())))));
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
    }
    return c;
  }

  Finder field(String name) => find
          .descendant(
              of: find.byKey(ValueKey('category-$name')),
              matching: find.byType(TextFormField))
          .evaluate()
          .isNotEmpty
      ? find.descendant(
          of: find.byKey(ValueKey('category-$name')),
          matching: find.byType(TextFormField))
      : find.byKey(ValueKey('category-$name'));
  Future<void> tap(WidgetTester t, String label) async {
    final finder = find.text(label).last;
    await t.ensureVisible(finder);
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> fill(WidgetTester t,
      {String name = 'Tên mới', String description = 'Mô tả mới'}) async {
    await t.ensureVisible(field('name'));
    await t.enterText(field('name'), name);
    await t.ensureVisible(field('description'));
    await t.enterText(field('description'), description);
    await t.pumpAndSettle();
  }

  testWidgets('list pagination ordering no unsupported search or detail calls',
      (t) async {
    final repo = FakeAdminCategories()
      ..onList = (p) async => AdminCategoryPage.fromJson(categoryPageJson(
          page: p, pages: 2, items: [adminCategoryJson(id: p == 0 ? 20 : 2)]));
    await mount(t, repo);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Trang 1/2'), findsOneWidget);
    await tap(t, 'Trang sau');
    expect(repo.reads, [0, 1]);
    expect(find.text('Trang 2/2'), findsOneWidget);
    await tap(t, 'Trang trước');
    expect(repo.reads, [0, 1, 0]);
    await tap(t, 'Sửa');
    expect(repo.reads, [0, 1, 0]);
    expect(repo.writes, isEmpty);
  });
  testWidgets('required fields create confirmation and authoritative success',
      (t) async {
    final repo = FakeAdminCategories();
    await mount(t, repo);
    await tap(t, 'Thêm danh mục');
    await tap(t, 'Kiểm tra và lưu');
    expect(find.text('Vui lòng nhập trường này.'), findsNWidgets(2));
    await fill(t);
    await tap(t, 'Kiểm tra và lưu');
    expect(repo.writes, isEmpty);
    expect(find.text('Xác nhận tạo danh mục'), findsOneWidget);
    await tap(t, 'Xác nhận lưu');
    expect(repo.writes, ['POST']);
    expect(find.textContaining('Hệ thống đã xác nhận'), findsOneWidget);
  });
  testWidgets(
      'edit prefill and duplicate conflict preserve draft; resend only deliberate',
      (t) async {
    final repo = FakeAdminCategories()
      ..onSave = (_, __) async => throw ServerException(
          status: 409,
          code: 'CATEGORY_NAME_ALREADY_EXISTS',
          message: 'duplicate');
    await mount(t, repo);
    await tap(t, 'Sửa');
    expect(t.widget<TextFormField>(field('name')).controller!.text, 'Âm nhạc');
    await fill(t);
    await tap(t, 'Kiểm tra và lưu');
    await tap(t, 'Xác nhận lưu');
    expect(repo.writes, ['PUT/2']);
    expect(t.widget<TextFormField>(field('name')).controller!.text, 'Tên mới');
    expect(t.widget<TextFormField>(field('description')).controller!.text,
        'Mô tả mới');
    expect(find.text('Tên danh mục đã tồn tại.'), findsOneWidget);
    await t.enterText(field('name'), 'Tên khác');
    await t.pump();
    await tap(t, 'Kiểm tra và lưu');
    expect(find.text('Xác nhận sửa danh mục'), findsOneWidget);
    expect(repo.writes, hasLength(1));
  });
  testWidgets(
      'delete names exact target cancel sends zero then confirmed deletion',
      (t) async {
    var deleted = false;
    final repo = FakeAdminCategories();
    repo.onDelete = (_) async {
      deleted = true;
    };
    repo.onList = (_) async => AdminCategoryPage.fromJson(
        categoryPageJson(pages: deleted ? 0 : 1, items: deleted ? [] : null));
    await mount(t, repo);
    await tap(t, 'Xóa');
    await tap(t, 'Kiểm tra và xóa');
    expect(find.textContaining('Mã danh mục: 2'), findsOneWidget);
    expect(repo.writes, isEmpty);
    await tap(t, 'Hủy');
    expect(repo.writes, isEmpty);
    await tap(t, 'Kiểm tra và xóa');
    await tap(t, 'Xác nhận xóa');
    expect(repo.writes, ['DELETE/2']);
    expect(find.text('Chưa có danh mục'), findsOneWidget);
  });
  testWidgets('in-use denial has no force-delete and keeps category',
      (t) async {
    final repo = FakeAdminCategories()
      ..onDelete = (_) async => throw ServerException(
          status: 409, code: 'CATEGORY_IN_USE', message: 'in use');
    await mount(t, repo);
    await tap(t, 'Xóa');
    await tap(t, 'Kiểm tra và xóa');
    await tap(t, 'Xác nhận xóa');
    expect(find.text('Danh mục đang được sự kiện sử dụng nên không thể xóa.'),
        findsWidgets);
    expect(repo.writes, hasLength(1));
    expect(find.textContaining('Hệ thống đã xác nhận'), findsNothing);
    await expectLater(
        find.byType(Dialog), matchesGoldenFile('goldens/in_use.png'));
  });
  testWidgets(
      'timeout deletion UNKNOWN survives reopen, never inferred from absence',
      (t) async {
    final repo = FakeAdminCategories()
      ..onDelete = (_) async =>
          throw const NetworkException(NetworkFailureKind.timeout, 'timeout');
    await mount(t, repo);
    await tap(t, 'Xóa');
    await tap(t, 'Kiểm tra và xóa');
    await tap(t, 'Xác nhận xóa');
    expect(find.textContaining('Kết quả chưa xác định'), findsWidgets);
    await tap(t, 'Đóng');
    await tap(t, 'Xóa');
    expect(find.textContaining('Kết quả chưa xác định'), findsWidgets);
    expect(repo.writes, ['DELETE/2']);
  });
  testWidgets('stale confirmation disabled until explicit review of fresh row',
      (t) async {
    final repo = FakeAdminCategories();
    final c = await mount(t, repo);
    await tap(t, 'Sửa');
    await fill(t);
    await tap(t, 'Kiểm tra và lưu');
    await c.read(adminCategoriesProvider.notifier).refresh();
    await t.pumpAndSettle();
    expect(find.textContaining('Dữ liệu đã thay đổi'), findsOneWidget);
    await tap(t, 'Xác nhận lưu');
    expect(repo.writes, isEmpty);
    await tap(t, 'Hủy');
    await tap(t, 'Dùng bản vừa tải, giữ nội dung nhập');
    expect(t.widget<TextFormField>(field('name')).controller!.text, 'Tên mới');
  });
  testWidgets('old account form cleared and cannot submit', (t) async {
    final repo = FakeAdminCategories();
    final c = await mount(t, repo);
    await tap(t, 'Sửa');
    await fill(t);
    final controller = t.widget<TextFormField>(field('name')).controller!;
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.authenticated(User(id: 9, role: UserRole.admin)));
    await t.pumpAndSettle();
    expect(controller.text, isEmpty);
    expect(find.text('Sửa danh mục'), findsNothing);
    expect(repo.writes, isEmpty);
  });
  testWidgets('old create confirmation callback cannot cross Admin accounts',
      (t) async {
    final repo = FakeAdminCategories();
    final c = await mount(t, repo);
    await tap(t, 'Thêm danh mục');
    await fill(t);
    await tap(t, 'Kiểm tra và lưu');
    final confirm = t
        .widget<ConfirmationDialog>(find.byType(ConfirmationDialog))
        .onConfirm!;
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.authenticated(User(id: 9, role: UserRole.admin)));
    confirm();
    await t.pumpAndSettle();
    expect(repo.writes, isEmpty);
  });
  testWidgets('background closes confirmation; resume GET only', (t) async {
    final repo = FakeAdminCategories();
    await mount(t, repo);
    await tap(t, 'Xóa');
    await tap(t, 'Kiểm tra và xóa');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(find.text('Xác nhận xóa danh mục'), findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(repo.writes, isEmpty);
  });
  for (final mode in ['loading', 'empty', 'error']) {
    testWidgets('$mode and retry', (t) async {
      final gate = Completer<AdminCategoryPage>();
      final repo = FakeAdminCategories()
        ..onList = (_) async => switch (mode) {
              'loading' => gate.future,
              'empty' => AdminCategoryPage.fromJson(
                  categoryPageJson(pages: 0, items: [])),
              _ => throw StateError('offline')
            };
      await mount(t, repo, settle: mode != 'loading');
      await expectLater(
          find.byType(Scaffold), matchesGoldenFile('goldens/$mode.png'));
      if (mode == 'loading') {
        gate.complete(AdminCategoryPage.fromJson(categoryPageJson()));
        await t.pumpAndSettle();
      }
      if (mode == 'error') {
        repo.onList = null;
        await tap(t, 'Thử lại');
        expect(find.text('Âm nhạc'), findsOneWidget);
      }
    });
  }
  for (final width in [320.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('list edit delete responsive ${width.toInt()} $scale',
          (t) async {
        final repo = FakeAdminCategories()
          ..onList =
              (_) async => AdminCategoryPage.fromJson(categoryPageJson(items: [
                    adminCategoryJson(
                        name: 'Danh mục nghệ thuật và biểu diễn cộng đồng',
                        description:
                            'Mô tả dài để kiểm tra xuống dòng và khả năng đọc khi tăng cỡ chữ trên màn hình nhỏ.')
                  ]));
        await mount(t, repo, width: width, scale: scale);
        await expectLater(find.byType(Scaffold),
            matchesGoldenFile('goldens/list_${width.toInt()}_$scale.png'));
        await tap(t, 'Sửa');
        await expectLater(find.byType(Dialog),
            matchesGoldenFile('goldens/form_${width.toInt()}_$scale.png'));
        await tap(t, 'Đóng');
        await tap(t, 'Xóa');
        await tap(t, 'Kiểm tra và xóa');
        await expectLater(find.byType(Dialog),
            matchesGoldenFile('goldens/delete_${width.toInt()}_$scale.png'));
        expect(t.takeException(), isNull);
      });
    }
  }
  testWidgets('keyboard narrow form scroll and multiline description',
      (t) async {
    await mount(t, FakeAdminCategories(),
        width: 320, scale: 1.3, keyboard: 280);
    await tap(t, 'Thêm danh mục');
    await fill(t, description: 'Dòng một\nDòng hai');
    await tap(t, 'Kiểm tra và lưu');
    expect(find.text('Xác nhận tạo danh mục'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}

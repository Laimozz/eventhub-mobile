import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eventhub_mobile/core/errors/exceptions.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/auth/domain/models/auth_state.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user.dart';
import 'package:eventhub_mobile/features/auth/domain/models/user_role.dart';
import 'package:eventhub_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:eventhub_mobile/features/admin/categories/data/admin_categories_repository_impl.dart';
import 'package:eventhub_mobile/features/admin/categories/domain/models/admin_category.dart';
import 'package:eventhub_mobile/features/admin/categories/presentation/controllers/admin_categories_controller.dart';
import 'package:eventhub_mobile/features/events/data/event_repository_impl.dart';
import 'package:eventhub_mobile/features/events/domain/models/category.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/home_events_controller.dart';
import 'package:eventhub_mobile/features/events/presentation/controllers/explore_events_controller.dart';
import '../../../support/admin_category_fixtures.dart';
import '../../../support/event_fixtures.dart';
import '../../router/app_router_test.dart' show TestAuth, signed;
import '../../core/auth_interceptor_test.dart' show makeClient;
import '../../core/network_error_test.dart' show FakeAdapter, response;

class PublicCategories extends FixtureEventRepository {
  Future<List<EventCategory>> Function()? fetchCategories;
  @override
  Future<List<EventCategory>> getCategories() async {
    categoryCalls++;
    return fetchCategories == null ? [] : fetchCategories!();
  }
}

void main() {
  ProviderContainer mount(FakeAdminCategories repo,
      {AuthState? auth, PublicCategories? public}) {
    final c = ProviderContainer(overrides: [
      adminCategoriesRepositoryProvider.overrideWithValue(repo),
      apiClientProvider.overrideWithValue(
          makeClient(FakeAdapter((_) async => response('', 204)))),
      authControllerProvider
          .overrideWith(() => TestAuth(auth ?? signed(UserRole.admin))),
      eventRepositoryProvider.overrideWithValue(public ?? PublicCategories())
    ]);
    addTearDown(c.dispose);
    c.listen(adminCategoriesProvider, (_, __) {});
    c.read(adminCategoryActionProvider);
    return c;
  }

  Future<void> settle(ProviderContainer c) async {
    await c.pump();
    await c.read(adminCategoriesProvider.notifier).ready;
  }

  AdminCategory row(ProviderContainer c) =>
      c.read(adminCategoriesProvider).requireValue!.page.items.first;
  test(
      'page boundaries, duplicate navigation and failed next page preserve current',
      () async {
    final gate = Completer<AdminCategoryPage>();
    final repo = FakeAdminCategories()
      ..onList = (p) async => p == 0
          ? AdminCategoryPage.fromJson(categoryPageJson(pages: 2))
          : gate.future;
    final c = mount(repo);
    await settle(c);
    final list = c.read(adminCategoriesProvider.notifier);
    await list.go(-1);
    await list.go(0);
    final next = list.go(1);
    await list.go(1);
    gate.completeError(StateError('offline'));
    await next;
    expect(repo.reads, [0, 1]);
    expect(c.read(adminCategoriesProvider).requireValue!.page.page, 0);
    expect(c.read(adminCategoriesProvider).requireValue!.message, isNotNull);
    repo.onList = (p) async =>
        AdminCategoryPage.fromJson(categoryPageJson(page: p, pages: 2));
    await list.go(1);
    expect(c.read(adminCategoriesProvider).requireValue!.page.page, 1);
  });
  test(
      'delete final last-page item repairs to server last valid page; empty stays page0',
      () async {
    var pages = 2;
    final repo = FakeAdminCategories();
    repo.onList = (p) async => AdminCategoryPage.fromJson(categoryPageJson(
        page: p, pages: pages, items: p >= pages ? [] : [adminCategoryJson()]));
    repo.onDelete = (_) async {
      pages--;
    };
    final c = mount(repo);
    await settle(c);
    await c.read(adminCategoriesProvider.notifier).go(1);
    await c.read(adminCategoryActionProvider.notifier).delete(row(c));
    await settle(c);
    expect(repo.reads, [0, 1, 1, 0]);
    expect(c.read(adminCategoriesProvider).requireValue!.page.page, 0);
    await c.read(adminCategoryActionProvider.notifier).delete(row(c));
    await settle(c);
    expect(c.read(adminCategoriesProvider).requireValue!.page.items, isEmpty);
  });
  for (final auth in [
    const AuthState.unauthenticated(),
    const AuthState.initial(),
    const AuthState.recoveryRequired(),
    ...UserRole.values.where((r) => r != UserRole.admin).map(signed)
  ]) {
    test('unauthorized ${auth.status}/${auth.user?.role} zero reads/writes',
        () async {
      final repo = FakeAdminCategories();
      final c = mount(repo, auth: auth);
      await settle(c);
      await c
          .read(adminCategoryActionProvider.notifier)
          .save(SaveAdminCategory('Name', 'Desc'));
      await c
          .read(adminCategoryActionProvider.notifier)
          .delete(categoryFixture());
      expect(repo.reads, isEmpty);
      expect(repo.writes, isEmpty);
    });
  }
  test('stale edit/delete row blocked after refresh; restore enables reads',
      () async {
    final repo = FakeAdminCategories();
    final c = mount(repo, auth: const AuthState.initial());
    await settle(c);
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(signed(UserRole.admin));
    await settle(c);
    final old = row(c);
    await c.read(adminCategoriesProvider.notifier).refresh();
    final actions = c.read(adminCategoryActionProvider.notifier);
    await actions.delete(old);
    await actions.save(SaveAdminCategory('New', 'Desc'), source: old);
    expect(repo.writes, isEmpty);
  });
  for (final operation in ['create', 'edit', 'delete']) {
    test(
        '$operation single action UNKNOWN and explicit reconciliation no replay',
        () async {
      final gate = Completer<void>();
      final repo = FakeAdminCategories();
      repo.onSave = (_, __) async {
        await gate.future;
        return categoryFixture();
      };
      repo.onDelete = (_) => gate.future;
      final c = mount(repo);
      await settle(c);
      final actions = c.read(adminCategoryActionProvider.notifier),
          item = row(c);
      Future<void> send() => operation == 'delete'
          ? actions.delete(item)
          : actions.save(SaveAdminCategory('Name', 'Desc'),
              source: operation == 'edit' ? item : null);
      final first = send();
      await send();
      expect(repo.writes, hasLength(1));
      gate.completeError(
          const NetworkException(NetworkFailureKind.timeout, 'timeout'));
      await first;
      await settle(c);
      expect(c.read(adminCategoryActionProvider).phase,
          CategoryActionPhase.unknown);
      await send();
      expect(repo.writes, hasLength(1));
      expect(actions.acknowledge(), isTrue);
      expect(repo.writes, hasLength(1));
    });
  }
  for (final (code, status) in [
    ('VALIDATION_ERROR', 400),
    ('FORBIDDEN', 403),
    ('CATEGORY_NOT_FOUND', 404),
    ('CATEGORY_NAME_ALREADY_EXISTS', 409),
    ('CATEGORY_IN_USE', 409),
    ('DATA_CONFLICT', 409),
    ('ERROR', 500)
  ]) {
    test('maps $code preserves failure versus UNKNOWN and safe field errors',
        () async {
      final repo = FakeAdminCategories()
        ..onSave = (_, __) async => throw ServerException(
            status: status,
            code: code,
            message: 'private',
            errors: {'description': 'private'});
      final c = mount(repo);
      await settle(c);
      await c
          .read(adminCategoryActionProvider.notifier)
          .save(SaveAdminCategory('Name', 'Desc'));
      await settle(c);
      final action = c.read(adminCategoryActionProvider);
      expect(
          action.phase,
          status == 500
              ? CategoryActionPhase.unknown
              : status == 400 || code == 'CATEGORY_NAME_ALREADY_EXISTS'
                  ? CategoryActionPhase.failed
                  : CategoryActionPhase.blocked);
      expect(action.message, isNot(contains('private')));
      expect(action.fields.toString(), isNot(contains('private')));
      expect(repo.writes, hasLength(1));
    });
  }
  for (final transition in ['logout', 'account', 'role', 'epoch']) {
    test('late write and read discarded on $transition', () async {
      final gate = Completer<AdminCategory>();
      final repo = FakeAdminCategories()..onSave = (_, __) => gate.future;
      final c = mount(repo);
      await settle(c);
      final actions = c.read(adminCategoryActionProvider.notifier);
      final pending = actions.save(SaveAdminCategory('Name', 'Desc'));
      if (transition == 'epoch') {
        await c
            .read(apiClientProvider)
            .request<Object?>('/api/auth/logout', method: 'POST');
      } else {
        (c.read(authControllerProvider.notifier) as TestAuth)
            .emit(switch (transition) {
          'account' =>
            const AuthState.authenticated(User(id: 9, role: UserRole.admin)),
          'role' => signed(UserRole.customer),
          _ => const AuthState.unauthenticated()
        });
        await settle(c);
      }
      gate.complete(categoryFixture());
      await pending;
      expect(c.read(adminCategoryActionProvider).phase,
          isNot(CategoryActionPhase.confirmed));
    });
  }
  test(
      'public Home and Explore category caches refreshed after confirmed mutation',
      () async {
    final public = PublicCategories();
    var label = 'old';
    public.fetchCategories = () async => [EventCategory(id: 1, name: label)];
    final c = mount(FakeAdminCategories(), public: public);
    c.listen(homeEventsControllerProvider, (_, __) {});
    c.listen(categoriesProvider, (_, __) {});
    await c.read(homeEventsControllerProvider.future);
    await c.read(categoriesProvider.future);
    await settle(c);
    label = 'new';
    await c
        .read(adminCategoryActionProvider.notifier)
        .save(SaveAdminCategory('Name', 'Desc'));
    await settle(c);
    expect((await c.read(categoriesProvider.future)).single.name, 'new');
    expect(
        (await c.read(homeEventsControllerProvider.future))
            .categories
            .single
            .name,
        'new');
  });
  test('public Home pending old snapshot cannot survive category invalidation',
      () async {
    final gate = Completer<List<EventCategory>>();
    final public = PublicCategories()..fetchCategories = () => gate.future;
    final c = mount(FakeAdminCategories(), public: public);
    c.listen(homeEventsControllerProvider, (_, __) {});
    await settle(c);
    public.fetchCategories =
        () async => [const EventCategory(id: 1, name: 'new')];
    await c
        .read(adminCategoryActionProvider.notifier)
        .save(SaveAdminCategory('Name', 'Desc'));
    await settle(c);
    gate.complete([const EventCategory(id: 1, name: 'old')]);
    expect(
        (await c.read(homeEventsControllerProvider.future))
            .categories
            .single
            .name,
        'new');
  });
  test('late GET discarded after account switch; expiration hides fresh data',
      () async {
    final gate = Completer<AdminCategoryPage>();
    final repo = FakeAdminCategories()..onList = (_) => gate.future;
    final c = mount(repo);
    await Future<void>.delayed(Duration.zero);
    repo.onList = (_) async => AdminCategoryPage.fromJson(
        categoryPageJson(items: [adminCategoryJson(id: 9)]));
    (c.read(authControllerProvider.notifier) as TestAuth)
        .emit(const AuthState.authenticated(User(id: 9, role: UserRole.admin)));
    await settle(c);
    gate.complete(AdminCategoryPage.fromJson(categoryPageJson()));
    await c.pump();
    expect(row(c).id, 9);
    expect(repo.tokens.first!.isCancelled, isTrue);
    c.read(sessionExpiredEventProvider.notifier).state++;
    await settle(c);
    expect(c.read(adminCategoriesProvider).requireValue, isNull);
  });
  test(
      'late explicit Home refresh cannot overwrite invalidated category snapshot',
      () async {
    final public = PublicCategories();
    final c = mount(FakeAdminCategories(), public: public);
    c.listen(homeEventsControllerProvider, (_, __) {});
    await c.read(homeEventsControllerProvider.future);
    await settle(c);
    final gate = Completer<List<EventCategory>>();
    public.fetchCategories = () => gate.future;
    final oldRefresh = c.read(homeEventsControllerProvider.notifier).refresh();
    public.fetchCategories =
        () async => [const EventCategory(id: 1, name: 'new')];
    await c
        .read(adminCategoryActionProvider.notifier)
        .save(SaveAdminCategory('Name', 'Desc'));
    await settle(c);
    await c.read(homeEventsControllerProvider.future);
    gate.complete([const EventCategory(id: 1, name: 'old')]);
    await oldRefresh;
    expect(
        c
            .read(homeEventsControllerProvider)
            .requireValue
            .categories
            .single
            .name,
        'new');
  });
  test('background stops reads; resume GET only', () async {
    final repo = FakeAdminCategories();
    final c = mount(repo);
    await settle(c);
    c.read(adminCategoriesForegroundProvider.notifier).state = false;
    await settle(c);
    await c.read(adminCategoriesProvider.notifier).refresh();
    expect(repo.reads, [0]);
    c.read(adminCategoriesForegroundProvider.notifier).state = true;
    await settle(c);
    expect(repo.reads, [0, 0]);
    expect(repo.writes, isEmpty);
  });
}

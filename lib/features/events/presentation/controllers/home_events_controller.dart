import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/event_repository_impl.dart';
import '../../domain/models/category.dart';
import '../../domain/models/event_summary.dart';

final homeEventsControllerProvider =
    AsyncNotifierProvider<HomeEventsController, HomeEvents>(
        HomeEventsController.new);

final class HomeEvents {
  HomeEvents(this.events, List<EventCategory> categories)
      : categories = List.unmodifiable(categories);
  final PublicEventPage events;
  final List<EventCategory> categories;
}

/// A bounded public snapshot retained across tab visits. No private user data.
/// Explicit refresh/retry only; concurrent gestures share the same operation.
class HomeEventsController extends AsyncNotifier<HomeEvents> {
  Future<HomeEvents>? _pending;
  @override
  Future<HomeEvents> build() => _load();

  Future<HomeEvents> _load() =>
      _pending ??= _fetch().whenComplete(() => _pending = null);
  Future<HomeEvents> _fetch() async {
    final repository = ref.read(eventRepositoryProvider);
    final results = await Future.wait<Object>([
      repository.getPublicEvents(page: 0, size: 10),
      repository.getCategories(),
    ]);
    return HomeEvents(
        results[0] as PublicEventPage, results[1] as List<EventCategory>);
  }

  Future<void> refresh() async {
    if (_pending != null) {
      // Initial build/another refresh owns publication and error handling.
      try {
        await _pending;
      } catch (_) {/* Rendered by its owner. */}
      return;
    }
    state = const AsyncLoading();
    state = await AsyncValue.guard(_load);
  }
}

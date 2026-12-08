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
  int _generation = 0;
  @override
  Future<HomeEvents> build() {
    _generation++;
    _pending = null;
    ref.onDispose(() => _generation++);
    return _load();
  }

  Future<HomeEvents> _load() {
    if (_pending != null) return _pending!;
    final future = _fetch();
    late final Future<HomeEvents> pending;
    pending = future.whenComplete(() {
      if (identical(_pending, pending)) _pending = null;
    });
    return _pending = pending;
  }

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
    final generation = ++_generation;
    final result = await AsyncValue.guard(_load);
    if (generation == _generation) state = result;
  }
}

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/event_repository_impl.dart';
import '../../domain/models/event_filter.dart';
import '../../domain/models/event_summary.dart';

final eventFilterStateProvider =
    StateProvider<EventFilter>((ref) => const EventFilter());
final categoriesProvider =
    FutureProvider((ref) => ref.watch(eventRepositoryProvider).getCategories());
final exploreEventsControllerProvider =
    AsyncNotifierProvider<ExploreEventsController, ExploreEvents>(
        ExploreEventsController.new);

final class ExploreEvents {
  const ExploreEvents(this.page,
      {this.loadingMore = false, this.moreError = false});
  final PublicEventPage page;
  final bool loadingMore, moreError;
}

class ExploreEventsController extends AsyncNotifier<ExploreEvents> {
  int _generation = 0;
  String? _previousSearch;
  late StateController<EventFilter> _filters;
  EventFilter? _builtFilter;
  @override
  Future<ExploreEvents> build() async {
    final filter = ref.watch(eventFilterStateProvider);
    _filters = ref.read(eventFilterStateProvider.notifier);
    _builtFilter = filter;
    final repository = ref.watch(eventRepositoryProvider);
    final generation = ++_generation;
    final debounce =
        _previousSearch != null && _previousSearch != filter.search;
    _previousSearch = filter.search;
    Timer? timer;
    final gate = Completer<void>();
    ref.onDispose(() {
      _generation++;
      timer?.cancel();
      if (!gate.isCompleted) gate.complete();
    });
    if (debounce) {
      timer = Timer(const Duration(milliseconds: 400), gate.complete);
      await gate.future;
    }
    if (generation != _generation) throw StateError('Superseded search');
    final page = await repository.getPublicEvents(filter: filter);
    return ExploreEvents(page); // Riverpod discards superseded build Futures.
  }

  void updateSearch(String search) =>
      applyFilter(_filters.state.withSearch(search));
  void applyFilter(EventFilter filter) {
    if (filter != _filters.state) {
      _generation++; // Invalidate an in-flight next page before the rebuild.
      _filters.state = filter;
    }
  }

  void clear() => applyFilter(const EventFilter());
  void retry() => ref.invalidateSelf();
  Future<void> loadNextPage() async {
    if (_filters.state != _builtFilter) return;
    if (state.isLoading || !state.hasValue) return;
    final current = state.requireValue;
    if (current.loadingMore || !current.page.hasNext) return;
    final generation = _generation;
    final filter = ref.read(eventFilterStateProvider);
    final repository = ref.read(eventRepositoryProvider);
    state = AsyncData(ExploreEvents(current.page, loadingMore: true));
    try {
      final next = await repository.getPublicEvents(
          page: current.page.page + 1, filter: filter);
      if (generation != _generation) return;
      if (next.page != current.page.page + 1) {
        throw const FormatException('Unexpected page');
      }
      final byId = {for (final event in current.page.items) event.id: event};
      for (final event in next.items) {
        byId[event.id] = event;
      }
      state = AsyncData(ExploreEvents(PublicEventPage(
          items: byId.values.toList(),
          page: next.page,
          size: next.size,
          totalElements: next.totalElements,
          totalPages: next.totalPages)));
    } catch (_) {
      if (generation == _generation) {
        state = AsyncData(ExploreEvents(current.page, moreError: true));
      }
    }
  }
}

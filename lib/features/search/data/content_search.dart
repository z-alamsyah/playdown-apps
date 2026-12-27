// Search in files as you type (FILE-4), port of `GlobalSearch.svelte`:
// 200 ms debounce, a sequence number so a late answer for an older query is
// dropped (the desktop has no cancel, S-D15 deferred), the previous results
// stay on screen while the next search runs, empty query = no results.
//
// Owner: W4-D (search).

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'search_models.dart';
import 'search_source.dart';

/// Starts a one-shot timer (tests pass a fake).
typedef SearchTimer = Timer Function(Duration after, void Function() fn);

Timer _realTimer(Duration after, void Function() fn) => Timer(after, fn);

/// What the search shows.
@immutable
class ContentSearchState {
  const ContentSearchState({
    this.query = '',
    this.resultsFor = '',
    this.hits = const [],
    this.searching = false,
    this.error,
  });

  /// The trimmed text in the field.
  final String query;

  /// The query [hits] (or [error]) belong to (for highlighting).
  final String resultsFor;
  final List<SearchHit> hits;

  /// A search for [query] is waiting or running.
  final bool searching;

  /// Why the last search failed (readable), or null.
  final String? error;

  /// The desktop stopped at 500: "refine the query".
  bool get capped => hits.length >= maxSearchResults;

  /// Finished for the current text and found nothing.
  bool get empty => query.isNotEmpty && !searching && error == null && resultsFor == query && hits.isEmpty;

  List<SearchGroup> groups(String root) => groupHits(root, hits);

  ContentSearchState copyWith({
    String? query,
    String? resultsFor,
    List<SearchHit>? hits,
    bool? searching,
    String? error,
    bool clearError = false,
  }) => ContentSearchState(
    query: query ?? this.query,
    resultsFor: resultsFor ?? this.resultsFor,
    hits: hits ?? this.hits,
    searching: searching ?? this.searching,
    error: clearError ? null : (error ?? this.error),
  );
}

class ContentSearchController extends ChangeNotifier {
  ContentSearchController({
    required this.source,
    required this.computer,
    required this.root,
    this.debounce = const Duration(milliseconds: 200),
    SearchTimer? timer,
  }) : _timer = timer ?? _realTimer;

  final SearchSource source;
  final String computer;
  final String root;
  final Duration debounce;
  final SearchTimer _timer;

  ContentSearchState _state = const ContentSearchState();
  ContentSearchState get state => _state;

  Timer? _pending;
  int _seq = 0;
  bool _disposed = false;

  /// The field changed.
  void setQuery(String raw) {
    final q = raw.trim();
    if (q == _state.query && (_state.searching || _state.resultsFor == q)) return;
    _pending?.cancel();
    final my = ++_seq;
    if (q.isEmpty) {
      _set(const ContentSearchState());
      return;
    }
    _set(_state.copyWith(query: q, searching: true, clearError: true));
    _pending = _timer(debounce, () => unawaited(_run(q, my)));
  }

  /// Search the current text again now (Try again, pull to refresh).
  void retry() {
    final q = _state.query;
    if (q.isEmpty) return;
    _pending?.cancel();
    final my = ++_seq;
    _set(_state.copyWith(searching: true, clearError: true));
    unawaited(_run(q, my));
  }

  Future<void> _run(String q, int my) async {
    if (_disposed || my != _seq) return;
    try {
      final hits = await source.searchInFiles(computer, root, q);
      if (_disposed || my != _seq) return;
      _set(ContentSearchState(query: q, resultsFor: q, hits: List.unmodifiable(hits)));
    } catch (e) {
      if (_disposed || my != _seq) return;
      _set(ContentSearchState(query: q, resultsFor: q, error: searchErrorText(e)));
    }
  }

  void _set(ContentSearchState s) {
    if (_disposed) return;
    _state = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pending?.cancel();
    super.dispose();
  }
}

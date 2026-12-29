// Search in several project folders at once, of any computer (Desk: "On desk"
// and "All"): the same two searches as in one folder, a few folders of a
// computer at a time, each answer shown as it comes.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'content_search.dart' show SearchTimer;
import 'fuzzy.dart';
import 'search_models.dart';
import 'search_source.dart';

/// What one folder has for the text.
@immutable
class FolderFound {
  const FolderFound({this.names = const [], this.hits = const [], this.error});

  /// "Find file".
  final List<IndexedFile> names;

  /// "Search in files".
  final List<SearchHit> hits;

  /// Why it could not be searched.
  final String? error;

  bool get nothing => names.isEmpty && hits.isEmpty && error == null;
}

class FoldersSearch extends ChangeNotifier {
  FoldersSearch({required this.source, this.debounce = const Duration(milliseconds: 200), SearchTimer? timer})
    : _timer = timer ?? Timer.new;

  /// Searches of one computer at a time: each reads a whole project there.
  static const perComputer = 2;

  /// A file list is read again when it is older than this.
  static const keepList = Duration(seconds: 30);

  final SearchSource source;
  final Duration debounce;
  final SearchTimer _timer;

  List<SearchScope> _folders = const [];
  bool _byName = false;
  String _query = '';
  Map<SearchScope, FolderFound> _found = {};
  final _lists = <SearchScope, (DateTime, Future<FileIndex>)>{};
  Timer? _pending;
  int _seq = 0;
  bool _disposed = false;

  /// The text the answers are for.
  String get query => _query;

  /// Per folder, the ones that answered.
  Map<SearchScope, FolderFound> get found => _found;
  int get done => _found.length;
  bool get searching => _query.isNotEmpty && done < _folders.length;

  /// Nothing at all in any folder, and all of them answered.
  bool get empty => _query.isNotEmpty && !searching && _found.values.every((f) => f.nothing);

  /// Searches [folders] for [query]; only what differs from before is asked.
  void look(List<SearchScope> folders, String query, {required bool byName}) {
    final q = query.trim();
    if (q == _query && byName == _byName) {
      if (listEquals(folders, _folders)) return;
      // Folders came or went: the others keep their answers.
      _folders = List.of(folders);
      _found = {for (final f in folders) f: ?_found[f]};
    } else {
      _folders = List.of(folders);
      _query = q;
      _byName = byName;
      _found = {};
    }
    _again(debounce);
  }

  /// Asks the folders that failed again.
  void retry() {
    _found = {..._found}..removeWhere((_, f) => f.error != null);
    _again(Duration.zero);
  }

  void _again(Duration wait) {
    _pending?.cancel();
    final my = ++_seq;
    if (_query.isNotEmpty) _pending = _timer(wait, () => _run(my));
    notifyListeners();
  }

  void _run(int my) {
    final of = <String, List<SearchScope>>{};
    for (final f in _folders) {
      if (!_found.containsKey(f)) (of[f.computer] ??= []).add(f);
    }
    for (final left in of.values) {
      for (var i = 0; i < perComputer; i++) {
        unawaited(_work(my, left));
      }
    }
  }

  Future<void> _work(int my, List<SearchScope> left) async {
    while (left.isNotEmpty && !_disposed && my == _seq) {
      final f = left.removeAt(0);
      FolderFound found;
      try {
        found = _byName
            ? FolderFound(names: rankFiles((await _list(f)).files, _query))
            : FolderFound(hits: await source.searchInFiles(f.computer, f.root, _query));
      } catch (e) {
        found = FolderFound(error: searchErrorText(e));
      }
      if (_disposed || my != _seq) return;
      _found = {..._found, f: found};
      notifyListeners();
    }
  }

  Future<FileIndex> _list(SearchScope f) {
    final now = DateTime.now(), have = _lists[f];
    if (have != null && now.difference(have.$1) < keepList) return have.$2;
    final list = source.files(f.computer, f.root);
    _lists[f] = (now, list);
    // One that failed is not kept.
    list.then((_) {}, onError: (Object _) {
      _lists.remove(f);
    });
    return list;
  }

  @override
  void dispose() {
    _disposed = true;
    _pending?.cancel();
    super.dispose();
  }
}

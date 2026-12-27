// What the person has switched on for one open file: Edit / Preview,
// Annotate, Find (query, replacement, current match), Go to line, Changes,
// the phone's edit mode, the line to show highlighted, and the line at the
// top of the view (the Outline highlights the symbol it is in). Shared by
// the editor and the Outline (P8 sheet, tablet panel): a tap in the Outline
// asks the editor to reveal a line.
//
// Owner: W4-C (editor).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'doc_store.dart';
import 'file_kind.dart';
import 'outline.dart';

class EditorSession extends ChangeNotifier {
  EditorSession(this.key);

  final DocKey key;

  /// Markdown: rendered (null until the editor applies the pref once).
  bool? _preview;
  bool preview({required bool byDefault}) => hasPreview(key.path) && (_preview ??= byDefault);
  void setPreview(bool on) => _set(() => _preview = on);

  /// Annotate mode: a tap on a line adds a note.
  bool annotate = false;

  /// The find / replace bar.
  bool find = false;
  String query = '';
  String replacement = '';
  int matchIndex = 0;

  /// The go-to-line bar.
  bool goToLine = false;

  /// Changes: the diff against git HEAD.
  bool changes = false;

  /// Phone: ✎ edit mode (Save in the app bar).
  bool editing = false;

  /// A line shown highlighted (go to line, outline tap), from 1.
  int? highlightLine;

  /// The first line in view, from 1 (the Outline follows it).
  int topLine = 1;

  final _reveal = StreamController<int>.broadcast();

  /// Lines (from 1) the editor should scroll to.
  Stream<int> get reveals => _reveal.stream;

  void _set(void Function() f) {
    f();
    notifyListeners();
  }

  void toggleAnnotate() => _set(() => annotate = !annotate);

  void toggleFind() => _set(() {
    find = !find;
    if (find) goToLine = false;
  });

  void closeFind() => _set(() => find = false);

  void setQuery(String q) => _set(() {
    query = q;
    matchIndex = 0;
  });

  void setReplacement(String r) => replacement = r;

  void setMatch(int i) => _set(() => matchIndex = i);

  void toggleGoToLine() => _set(() {
    goToLine = !goToLine;
    if (goToLine) find = false;
  });

  void toggleChanges() => _set(() => changes = !changes);

  void setEditing(bool on) => _set(() {
    editing = on;
    if (!on) goToLine = false;
  });

  /// Shows [line] (from 1) highlighted and scrolls to it.
  void reveal(int line, {bool highlight = true}) {
    _set(() {
      if (highlight) highlightLine = line;
      goToLine = false;
      topLine = line;
    });
    if (!_reveal.isClosed) _reveal.add(line);
  }

  /// The view scrolled: [line] (from 1) is at the top.
  void setTopLine(int line) {
    if (line == topLine) return;
    _set(() => topLine = line);
  }

  @override
  void dispose() {
    unawaited(_reveal.close());
    super.dispose();
  }
}

/// The state of one open file's editor (kept while the app runs; closing
/// the file drops it with `ref.invalidate(editorSessionProvider(key))`,
/// see EditorActions.confirmClose).
final editorSessionProvider = Provider.family<EditorSession, DocKey>((ref, key) {
  final s = EditorSession(key);
  ref.onDispose(s.dispose);
  return s;
});

/// Outline of a document, recomputed only when its text changes.
class OutlineCache {
  String? _text;
  String? _lang;
  List<OutlineEntry> _list = const [];

  List<OutlineEntry> of(String text, String? language) {
    if (identical(text, _text) && language == _lang) return _list;
    _text = text;
    _lang = language;
    _list = outlineOf(text, language);
    return _list;
  }
}

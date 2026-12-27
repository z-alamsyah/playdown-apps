// Find and replace in one file (T3b find bar: "canRead | 2 of 4 | ↑ ↓ |
// Replace with… | Replace | All"). Case-insensitive like the desktop
// editor's search panel; a match never spans lines.
//
// Owner: W4-C (editor).

import 'package:flutter/foundation.dart';

/// A match: [line] from 0, [start] / [end] offsets in that line.
@immutable
class FindMatch {
  const FindMatch(this.line, this.start, this.end);
  final int line;
  final int start;
  final int end;

  @override
  bool operator ==(Object other) => other is FindMatch && other.line == line && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(line, start, end);

  @override
  String toString() => 'FindMatch($line:$start-$end)';
}

/// Every match of [query] in [text] (none for an empty query or one with a
/// line break).
List<FindMatch> findMatches(String text, String query, {bool caseSensitive = false}) {
  if (query.isEmpty || query.contains('\n')) return const [];
  final q = caseSensitive ? query : query.toLowerCase();
  final out = <FindMatch>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final l = caseSensitive ? lines[i] : lines[i].toLowerCase();
    var from = 0;
    while (true) {
      final at = l.indexOf(q, from);
      if (at < 0) break;
      out.add(FindMatch(i, at, at + q.length));
      from = at + (q.isEmpty ? 1 : q.length);
    }
  }
  return out;
}

/// Offset in [text] of the start of each line.
List<int> lineStarts(String text) {
  final starts = <int>[0];
  for (var i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) == 0x0A) starts.add(i + 1);
  }
  return starts;
}

/// [text] with match [m] replaced by [replacement].
String replaceMatch(String text, FindMatch m, String replacement) {
  final starts = lineStarts(text);
  if (m.line >= starts.length) return text;
  final s = starts[m.line] + m.start;
  final e = starts[m.line] + m.end;
  if (e > text.length) return text;
  return text.replaceRange(s, e, replacement);
}

/// [text] with every match of [query] replaced; also how many.
(String, int) replaceAllMatches(String text, String query, String replacement, {bool caseSensitive = false}) {
  final ms = findMatches(text, query, caseSensitive: caseSensitive);
  if (ms.isEmpty) return (text, 0);
  final starts = lineStarts(text);
  final b = StringBuffer();
  var last = 0;
  for (final m in ms) {
    final s = starts[m.line] + m.start;
    b
      ..write(text.substring(last, s))
      ..write(replacement);
    last = starts[m.line] + m.end;
  }
  b.write(text.substring(last));
  return (b.toString(), ms.length);
}

/// The match to show first: the first one at or after [line] (from 0).
int firstMatchFrom(List<FindMatch> ms, int line) {
  if (ms.isEmpty) return 0;
  final i = ms.indexWhere((m) => m.line >= line);
  return i < 0 ? 0 : i;
}

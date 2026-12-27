// Line diff (Myers, hand-written; FILE-3 "a line diff"): the git gutter
// (lines added / modified / deleted against HEAD, like the desktop's
// `editor/gitGutter.ts`) and the rows of the Changes view (HEAD → now, or
// the computer's text → yours for "Compare first").
//
// Owner: W4-C (editor).

enum DiffKind { equal, insert, delete }

class DiffOp {
  const DiffOp(this.kind, this.a, this.b);
  final DiffKind kind;

  /// Line index in the old text (equal / delete), else the old index the
  /// insertion sits before.
  final int a;

  /// Line index in the new text (equal / insert), else the new index the
  /// deletion sits before.
  final int b;

  @override
  String toString() => '${kind.name}($a,$b)';
}

/// Beyond this many differences the middle part counts as replaced (keeps
/// a huge rewrite from stalling the phone).
const maxDiffEdits = 4000;

List<String> splitLines(String text) => text.split('\n').map((l) => l.endsWith('\r') ? l.substring(0, l.length - 1) : l).toList();

/// The edit script turning [a] into [b].
List<DiffOp> diffLines(List<String> a, List<String> b) {
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var endA = a.length, endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }
  final ops = <DiffOp>[for (var i = 0; i < start; i++) DiffOp(DiffKind.equal, i, i)];
  ops.addAll(_myers(a, b, start, endA, start, endB));
  for (var k = 0; endA + k < a.length; k++) {
    ops.add(DiffOp(DiffKind.equal, endA + k, endB + k));
  }
  return ops;
}

List<DiffOp> _myers(List<String> a, List<String> b, int a0, int a1, int b0, int b1) {
  final n = a1 - a0, m = b1 - b0;
  if (n == 0 && m == 0) return const [];
  if (n == 0) return [for (var j = 0; j < m; j++) DiffOp(DiffKind.insert, a0, b0 + j)];
  if (m == 0) return [for (var i = 0; i < n; i++) DiffOp(DiffKind.delete, a0 + i, b0)];
  final max = n + m;
  final offset = max;
  var v = List<int>.filled(2 * max + 2, 0);
  final trace = <List<int>>[];
  var found = -1;
  for (var d = 0; d <= max && d <= maxDiffEdits; d++) {
    // v before step d, for k in -d..d (all the walk back reads).
    trace.add(v.sublist(offset - d, offset + d + 1));
    for (var k = -d; k <= d; k += 2) {
      int x;
      if (k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1])) {
        x = v[offset + k + 1];
      } else {
        x = v[offset + k - 1] + 1;
      }
      var y = x - k;
      while (x < n && y < m && a[a0 + x] == b[b0 + y]) {
        x++;
        y++;
      }
      v[offset + k] = x;
      if (x >= n && y >= m) {
        found = d;
        break;
      }
    }
    if (found >= 0) break;
  }
  if (found < 0) {
    // Too different: everything in the middle is replaced.
    return [
      for (var i = 0; i < n; i++) DiffOp(DiffKind.delete, a0 + i, b0),
      for (var j = 0; j < m; j++) DiffOp(DiffKind.insert, a1, b0 + j),
    ];
  }
  // Walk back through the trace.
  final rev = <DiffOp>[];
  var x = n, y = m;
  for (var d = found; d > 0; d--) {
    final vd = trace[d];
    int at(int k) => vd[k + d];
    final k = x - y;
    int prevK;
    if (k == -d || (k != d && at(k - 1) < at(k + 1))) {
      prevK = k + 1;
    } else {
      prevK = k - 1;
    }
    final prevX = at(prevK);
    final prevY = prevX - prevK;
    while (x > prevX && y > prevY) {
      x--;
      y--;
      rev.add(DiffOp(DiffKind.equal, a0 + x, b0 + y));
    }
    if (x == prevX) {
      y--;
      rev.add(DiffOp(DiffKind.insert, a0 + x, b0 + y));
    } else {
      x--;
      rev.add(DiffOp(DiffKind.delete, a0 + x, b0 + y));
    }
  }
  while (x > 0 && y > 0) {
    x--;
    y--;
    rev.add(DiffOp(DiffKind.equal, a0 + x, b0 + y));
  }
  return rev.reversed.toList();
}

/// A git gutter mark on a line of the current text.
enum GutterMark { added, modified, deleted }

/// The gutter of [current] against [head] (line numbers from 1): a run of
/// new lines is "added", lines that replace old ones "modified", and a pure
/// deletion marks the line where it happened.
Map<int, GutterMark> gutterMarks(String head, String current) {
  final a = splitLines(head), b = splitLines(current);
  final ops = diffLines(a, b);
  final out = <int, GutterMark>{};
  var i = 0;
  while (i < ops.length) {
    if (ops[i].kind == DiffKind.equal) {
      i++;
      continue;
    }
    var dels = 0;
    final inserts = <int>[];
    var at = ops[i].b;
    while (i < ops.length && ops[i].kind != DiffKind.equal) {
      if (ops[i].kind == DiffKind.delete) {
        dels++;
        at = ops[i].b;
      } else {
        inserts.add(ops[i].b);
      }
      i++;
    }
    if (inserts.isEmpty) {
      final line = (at.clamp(0, b.isEmpty ? 0 : b.length - 1)) + 1;
      out.putIfAbsent(line, () => GutterMark.deleted);
    } else {
      final mark = dels > 0 ? GutterMark.modified : GutterMark.added;
      for (final j in inserts) {
        out[j + 1] = mark;
      }
    }
  }
  return out;
}

enum DiffRowKind { context, added, removed, gap }

/// One row of the Changes view.
class DiffRow {
  const DiffRow(this.kind, this.text, {this.oldLine, this.newLine, this.skipped = 0});
  final DiffRowKind kind;
  final String text;

  /// From 1; null for an added row (old) / removed row (new).
  final int? oldLine;
  final int? newLine;

  /// Gap rows: how many unchanged lines are folded away.
  final int skipped;
}

/// Unified rows from [oldText] to [newText] with [context] unchanged lines
/// around each change; unchanged runs beyond that fold into a gap row.
/// Empty when nothing changed.
List<DiffRow> diffRows(String oldText, String newText, {int context = 3}) {
  final a = splitLines(oldText), b = splitLines(newText);
  final ops = diffLines(a, b);
  if (ops.every((o) => o.kind == DiffKind.equal)) return const [];
  final keep = List<bool>.filled(ops.length, false);
  for (var i = 0; i < ops.length; i++) {
    if (ops[i].kind == DiffKind.equal) continue;
    for (var j = (i - context).clamp(0, ops.length - 1); j <= (i + context).clamp(0, ops.length - 1); j++) {
      keep[j] = true;
    }
  }
  final rows = <DiffRow>[];
  var skipped = 0;
  for (var i = 0; i < ops.length; i++) {
    final o = ops[i];
    if (!keep[i]) {
      skipped++;
      continue;
    }
    if (skipped > 0) {
      rows.add(DiffRow(DiffRowKind.gap, '', skipped: skipped));
      skipped = 0;
    }
    switch (o.kind) {
      case DiffKind.equal:
        rows.add(DiffRow(DiffRowKind.context, b[o.b], oldLine: o.a + 1, newLine: o.b + 1));
      case DiffKind.insert:
        rows.add(DiffRow(DiffRowKind.added, b[o.b], newLine: o.b + 1));
      case DiffKind.delete:
        rows.add(DiffRow(DiffRowKind.removed, a[o.a], oldLine: o.a + 1));
    }
  }
  if (skipped > 0) rows.add(DiffRow(DiffRowKind.gap, '', skipped: skipped));
  return rows;
}

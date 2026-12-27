// Quick open ranking (FILE-4): the Tauri subsequence score
// (`PD/src/lib/fuzzy.ts`, used by `QuickOpen.svelte`) over the relative path,
// lower-cased; at most 100 rows; an empty query lists the first 100 files in
// tree order.
//
// One addition for the phone (INFERRED): files whose NAME starts with or
// contains the query rank before pure subsequence matches, so "lis" puts
// `src/list.ts` above `lib/sessions.dart` (the Tauri score alone would not:
// "l…i…s" spreads over "lib/s" with a smaller gap). Within a tier the Tauri
// score decides, then the tree order.
//
// Owner: W4-D (search).

import 'search_models.dart';

/// Subsequence fuzzy match: every character of [q] must appear in [text] in
/// order. Lower = better, -1 = no match. Both in the same case (callers
/// lower-case them). Port of `fuzzyScore` in `PD/src/lib/fuzzy.ts`.
double fuzzyScore(String q, String text) {
  var ti = 0;
  var score = 0.0;
  var last = -1;
  for (final rune in q.runes) {
    final ch = String.fromCharCode(rune);
    final found = text.indexOf(ch, ti);
    if (found == -1) return -1;
    score += found - last - 1; // gaps penalty
    last = found;
    ti = found + ch.length;
  }
  return score + (text.length - q.length) * 0.05;
}

/// Tier of a match: 0 name starts with [q], 1 name contains it, 2 the path
/// contains it, 3 subsequence only. -1 = no match. [q] lower-cased.
int matchTier(String q, IndexedFile f) {
  final name = f.name.toLowerCase();
  final i = name.indexOf(q);
  if (i == 0) return 0;
  if (i > 0) return 1;
  final rel = f.rel.toLowerCase();
  if (rel.contains(q)) return 2;
  return fuzzyScore(q, rel) >= 0 ? 3 : -1;
}

/// The files quick open shows for [query], best first, at most [max].
List<IndexedFile> rankFiles(List<IndexedFile> files, String query, {int max = maxQuickOpenResults}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return files.length <= max ? List.of(files) : files.sublist(0, max);
  final scored = <(IndexedFile, int, double, int)>[];
  for (var i = 0; i < files.length; i++) {
    final f = files[i];
    final s = fuzzyScore(q, f.rel.toLowerCase());
    if (s < 0) continue;
    scored.add((f, matchTier(q, f), s, i));
  }
  scored.sort((a, b) {
    if (a.$2 != b.$2) return a.$2.compareTo(b.$2);
    if (a.$3 != b.$3) return a.$3.compareTo(b.$3);
    return a.$4.compareTo(b.$4);
  });
  return [for (final s in scored.take(max)) s.$1];
}

// Path helpers (ported from PD/src/lib/fileActions.ts + workspace.svelte.ts)
// and the P7c meta line ("6 items", "4.1 KB · 14:01").
//
// Paths are the computer's: '/' on macOS and Linux, '\' may appear on
// Windows. Helpers keep the separator the path already uses.
//
// Owner: W4-B (file browser).

import '../../../data/models.dart' show GitMark;
import 'files_port.dart';

/// The separator [path] uses ('\' when it has one and no '/').
String sepOf(String path) => path.contains('\\') && !path.contains('/') ? '\\' : '/';

/// [path] without trailing separators (a bare root stays as it is).
String trimSep(String path) {
  var p = path;
  while (p.length > 1 && (p.endsWith('/') || p.endsWith('\\'))) {
    p = p.substring(0, p.length - 1);
  }
  return p;
}

/// `parentDir` of fileActions.ts: the folder holding [path].
String parentDir(String path) {
  final p = trimSep(path);
  final i = p.lastIndexOf(RegExp(r'[/\\]'));
  if (i < 0) return p;
  if (i == 0) return p.substring(0, 1);
  return p.substring(0, i);
}

/// The last part of [path] (`/a/b/c.ts` → `c.ts`).
String baseName(String path) {
  final parts = path.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).toList();
  return parts.isEmpty ? path : parts.last;
}

/// [dir] + [name] with [dir]'s separator. [name] may hold '/' (new file
/// `a/b.ts`): each part is joined.
String joinPath(String dir, String name) {
  final sep = sepOf(dir);
  final parts = name.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty);
  final base = trimSep(dir);
  return [if (base == '/' || base == '\\') '' else base, ...parts].join(sep);
}

/// Same path, ignoring trailing separators.
bool samePath(String a, String b) => trimSep(a) == trimSep(b);

/// [path] is [dir] or lies inside it.
bool isUnder(String path, String dir) {
  final p = trimSep(path), d = trimSep(dir);
  if (p == d) return true;
  if (d == '/' || d == '\\') return p.startsWith(d);
  return p.startsWith('$d/') || p.startsWith('$d\\');
}

/// [path] relative to [root] ('' for the root itself; [path] unchanged when
/// outside it). `relativeOf` of workspace.svelte.ts.
String relativeTo(String root, String path) {
  final r = trimSep(root), p = trimSep(path);
  if (p == r) return '';
  if (!isUnder(p, r)) return p;
  return p.substring(r == '/' || r == '\\' ? 1 : r.length + 1);
}

/// The parts of a relative path ('src/chats' → ['src', 'chats']).
List<String> relParts(String rel) => rel.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty && s != '.').toList();

/// `topLevel` of fileActions.ts: drops paths inside another listed folder
/// (moving or deleting the folder takes them along). Keeps the order.
List<String> topLevel(Iterable<String> paths) {
  final all = paths.map(trimSep).toSet().toList();
  return [
    for (final p in all)
      if (!all.any((o) => o != p && isUnder(p, o))) p,
  ];
}

/// Why [name] cannot be a new file / folder name (null = fine). [nested]
/// allows `a/b.ts` (create_file makes the parents); rename does not.
String? nameProblem(String name, {bool nested = false}) {
  final n = name.trim();
  if (n.isEmpty) return '';
  final parts = n.split(RegExp(r'[/\\]'));
  if (!nested && parts.length > 1) return "A name can't contain / or \\.";
  if (parts.any((p) => p == '..' || p == '.')) return 'Use a name inside this folder.';
  if (parts.where((p) => p.isNotEmpty).isEmpty) return '';
  return null;
}

/// Folders first, then files; each by name, case-insensitive.
List<BrowserEntry> sortEntries(Iterable<BrowserEntry> entries) => entries.toList()
  ..sort((a, b) {
    if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
    final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return c != 0 ? c : a.name.compareTo(b.name);
  });

// ------------------------------------------------------------- meta line

/// "4.1 KB", "0.9 KB", "3.2 MB" (design P7c); tiny files in bytes.
String formatSize(int bytes) {
  if (bytes < 100) return '$bytes B';
  const kb = 1024, mb = 1024 * 1024, gb = 1024 * 1024 * 1024;
  String one(double v) => v.toStringAsFixed(1);
  if (bytes < mb) return '${one(bytes / kb)} KB';
  if (bytes < gb) return '${one(bytes / mb)} MB';
  return '${one(bytes / gb)} GB';
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "14:01" today, "Mon" in the last six days, "Dec 19" this year, else
/// "Dec 19, 2025" (design P7c), in the phone's time zone.
String formatWhen(DateTime when, DateTime now) {
  final t = when.toLocal(), n = now.toLocal();
  final day = DateTime(t.year, t.month, t.day), today = DateTime(n.year, n.month, n.day);
  final ago = today.difference(day).inDays;
  String two(int v) => v.toString().padLeft(2, '0');
  if (ago == 0) return '${two(t.hour)}:${two(t.minute)}';
  if (ago > 0 && ago < 7) return _days[t.weekday - 1];
  final md = '${_months[t.month - 1]} ${t.day}';
  return t.year == n.year ? md : '$md, ${t.year}';
}

/// "6 items" / "1 item".
String formatItems(int n) => n == 1 ? '1 item' : '$n items';

/// The second line of a P7c row: "6 items" for folders, "4.1 KB · 14:01"
/// for files; null when the computer gave nothing to show.
String? entryMeta(BrowserEntry e, DateTime now) {
  if (e.isDir) return e.items == null ? null : formatItems(e.items!);
  final parts = [
    if (e.size != null) formatSize(e.size!),
    if (e.modified != null) formatWhen(e.modified!, now),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// The mark letter to show for [path]: files only (the design marks files).
GitMark markOf(GitSnapshot? git, BrowserEntry e) {
  if (git == null || e.isDir) return GitMark.none;
  return git.marks[trimSep(e.path)] ?? GitMark.none;
}

/// Server text → sentence ("outside the folders…" → "Outside the folders…").
String sentence(String s) {
  final t = s.trim();
  if (t.isEmpty) return t;
  final first = t[0].toUpperCase() + t.substring(1);
  return RegExp(r'[.!?…]$').hasMatch(first) ? first : '$first.';
}

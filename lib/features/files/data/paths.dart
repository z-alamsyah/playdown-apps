// Path helpers for files on a computer. Paths are the computer's absolute
// paths as Playdown reports them (`/Users/me/web-app/src/list.ts`); the app
// never resolves them locally. A Windows computer's `\` separators are
// understood where the desktop's own helpers understand them
// (`PD/src/lib/fileActions.ts` `parentDir` / `baseName`).
//
// Owner: W4-A (files data).

import 'dart:convert';

/// [p] without a trailing separator (`/` itself stays `/`).
String trimSep(String p) {
  var s = p.trim();
  while (s.length > 1 && (s.endsWith('/') || s.endsWith('\\'))) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/// The last part of [p] (`/a/b/list.ts` → `list.ts`; `/` → `/`).
String baseName(String p) {
  final parts = trimSep(p).split(RegExp(r'[/\\]')).where((x) => x.isNotEmpty).toList();
  return parts.isEmpty ? p : parts.last;
}

/// The folder holding [p] (`/a/b/list.ts` → `/a/b`, `/a` → `/`).
String parentOf(String p) {
  final s = trimSep(p);
  final i = s.lastIndexOf(RegExp(r'[/\\]'));
  if (i < 0) return s;
  if (i == 0) return s.substring(0, 1);
  return s.substring(0, i);
}

/// [name] inside [dir], with the separator [dir] uses.
String joinPath(String dir, String name) {
  final d = trimSep(dir);
  final sep = d.contains('\\') && !d.contains('/') ? '\\' : '/';
  final n = name.trim();
  if (d.endsWith('/') || d.endsWith('\\')) return '$d$n';
  return '$d$sep$n';
}

/// [path] is [root] or inside it.
bool isInside(String path, String root) {
  final r = trimSep(root);
  final p = trimSep(path);
  if (p == r) return true;
  if (r == '/') return p.startsWith('/');
  return p.startsWith('$r/') || p.startsWith('$r\\');
}

/// [path] relative to [root] with `/` separators; '' for [root] itself;
/// [path] unchanged when it is not inside (port of `workspace.relativeOf`).
String relativeTo(String root, String path) {
  final r = trimSep(root);
  final p = trimSep(path);
  if (p == r) return '';
  if (!isInside(p, r)) return path;
  final rest = r == '/' ? p.substring(1) : p.substring(r.length + 1);
  return rest.replaceAll('\\', '/');
}

/// Drop paths that sit inside another one of [paths]: moving or deleting the
/// folder already takes them along (port of `fileActions.ts` `topLevel`).
List<String> topLevel(Iterable<String> paths) {
  final set = [for (final p in paths) trimSep(p)];
  final seen = <String>{};
  return [
    for (final p in set)
      if (!set.any((o) => o != p && isInside(p, o)) && seen.add(p)) p,
  ];
}

/// Why [raw] cannot be the name of a file a device uploads or creates in a
/// folder, or null when it can. Same rules as the desktop's `upload_name`
/// (`PD/src-tauri/src/rpc.rs`): one plain name, at most 255 bytes, no
/// separators or control characters, not `.` / `..`.
String? badFileName(String raw) {
  final name = raw.trim();
  final bad =
      name.isEmpty ||
      name == '.' ||
      name == '..' ||
      utf8.encode(name).length > 255 ||
      name.runes.any((c) => c == 0x2f || c == 0x5c || c < 0x20 || c == 0x7f || (c >= 0x80 && c < 0xa0));
  return bad ? 'Not a file name: "$raw"' : null;
}

/// A relative path typed for a new file (`a/b.ts`, parents created by the
/// desktop): every part a plain name, no `..`. Null when fine, else why.
String? badRelativePath(String raw) {
  final rel = raw.trim().replaceAll(RegExp(r'^/+|/+$'), '');
  if (rel.isEmpty) return 'Not a file name: "$raw"';
  for (final part in rel.split('/')) {
    if (part.isEmpty) continue;
    if (badFileName(part) != null) return 'Not a file name: "$raw"';
  }
  return null;
}

final _imageRe = RegExp(r'\.(png|jpe?g|gif|webp|svg|bmp|ico|avif)$', caseSensitive: false);

/// Opened in the picture viewer, not the editor (port of `fileKind.ts` `isImage`).
bool isImagePath(String path) => _imageRe.hasMatch(path);

/// The MIME type of an image by its extension (port of `image_mime`, lib.rs).
String imageMime(String path) {
  final i = path.lastIndexOf('.');
  final ext = i < 0 ? '' : path.substring(i + 1).toLowerCase();
  return switch (ext) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'svg' => 'image/svg+xml',
    'bmp' => 'image/bmp',
    'ico' => 'image/x-icon',
    'avif' => 'image/avif',
    _ => 'application/octet-stream',
  };
}

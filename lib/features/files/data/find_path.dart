// Where a path named in a chat is on the computer: Claude writes them from
// the folder it works in, from the project's root, in full, or as a file name
// only.

import 'errors.dart';
import 'files_repo.dart';
import 'paths.dart';

/// [path] in full; or [several] files that fit, none of them picked.
class FoundPath {
  const FoundPath(this.path, {this.isDir = false}) : several = 0;
  const FoundPath.several(this.several) : path = '', isDir = false;

  final String path;
  final bool isDir;
  final int several;
}

/// [raw] from [cwd], then from [root]; then the one file under [root] whose
/// path ends with it. Null when there is none. Throws a [FilesError] when the
/// computer could not be asked.
Future<FoundPath?> findPath(FilesRepo repo, String raw, {required String root, String? cwd}) async {
  final full = RegExp(r'^(/|[A-Za-z]:[/\\])').hasMatch(raw);
  final home = RegExp(r'^(/Users/[^/]+|/home/[^/]+|/root|[A-Za-z]:\\Users\\[^\\]+)').firstMatch(cwd ?? root)?[0];
  final places = <String>{
    if (full)
      plainPath(raw)
    else if (raw.startsWith('~')) ...[
      if (home != null) plainPath(joinPath(home, raw.substring(2))),
    ] else ...[
      if (cwd != null && cwd.isNotEmpty) plainPath(joinPath(cwd, raw)),
      plainPath(joinPath(root, raw)),
    ],
  };
  FilesError? refused;
  for (final p in places) {
    if (samePlace(p, root)) return FoundPath(p, isDir: true);
    try {
      for (final e in (await repo.list(parentOf(p))).entries) {
        if (e.name == baseName(p)) return FoundPath(joinPath(parentOf(p), e.name), isDir: e.isDir);
      }
    } on FilesError catch (e) {
      if (e.transient) rethrow;
      // No such folder: the next place. Not allowed there: worth saying.
      if (e.kind != FilesErrorKind.notFound && e.kind != FilesErrorKind.notADirectory) refused = e;
    }
  }
  if (!full && !raw.startsWith('~')) {
    final end = '/${plainPath(raw).replaceAll('\\', '/')}';
    final fits = [
      for (final f in (await repo.tree(root)).files)
        if (f.path.replaceAll('\\', '/').endsWith(end)) f.path,
    ];
    if (fits.length == 1) return FoundPath(fits.single);
    if (fits.length > 1) return FoundPath.several(fits.length);
  }
  if (refused != null) throw refused;
  return null;
}

bool samePlace(String a, String b) => trimSep(a) == trimSep(b);

/// [p] without `.` and `..` parts and doubled separators.
String plainPath(String p) {
  final sep = p.contains('\\') && !p.contains('/') ? '\\' : '/';
  final out = <String>[];
  for (final part in p.split(RegExp(r'[/\\]'))) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (out.isNotEmpty) out.removeLast();
    } else {
      out.add(part);
    }
  }
  return '${p.startsWith('/') ? '/' : ''}${out.join(sep)}';
}

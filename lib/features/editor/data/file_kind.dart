// What kind of file a path is (port of `PD/src/lib/fileKind.ts`), which
// highlighter language it gets, and the few path helpers the editor needs.
// Paths are the computer's absolute paths; they are never resolved here.
//
// Owner: W4-C (editor).

enum FileKind { markdown, json, image, code, text }

final _imageRe = RegExp(r'\.(png|jpe?g|gif|webp|svg|bmp|ico|avif)$', caseSensitive: false);
final _markdownRe = RegExp(r'\.(md|markdown|mdx|mdown)$', caseSensitive: false);
final _codeRe = RegExp(
  r'\.(ts|tsx|js|jsx|mjs|cjs|go|rs|py|rb|java|kt|kts|swift|c|h|cc|cpp|hpp|cs|php|sh|bash|zsh|yml|yaml|toml|xml|html?|css|scss|less|sql|vue|svelte|lua|zig|dart|ex|exs|erl|hs|scala|clj|r|pl|proto|graphql|gql|tf|nix|cmake|gradle|bat|ps1|dockerfile)$',
  caseSensitive: false,
);
final _codeBaseRe = RegExp(r'(^|[/\\])(dockerfile|makefile|cmakelists\.txt)$', caseSensitive: false);

FileKind fileKindOf(String path) {
  if (_imageRe.hasMatch(path)) return FileKind.image;
  if (RegExp(r'\.json$', caseSensitive: false).hasMatch(path)) return FileKind.json;
  if (_markdownRe.hasMatch(path)) return FileKind.markdown;
  if (_codeRe.hasMatch(path) || _codeBaseRe.hasMatch(path)) return FileKind.code;
  return FileKind.text;
}

bool isImageFile(String path) => fileKindOf(path) == FileKind.image;

/// Files with a rendered view next to the source (Edit / Preview). HTML has
/// no preview on devices (D-9).
bool hasPreview(String path) => fileKindOf(path) == FileKind.markdown;

String _ext(String path) {
  final name = fileBaseName(path).toLowerCase();
  final i = name.lastIndexOf('.');
  return i < 0 ? name : name.substring(i + 1);
}

/// The highlighter language of [path] (a key of `editorLanguages` in
/// highlight.dart), or null for plain text.
String? languageOf(String path) {
  final name = fileBaseName(path).toLowerCase();
  if (name == 'dockerfile') return 'dockerfile';
  if (name == 'makefile') return 'makefile';
  return switch (_ext(path)) {
    'ts' || 'tsx' || 'mts' || 'cts' => 'typescript',
    'js' || 'jsx' || 'mjs' || 'cjs' || 'vue' || 'svelte' => 'javascript',
    'json' => 'json',
    'md' || 'markdown' || 'mdx' || 'mdown' => 'markdown',
    'dart' => 'dart',
    'go' => 'go',
    'rs' => 'rust',
    'py' => 'python',
    'rb' => 'ruby',
    'java' => 'java',
    'kt' || 'kts' || 'gradle' => 'kotlin',
    'swift' => 'swift',
    'c' || 'h' || 'cc' || 'cpp' || 'hpp' => 'cpp',
    'cs' => 'csharp',
    'php' => 'php',
    'sh' || 'bash' || 'zsh' => 'bash',
    'yml' || 'yaml' => 'yaml',
    'toml' => 'ini',
    'xml' || 'html' || 'htm' || 'svg' => 'xml',
    'css' => 'css',
    'scss' => 'scss',
    'less' => 'less',
    'sql' => 'sql',
    'lua' => 'lua',
    'proto' => 'protobuf',
    'graphql' || 'gql' => 'graphql',
    _ => null,
  };
}

/// The last part of [p] (`/a/b/list.ts` → `list.ts`).
String fileBaseName(String p) {
  final parts = p.split(RegExp(r'[/\\]')).where((x) => x.isNotEmpty).toList();
  return parts.isEmpty ? p : parts.last;
}

String _trim(String p) {
  var s = p.trim();
  while (s.length > 1 && (s.endsWith('/') || s.endsWith('\\'))) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/// [path] is [root] or inside it.
bool pathInside(String path, String root) {
  final r = _trim(root);
  final p = _trim(path);
  if (p == r) return true;
  if (r == '/') return p.startsWith('/');
  return p.startsWith('$r/') || p.startsWith('$r\\');
}

/// [path] relative to [root] with `/` separators (port of
/// `workspace.relativeOf`); [path] itself when it is not inside [root].
String relativePath(String root, String path) {
  final r = _trim(root);
  final p = _trim(path);
  if (p == r) return '';
  if (!pathInside(p, r)) return path;
  final rest = r == '/' ? p.substring(1) : p.substring(r.length + 1);
  return rest.replaceAll('\\', '/');
}

/// [path] as an absolute path: kept when it already is one (`/…`, `C:\…`,
/// `\\server…`), else joined to [root] with [root]'s separator (the live
/// edit route passes the path relative to the folder, `FilesRoutes.edit`).
String absolutePath(String root, String path) {
  if (path.startsWith('/') || path.startsWith('\\') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path)) return path;
  final r = _trim(root);
  if (path.isEmpty) return r;
  final sep = r.contains('\\') && !r.contains('/') ? '\\' : '/';
  final rel = sep == '/' ? path : path.replaceAll('/', sep);
  return r.endsWith(sep) ? '$r$rel' : '$r$sep$rel';
}

/// The folders between [root] and the file ("src › chats" parts), empty
/// when the file sits in [root] or outside it.
List<String> dirPartsOf(String root, String path) {
  final rel = relativePath(root, path);
  if (rel == path) return const [];
  final parts = rel.split('/').where((x) => x.isNotEmpty).toList();
  return parts.length <= 1 ? const [] : parts.sublist(0, parts.length - 1);
}

/// "4.1 KB" style size.
String formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB'];
  var v = bytes / 1024;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 10 ? 0 : 1)} ${units[i]}';
}

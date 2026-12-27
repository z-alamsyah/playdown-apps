// What a piece of a message points at: a web page, or a file on the computer
// the chat runs on. Port of the desktop's claude-ui/links.ts, plus addresses
// without a scheme ("localhost:5173/login", "github.com/a/b").
//
// Whether a file exists is found out when it is tapped, so a loose guess is
// fine for a link or a code span; plain text needs a clear shape.

import '../../features/browser/data/address.dart' show isWebPage;

sealed class LinkTarget {
  const LinkTarget();
}

class WebTarget extends LinkTarget {
  const WebTarget(this.url);
  final Uri url;
}

class FileTarget extends LinkTarget {
  const FileTarget(this.path);

  /// As written, without the line it points at ("src/a.ts:12" → "src/a.ts").
  final String path;

  /// Clearly meant as a path: worth saying when it is not there. A bare
  /// "user.name" may be anything.
  bool get clear => path.contains(RegExp(r'[/\\]'));
}

const _most = 1000;
final _scheme = RegExp(r'^https?://[^\s<>"]+$', caseSensitive: false);
final _local = RegExp(r'^(localhost|\d{1,3}(\.\d{1,3}){3}|[\w-]+(\.[\w-]+)*\.local)(:\d{1,5})?([/?#]\S*)?$', caseSensitive: false);
final _site = RegExp(r'^(www\.[\w-]+(\.[\w-]+)+|[\w-]+(\.[\w-]+)*\.(com|org|net|io|dev|ai|id|co|gov|edu))(:\d{1,5})?/\S*$', caseSensitive: false);
final _place = RegExp(r'(:\d+(:\d+)?(-\d+)?|#L\d+(-L?\d+)?)$');

/// A place in a page: "plan.html#costs".
final _inPage = RegExp(r'(?<=\.(?:html?|xhtml))[#?]\S*$', caseSensitive: false);
final _escaped = RegExp(r'%[0-9A-Fa-f]{2}');
final _fileName = RegExp(r'^[\w.@+-]+\.[A-Za-z][A-Za-z0-9]{0,7}$');

/// What [text] (a link's address or a code span) points at; null = nothing.
LinkTarget? linkTarget(String text) {
  var t = text.trim();
  if (t.isEmpty || t.length > _most || t.contains('\n')) return null;
  if (_scheme.hasMatch(t)) return _web(t);
  if (t.toLowerCase().startsWith('file://')) {
    try {
      t = Uri.decodeComponent(t.substring(7));
    } catch (_) {
      return null;
    }
  }
  final local = _local.firstMatch(t);
  // "127.0.0.1" alone may be a version or an address; with a port or a path it is a page.
  if (local != null && (local[4] != null || local[5] != null)) return _web('http://$t');
  if (_site.hasMatch(t)) return _web('https://$t');
  t = t.replaceFirst(_place, '').replaceFirst(_inPage, '');
  // A link's address has "%20" for a space, which then is part of the name.
  final escaped = _escaped.hasMatch(t);
  if (escaped) {
    try {
      t = Uri.decodeComponent(t);
    } catch (_) {
      // A name with a % of its own.
    }
  }
  if (t.startsWith('//')) return null;
  final rooted = RegExp(r'^(~[/\\]|/|[A-Za-z]:[/\\])').hasMatch(t);
  if (rooted) {
    // "/compact" is a command.
    if (RegExp(r'^/[\w-]+$').hasMatch(t) || RegExp(r'[*?|<>"]').hasMatch(t)) return null;
    return FileTarget(t);
  }
  if (!escaped && t.contains(RegExp(r'\s'))) return null;
  if (t.contains(RegExp(r'[/\\]'))) {
    return RegExp(r'^[\w.@$]').hasMatch(t) && !RegExp(r'[*?|<>"(){}=]').hasMatch(t) && !t.contains('://') ? FileTarget(t) : null;
  }
  return _fileName.hasMatch(t) ? FileTarget(t) : null;
}

LinkTarget? _web(String t) {
  final u = Uri.tryParse(t);
  return u != null && isWebPage(u) ? WebTarget(u) : null;
}

/// Addresses and paths in plain text that can only be that: a local address
/// with a port, a path from a home or system folder, or a path with a folder
/// and a file with an extension.
final _inText = RegExp(
  r'(?<![\w/:@.~\\-])(?:'
  r'(?:localhost|\d{1,3}(?:\.\d{1,3}){3}):\d{2,5}(?:/[^\s<>"`)\]]*)?'
  r'|(?:~|/(?:Users|home|Volumes|tmp|var|opt|etc|private|mnt|srv|root))(?:/[\p{L}\p{N}_.@+-]+)+(?::\d+(?::\d+)?)?/?'
  r'|(?:\.{0,2}/)?(?:[\p{L}\p{N}_.@+-]+/)+[\p{L}\p{N}_.@+-]*\.[A-Za-z][A-Za-z0-9]{0,7}(?::\d+(?::\d+)?)?(?![\w/])'
  r')',
  unicode: true,
);

/// [text] in pieces, each with whether it is a link ([linkTarget] of it).
Iterable<(String, bool)> linksIn(String text) sync* {
  var at = 0;
  // Cheap for the many texts without one.
  if (text.contains('/') || text.contains('localhost:') || text.contains(RegExp(r'\d:\d'))) {
    for (final m in _inText.allMatches(text)) {
      final found = m[0]!.replaceFirst(RegExp(r'[.,;:!?]+$'), '');
      if (linkTarget(found) == null) continue;
      if (m.start > at) yield (text.substring(at, m.start), false);
      yield (found, true);
      at = m.start + found.length;
    }
  }
  if (at < text.length) yield (text.substring(at), false);
}

// Links in terminal output, ported from the Tauri app
// (`src/tablet/phone/terminal/links.ts`, itself from playdown-remote's phone
// page): the URLs in recent output, a URL under a tapped cell, and
// "localhost" rewritten to the address the app reached the computer on.
//
// Owner: W3-C (terminal).

import 'package:xterm/xterm.dart';

/// The last [n] lines of [buffer] as text; rows the terminal soft-wrapped
/// make one line.
List<String> bufferLines(Buffer buffer, int n) {
  final out = <String>[];
  final lines = buffer.lines;
  for (var i = (lines.length - n).clamp(0, lines.length); i < lines.length; i++) {
    final row = lines[i];
    final s = _rowText(row);
    if (row.isWrapped && out.isNotEmpty) {
      out[out.length - 1] += s;
    } else {
      out.add(s);
    }
  }
  return out;
}

String _rowText(BufferLine row) => _cells(row).text.replaceFirst(RegExp(r'\s+$'), '');

/// A row as text with one character per cell (an empty cell is a space, the
/// second half of a wide character adds nothing), and the cell of each
/// UTF-16 unit of that text.
({String text, List<int> cell}) _cells(BufferLine row) {
  final b = StringBuffer();
  final cell = <int>[];
  var skip = false;
  for (var i = 0; i < row.length; i++) {
    final cp = row.getCodePoint(i);
    if (cp == 0) {
      if (skip) {
        skip = false;
        continue;
      }
      b.write(' ');
      cell.add(i);
      continue;
    }
    final ch = String.fromCharCode(cp);
    b.write(ch);
    for (var k = 0; k < ch.length; k++) {
      cell.add(i);
    }
    skip = row.getWidth(i) > 1;
  }
  return (text: b.toString(), cell: cell);
}

// Box-drawing characters (U+2500–U+257F) end a URL, as in the Tauri regex.
final _url = RegExp(r'''https?://[^\s"'<>`\u2500-\u257F]+''');
final _word = RegExp(r'''^\s*([^\s"'<>`\u2500-\u257F]+)(.*)$''');
final _box = RegExp(r'[\u2500-\u257F]');

/// Strips trailing punctuation and a closing bracket the URL did not open.
String trimUrl(String url) {
  var u = url.replaceFirst(RegExp(r'''[.,;:!?*_'"]+$'''), '');
  final opens = RegExp(r'[(\[]').allMatches(u).length;
  final closes = RegExp(r'[)\]]').allMatches(u).length;
  if (RegExp(r'[)\]]$').hasMatch(u) && closes > opens) u = u.substring(0, u.length - 1);
  return u;
}

/// The URLs in [lines] (newest first, no repeats, at most 12). A URL that a
/// TUI broke at the right edge of a full line continues with the next line's
/// first word. [cols] is the terminal width.
List<String> findLinksIn(List<String> lines, int cols) {
  bool full(int i) {
    if (lines[i].length < cols - 10) return false;
    var max = 0;
    for (var k = (i - 6).clamp(0, lines.length - 1); k <= (i + 6).clamp(0, lines.length - 1); k++) {
      if (!_box.hasMatch(lines[k]) && lines[k].length > max) max = lines[k].length;
    }
    return lines[i].length >= max - 1;
  }

  final found = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    for (final m in _url.allMatches(line)) {
      var url = m[0]!;
      var j = i;
      var atEdge = m.end == line.length;
      while (atEdge && j + 1 < lines.length && full(j)) {
        final w = _word.firstMatch(lines[j + 1]);
        if (w == null) break;
        url += w[1]!;
        atEdge = w[2]!.isEmpty;
        j++;
      }
      found.add(trimUrl(url));
    }
  }
  final seen = <String>{};
  return [for (final u in found.reversed) if (seen.add(u)) u].take(12).toList();
}

/// The URLs in the recent output of [terminal].
List<String> findLinks(Terminal terminal) => findLinksIn(bufferLines(terminal.buffer, 1500), terminal.viewWidth);

/// The URL that covers column [col] of buffer row [row] (soft-wrapped rows
/// joined), or null.
String? urlAt(Buffer buffer, int row, int col) {
  final lines = buffer.lines;
  if (row < 0 || row >= lines.length) return null;
  // The logical line: back to its first row, forward over wrapped rows.
  var start = row;
  while (start > 0 && lines[start].isWrapped) {
    start--;
  }
  final text = StringBuffer();
  final rowOf = <int>[];
  final cellOf = <int>[];
  for (var r = start; r < lines.length && (r == start || lines[r].isWrapped); r++) {
    final c = _cells(lines[r]);
    text.write(c.text);
    rowOf.addAll(List.filled(c.cell.length, r));
    cellOf.addAll(c.cell);
  }
  final s = text.toString();
  for (final m in _url.allMatches(s)) {
    for (var i = m.start; i < m.end; i++) {
      if (rowOf[i] == row && cellOf[i] == col) return trimUrl(m[0]!);
    }
  }
  return null;
}

/// One row of the Links / Open link sheet.
class LinkRow {
  const LinkRow(this.href, [this.note]);

  final String href;
  final String? note;

  @override
  bool operator ==(Object other) => other is LinkRow && other.href == href && other.note == note;

  @override
  int get hashCode => Object.hash(href, note);

  @override
  String toString() => 'LinkRow($href, $note)';
}

/// The host part of "host:port" / "[v6]:port" (the address the app reached
/// the computer on).
String hostOf(String addr) {
  final a = addr.trim();
  if (a.isEmpty) return '';
  if (a.startsWith('[')) {
    final close = a.indexOf(']');
    return close > 0 ? a.substring(1, close) : a.substring(1);
  }
  // A scheme (https://name.ts.net) leaves the host.
  final scheme = a.indexOf('://');
  final rest = scheme >= 0 ? a.substring(scheme + 3).split('/').first : a;
  final i = rest.lastIndexOf(':');
  return i > 0 && rest.indexOf(':') == i ? rest.substring(0, i) : rest;
}

final _loopback = RegExp(r'^(https?://)(localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1\])(?=[:/?#]|$)', caseSensitive: false);

/// "localhost" in a link means the computer, not this phone: point it at
/// [here] (the host the app reached the computer on). Reached over the LAN,
/// the computer's Tailscale address [tsHost] is offered too.
List<LinkRow> linkRows(String url, String here, String? tsHost) {
  if (!_loopback.hasMatch(url) || here.isEmpty) return [LinkRow(url)];
  String at(String h) => url.replaceFirstMapped(_loopback, (m) => '${m[1]}${h.contains(':') ? '[$h]' : h}');
  final was = url.replaceFirst(RegExp(r'^https?://'), '').split('/').first;
  final rows = [LinkRow(at(here), TerminalLinkTexts.was(was))];
  final ts = tsHost ?? '';
  if (ts.isNotEmpty && ts != here && !RegExp(r'\.ts\.net$', caseSensitive: false).hasMatch(here)) {
    rows.add(LinkRow(at(ts), TerminalLinkTexts.overTailscale));
  }
  return rows;
}

/// The link notes (Tauri `links.ts`).
abstract final class TerminalLinkTexts {
  static String was(String hostPort) =>
      'Was $hostPort on the computer. Opens only if that server accepts outside connections.';
  static const overTailscale = "Same link over Tailscale, if the one above doesn't load. Needs Tailscale on this phone.";
}

// Terminal links (TERM-1): URLs in output (incl. one a TUI broke at the
// edge), the URL under a tapped cell, localhost rewritten to the reached
// address plus the Tailscale address (Tauri links.ts).
//
// Owner: W3-C (terminal).

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/terminal/links.dart';
import 'package:xterm/xterm.dart';

void main() {
  group('findLinksIn', () {
    test('newest first, no repeats, trailing punctuation trimmed', () {
      final lines = [
        'see https://a.example/x.',
        'then (https://b.example/y) and "https://c.example/z"',
        'again https://a.example/x',
      ];
      expect(findLinksIn(lines, 80), ['https://a.example/x', 'https://c.example/z', 'https://b.example/y']);
    });

    test('a bracket the URL opened stays', () {
      expect(findLinksIn(['https://en.wikipedia.org/wiki/Foo_(bar)'], 80), ['https://en.wikipedia.org/wiki/Foo_(bar)']);
    });

    test('a URL broken at the edge of a full line continues on the next line', () {
      const cols = 40;
      final first = 'go: https://example.com/a/very/long/path'; // 40 chars, reaches the edge
      expect(first.length, cols);
      final lines = [first, 'segment/rest and more'];
      expect(findLinksIn(lines, cols), ['https://example.com/a/very/long/pathsegment/rest']);
    });

    test('box drawing ends a URL; at most 12', () {
      expect(findLinksIn(['│ http://localhost:5173/│'], 80), ['http://localhost:5173/']);
      final many = [for (var i = 0; i < 20; i++) 'https://h$i.example'];
      expect(findLinksIn(many, 80), hasLength(12));
    });
  });

  group('linkRows', () {
    test('a plain URL is one row', () {
      expect(linkRows('https://example.com', '10.0.2.2', null), [const LinkRow('https://example.com')]);
    });

    test('localhost → the reached host, plus Tailscale', () {
      final rows = linkRows('http://localhost:5173/app', '192.168.1.5', '100.64.0.7');
      expect(rows, [
        const LinkRow(
          'http://192.168.1.5:5173/app',
          'Was localhost:5173 on the computer. Opens only if that server accepts outside connections.',
        ),
        const LinkRow(
          'http://100.64.0.7:5173/app',
          "Same link over Tailscale, if the one above doesn't load. Needs Tailscale on this phone.",
        ),
      ]);
    });

    test('no Tailscale row when reached over Tailscale already, or over ts.net', () {
      expect(linkRows('http://127.0.0.1:3000', '100.64.0.7', '100.64.0.7'), hasLength(1));
      expect(linkRows('http://0.0.0.0:3000', 'mac.tail1.ts.net', '100.64.0.7'), hasLength(1));
      expect(linkRows('http://0.0.0.0:3000', 'mac.tail1.ts.net', '100.64.0.7').single.href, 'http://mac.tail1.ts.net:3000');
    });

    test('IPv6 hosts get brackets; unknown host leaves the URL alone', () {
      expect(linkRows('http://[::1]:8080/', 'fd7a::1', null).single.href, 'http://[fd7a::1]:8080/');
      expect(linkRows('http://localhost:1', '', null).single, const LinkRow('http://localhost:1'));
      // localhost.example is not loopback
      expect(linkRows('http://localhost.example/', '10.0.0.1', null).single.href, 'http://localhost.example/');
    });
  });

  group('hostOf', () {
    test('host:port, [v6]:port, bare, scheme', () {
      expect(hostOf('10.0.2.2:7499'), '10.0.2.2');
      expect(hostOf('[fd7a::1]:7499'), 'fd7a::1');
      expect(hostOf('fd7a::1'), 'fd7a::1');
      expect(hostOf('mac.local'), 'mac.local');
      expect(hostOf('https://mac.tail1.ts.net'), 'mac.tail1.ts.net');
      expect(hostOf(''), '');
    });
  });

  group('urlAt / bufferLines', () {
    test('the URL under a cell, across a soft wrap', () {
      final t = Terminal()..resize(20, 5);
      t.write('ab https://example.com/long/path end\r\n');
      // Row 0: "ab https://example.c", row 1 (wrapped): "om/long/path end"
      expect(t.buffer.lines[1].isWrapped, isTrue);
      expect(urlAt(t.buffer, 0, 1), isNull); // "b"
      expect(urlAt(t.buffer, 0, 5), 'https://example.com/long/path');
      expect(urlAt(t.buffer, 1, 3), 'https://example.com/long/path');
      expect(urlAt(t.buffer, 1, 15), isNull); // "end"
      expect(urlAt(t.buffer, 99, 0), isNull);
      expect(bufferLines(t.buffer, 10).first, 'ab https://example.com/long/path end');
      expect(findLinks(t), ['https://example.com/long/path']);
    });

    test('cells skipped by cursor moves read as spaces', () {
      final t = Terminal()..resize(40, 3);
      t.write('x\x1b[5Chttp://localhost:3000');
      expect(bufferLines(t.buffer, 3).first, 'x     http://localhost:3000');
      expect(urlAt(t.buffer, 0, 6), 'http://localhost:3000');
      expect(urlAt(t.buffer, 0, 3), isNull);
    });
  });
}

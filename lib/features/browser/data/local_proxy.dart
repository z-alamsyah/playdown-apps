// The HTTP proxy the browser's pages go through: it listens on this phone
// only (127.0.0.1, a free port) and makes every connection with a [Tunnel].
//
//   https://, wss://, ws://  CONNECT host:port → the bytes, untouched (the
//                            TLS is between the page and the site)
//   http://                  GET http://host/path → one connection per
//                            request
//   files of the computer   answered here, by a [FileSite]
//
// Any app on the phone can connect to 127.0.0.1, so a request has to carry
// the user and password of this run; without them it gets 407 and nothing is
// opened. The WebView is given them for [realm] only, which is as random.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../downloads/data/download_source.dart' show DownloadRefusal, DownloadRefused;
import 'address.dart' show fileHostEnd;
import 'file_site.dart';
import 'tunnel.dart';

class LocalProxy {
  LocalProxy(this._open, {this.files, Random? random}) {
    final r = random ?? Random.secure();
    String secret() => [for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
    password = secret();
    realm = 'playdown-${secret()}';
  }

  /// A request's head (first line and headers) may be this long.
  static const maxHead = 256 * 1024;
  static const user = 'playdown';

  /// Bytes between the pages and this proxy, both ways, in this run. They
  /// never leave the phone, but Android counts them as the app's traffic, both
  /// sent and received (usage_recorder.dart takes them off).
  static int passed = 0;

  static List<int> _count(List<int> b) {
    passed += b.length;
    return b;
  }

  final TunnelOpener _open;

  /// Ended by [stop].
  final FileSite? files;
  late final String password;
  late final String realm;

  ServerSocket? _server;
  final Set<Socket> _clients = {};
  final Map<String, TunnelFailure> _failed = {};

  int get port => _server?.port ?? 0;
  bool get running => _server != null;

  /// Why the last connection to [host] failed; null when it worked, or
  /// nothing asked for it. The page only learns "the proxy said no".
  TunnelFailure? failureFor(String host) => _failed[host.toLowerCase()];

  Future<void> start() async {
    if (_server != null) return;
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen((c) => unawaited(_serve(c)), onError: (Object _) {});
  }

  /// Still answering? iOS can take the socket away while the app sleeps.
  Future<bool> alive() async {
    if (_server == null) return false;
    try {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, port, timeout: const Duration(seconds: 1));
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    for (final c in List.of(_clients)) {
      c.destroy();
    }
    _clients.clear();
    files?.close();
    await server?.close();
  }

  Future<void> _serve(Socket client) async {
    _clients.add(client);
    client.done.ignore();
    final from = ByteReader(client.map(_count));
    try {
      client.setOption(SocketOption.tcpNoDelay, true);
      while (true) {
        final head = await from.head(maxHead);
        if (head == null) break;
        final req = HeadLines.parse(head);
        final first = req?.first.split(' ');
        if (req == null || first == null || first.length != 3) {
          _answer(client, '400 Bad Request');
          break;
        }
        if (!_allowed(req)) {
          _answer(client, '407 Proxy Authentication Required', {'Proxy-Authenticate': 'Basic realm="$realm"'});
          // The same connection asks again with the password, unless a body
          // follows that would be read as the next request.
          if (req['content-length'] == null && req['transfer-encoding'] == null) continue;
          break;
        }
        if (first[0] == 'CONNECT') {
          await _connect(client, from, first[1]);
        } else {
          await _plain(client, from, req, first);
        }
        break;
      }
      await client.flush();
      await client.close();
    } catch (_) {
      // The page or the site went away.
    } finally {
      _clients.remove(client);
      client.destroy();
      from.cancel();
    }
  }

  bool _allowed(HeadLines req) =>
      req['proxy-authorization'] == 'Basic ${base64.encode(utf8.encode('$user:$password'))}';

  void _answer(Socket client, String status, [Map<String, String> headers = const {}]) => client.add(latin1.encode([
    'HTTP/1.1 $status',
    for (final h in headers.entries) '${h.key}: ${h.value}',
    'Content-Length: 0',
    '',
    '',
  ].join('\r\n')));

  /// Opens the way to [host]; null when there is none, with the reason kept.
  Future<Tunnel?> _reach(String host, int port, {bool plain = false}) async {
    try {
      final t = await _open(host, port, plain: plain);
      _failed.remove(host.toLowerCase());
      return t;
    } on TunnelException catch (e) {
      if (_failed.length > 200) _failed.clear();
      _failed[host.toLowerCase()] = e.why;
      return null;
    }
  }

  Future<void> _connect(Socket client, ByteReader from, String authority) async {
    final to = splitAuthority(authority, null);
    if (to == null) return _answer(client, '400 Bad Request');
    if (_isFiles(to.$1)) {
      if (to.$2 != 80) return _answer(client, '502 Bad Gateway');
      // iOS asks for http:// pages this way too.
      client.add(latin1.encode('HTTP/1.1 200 Connection established\r\n\r\n'));
      final head = await from.head(maxHead);
      final req = head == null ? null : HeadLines.parse(head);
      final first = req?.first.split(' ');
      if (req == null || first == null || first.length != 3) return;
      return _file(client, to.$1, req, first[0], first[1]);
    }
    final tunnel = await _reach(to.$1, to.$2);
    if (tunnel == null) return _answer(client, '502 Bad Gateway');
    client.add(latin1.encode('HTTP/1.1 200 Connection established\r\n\r\n'));
    await _pass(client, from, tunnel, tunnel.down);
  }

  bool _isFiles(String host) => files != null && host.toLowerCase().endsWith(fileHostEnd);

  /// A file of the computer. Closed without an answer when the computer can't
  /// be asked, as [_plain] does.
  Future<void> _file(Socket client, String host, HeadLines req, String method, String target) async {
    final name = host.toLowerCase();
    final FileAnswer answer;
    try {
      answer = await files!.answer(name, method, target, range: req['range']);
      _failed.remove(name);
    } catch (e) {
      _failed[name] = switch (e) {
        DownloadRefused(why: DownloadRefusal.old) => TunnelFailure.old,
        DownloadRefused() => TunnelFailure.notPaired,
        _ => TunnelFailure.offline,
      };
      return;
    }
    final head = HeadLines('HTTP/1.1 ${answer.status}', [
      for (final h in answer.headers.entries) (h.key, h.value),
    ]).closing().encode();
    Stream<List<int>> all() async* {
      yield head;
      yield* answer.body;
    }

    await client.addStream(all().map(_count));
  }

  /// `GET http://host/path`: the same request, as the site expects it. Each
  /// takes a connection of its own: the next one may be for another site, so
  /// both sides are told to close after this answer.
  Future<void> _plain(Socket client, ByteReader from, HeadLines req, List<String> first) async {
    final m = RegExp(r'^http://([^/?#]+)([^#]*)', caseSensitive: false).firstMatch(first[1]);
    final to = m == null ? null : splitAuthority(m[1]!.split('@').last, 80);
    if (to == null) return _answer(client, '400 Bad Request');
    final path = m![2]!.startsWith('/') ? m[2]! : '/${m[2]}';
    if (_isFiles(to.$1)) return _file(client, to.$1, req, first[0], path);
    final tunnel = await _reach(to.$1, to.$2, plain: true);
    // Closed without an answer: a 502 would pass for the site's own page, and
    // the WebView would not say that anything failed.
    if (tunnel == null) return;
    final site = ByteReader(tunnel.down);
    Stream<List<int>> answer() async* {
      while (true) {
        final head = await site.head(maxHead);
        if (head == null) return;
        final res = HeadLines.parse(head);
        if (res == null) {
          yield head; // not HTTP: the page can say so
          break;
        }
        // Not of the site: the computer's proxy wants a password.
        if (RegExp(r'^HTTP/1\.\d 407\b').hasMatch(res.first)) {
          _failed[to.$1.toLowerCase()] = TunnelFailure.proxyPassword;
          return;
        }
        // "100 Continue" and the like come before the answer itself.
        if (RegExp(r'^HTTP/1\.\d 1\d\d').hasMatch(res.first)) {
          yield head;
          continue;
        }
        yield res.closing().encode();
        break;
      }
      yield* site.rest();
    }

    final head = req.closing().withFirst('${first[0]} $path ${first[2]}').encode();
    Stream<List<int>> ask() async* {
      yield head;
      yield* from.rest();
    }

    await _pass(client, null, tunnel, answer(), up: ask());
  }

  /// Both directions, until one side is done.
  Future<void> _pass(Socket client, ByteReader? from, Tunnel tunnel, Stream<List<int>> down, {Stream<List<int>>? up}) async {
    final sent = tunnel.send(up ?? from!.rest()).then((_) {}, onError: (Object _) {}).whenComplete(tunnel.close);
    try {
      await client.addStream(down.map(_count));
      await client.flush();
      // The site is done. The page closes when it has read everything; bytes
      // of its own left unread would reset the connection before that.
      await client.close();
      await sent.timeout(const Duration(seconds: 5), onTimeout: () {});
    } finally {
      tunnel.close();
    }
  }
}

/// `host:port`, `[v6]:port` or `host` ([defaultPort]); null when it is none.
(String, int)? splitAuthority(String a, int? defaultPort) {
  final m = RegExp(r'^(\[[0-9A-Fa-f:.]+\]|[^:\[\]\s]+)(?::(\d{1,5}))?$').firstMatch(a);
  if (m == null) return null;
  final port = m[2] == null ? defaultPort : int.parse(m[2]!);
  if (port == null || port < 1 || port > 65535) return null;
  final host = m[1]!;
  return (host.startsWith('[') ? host.substring(1, host.length - 1) : host, port);
}

/// The first line and the headers of a request or an answer, as sent.
class HeadLines {
  HeadLines(this.first, this.headers);

  final String first;
  final List<(String, String)> headers;

  static HeadLines? parse(List<int> head) {
    final lines = latin1.decode(head).split('\r\n');
    if (lines.isEmpty || !lines.first.contains(' ')) return null;
    final headers = <(String, String)>[];
    for (final l in lines.skip(1)) {
      if (l.isEmpty) continue;
      final i = l.indexOf(':');
      if (i <= 0) return null;
      headers.add((l.substring(0, i), l.substring(i + 1).trim()));
    }
    return HeadLines(lines.first, headers);
  }

  String? operator [](String name) {
    for (final (n, v) in headers) {
      if (n.toLowerCase() == name) return v;
    }
    return null;
  }

  HeadLines withFirst(String line) => HeadLines(line, headers);

  /// Without what is between the page and this proxy only, and saying that
  /// the connection ends after this message.
  HeadLines closing() {
    const hop = {'connection', 'keep-alive', 'proxy-connection', 'proxy-authorization', 'proxy-authenticate'};
    return HeadLines(first, [
      for (final h in headers)
        if (!hop.contains(h.$1.toLowerCase())) h,
      ('Connection', 'close'),
    ]);
  }

  List<int> encode() =>
      latin1.encode('$first\r\n${headers.map((h) => '${h.$1}: ${h.$2}\r\n').join()}\r\n');
}

/// Reads a head off a byte stream, then hands out the rest of it.
class ByteReader {
  ByteReader(Stream<List<int>> from) : _it = StreamIterator(from);

  final StreamIterator<List<int>> _it;
  Uint8List _left = Uint8List(0);

  /// Up to and including the empty line; null when the stream ends before it.
  /// Throws when it is longer than [max].
  Future<Uint8List?> head(int max) async {
    var buf = _left;
    var from = 0;
    while (true) {
      for (var i = from; i + 3 < buf.length; i++) {
        if (buf[i] == 13 && buf[i + 1] == 10 && buf[i + 2] == 13 && buf[i + 3] == 10) {
          _left = Uint8List.sublistView(buf, i + 4);
          return Uint8List.sublistView(buf, 0, i + 4);
        }
      }
      if (buf.length > max) throw const FormatException('head too long');
      from = max0(buf.length - 3);
      if (!await _it.moveNext()) return null;
      buf = (BytesBuilder(copy: false)..add(buf)..add(_it.current)).takeBytes();
    }
  }

  Stream<List<int>> rest() async* {
    if (_left.isNotEmpty) {
      final left = _left;
      _left = Uint8List(0);
      yield left;
    }
    while (await _it.moveNext()) {
      yield _it.current;
    }
  }

  void cancel() => unawaited(Future.sync(_it.cancel).then((_) {}, onError: (Object _) {}));

  static int max0(int v) => v < 0 ? 0 : v;
}

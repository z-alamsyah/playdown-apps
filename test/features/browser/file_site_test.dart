// Files of a computer as pages, through the real proxy over real sockets.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/browser/data/address.dart';
import 'package:playdown_mobile/features/browser/data/file_site.dart';
import 'package:playdown_mobile/features/browser/data/local_proxy.dart';
import 'package:playdown_mobile/features/browser/data/tunnel.dart';
import 'package:playdown_mobile/features/downloads/data/download_source.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';

class _Disk implements DownloadSource {
  final files = <String, List<int>>{};
  final dirs = <String>{};
  final asked = <String>[];
  Object? fails;
  int open_ = 0, most = 0;
  Duration slow = Duration.zero;

  @override
  Future<DownloadPart> open(String path, {int from = 0, String? tag}) async {
    asked.add(path);
    if (fails case final f?) throw f;
    if (dirs.contains(path)) throw const DownloadRefused(DownloadRefusal.notFile);
    final f = files[path];
    if (f == null) throw const DownloadRefused(DownloadRefusal.gone);
    final start = tag == '"1"' ? from : 0;
    Stream<List<int>> bytes() async* {
      most = ++open_ > most ? open_ : most;
      try {
        await Future<void>.delayed(slow);
        yield f.sublist(start);
      } finally {
        open_--;
      }
    }

    return DownloadPart(from: start, total: f.length, tag: '"1"', bytes: bytes());
  }

  @override
  void close() {}
}

void main() {
  late _Disk disk;
  late FileAddresses addresses;
  late MemoryPrefsStore prefs;
  late LocalProxy proxy;
  final tunnels = <String>[];
  const root = '/Users/me/web';

  setUp(() async {
    HttpOverrides.global = null;
    tunnels.clear();
    disk = _Disk()
      ..files['$root/docs/my plan.html'] = utf8.encode('<link href="../a.css">')
      ..files['$root/a.css'] = utf8.encode('0123456789')
      ..files['$root/.env'] = utf8.encode('secret')
      ..files['/Users/me/other.txt'] = utf8.encode('other')
      ..files['$root/docs/index.html'] = utf8.encode('index')
      ..dirs.add('$root/docs');
    prefs = MemoryPrefsStore();
    addresses = FileAddresses(prefs);
    proxy = LocalProxy(
      (h, p, {plain = false}) async {
        tunnels.add(h);
        throw const TunnelException(TunnelFailure.noSuchName);
      },
      files: FileSite('pc', addresses, disk),
    );
    await proxy.start();
  });
  tearDown(() => proxy.stop());

  String auth() => 'Proxy-Authorization: Basic ${base64.encode(utf8.encode('${LocalProxy.user}:${proxy.password}'))}\r\n';

  Future<String> raw(String request) async {
    final s = await Socket.connect('127.0.0.1', proxy.port);
    s.add(latin1.encode(request));
    final got = await s.fold(BytesBuilder(), (b, d) => b..add(d)).timeout(const Duration(seconds: 5));
    s.destroy();
    return latin1.decode(got.takeBytes());
  }

  Future<String> get(Object url, {String more = '', String method = 'GET'}) =>
      raw('$method $url HTTP/1.1\r\nHost: x\r\n${auth()}$more\r\n');

  Uri plan() => addresses.addressOf('pc', '$root/docs/my plan.html', root: root);

  test('the page, and what it names next to it, with their types; no tunnel is opened', () async {
    final page = await get(plan());
    expect(page, startsWith('HTTP/1.1 200 OK'));
    expect(page, contains('Content-Type: text/html; charset=utf-8'));
    expect(page, endsWith('<link href="../a.css">'));
    final css = await get(plan().resolve('../a.css?v=2'));
    expect(css, contains('Content-Type: text/css'));
    expect(css, endsWith('\r\n\r\n0123456789'));
    expect(tunnels, isEmpty);
  });

  test('iOS: the same inside a CONNECT', () async {
    final u = plan();
    final got = await raw(
      'CONNECT ${u.host}:80 HTTP/1.1\r\n${auth()}\r\nGET ${u.path} HTTP/1.1\r\nHost: ${u.host}\r\n\r\n',
    );
    expect(got, startsWith('HTTP/1.1 200 Connection established\r\n\r\nHTTP/1.1 200 OK'));
    expect(got, endsWith('<link href="../a.css">'));
    expect(await raw('CONNECT ${u.host}:443 HTTP/1.1\r\n${auth()}\r\n'), startsWith('HTTP/1.1 502'));
  });

  test('nothing without the password, outside the folder, hidden, or of an address made up', () async {
    final host = plan().host;
    expect(await raw('GET ${plan()} HTTP/1.1\r\nContent-Length: 0\r\n\r\n'), startsWith('HTTP/1.1 407'));
    for (final p in ['.env', '../other.txt', '%2e%2e/other.txt', '..%2fother.txt', '%2Eenv', 'docs/%2e%2e/.env', 'docs/..%5c.env']) {
      final got = await get('http://$host/$p');
      expect(got, startsWith('HTTP/1.1 403'), reason: p);
    }
    expect(await get('http://${'0' * 32}$fileHostEnd/a.css'), startsWith('HTTP/1.1 404'));
    final other = addresses.addressOf('laptop', '$root/a.css', root: root);
    expect(await get(other), startsWith('HTTP/1.1 404'), reason: "another computer's");
    expect(await get(plan(), method: 'POST', more: 'Content-Length: 0\r\n'), startsWith('HTTP/1.1 405'));
    expect(disk.asked, isEmpty);
    expect(tunnels, isEmpty);
  });

  test('a page in a hidden folder can read next to itself, not other hidden places', () async {
    disk.files['$root/.claude/plans/p.html'] = utf8.encode('p');
    disk.files['$root/.claude/plans/p.css'] = utf8.encode('c');
    final u = addresses.addressOf('pc', '$root/.claude/plans/p.html', root: root);
    expect(await get(u), startsWith('HTTP/1.1 200'));
    expect(await get(u.resolve('p.css')), startsWith('HTTP/1.1 200'));
    expect(await get(u.resolve('/.env')), startsWith('HTTP/1.1 403'));
  });

  test('a file outside the chat\'s folder: its own folder only', () async {
    final u = addresses.addressOf('pc', '/tmp/x/shot.svg', root: root);
    expect(addresses.folderOf(u.host)!.base, '/tmp/x');
    expect(u.path, '/shot.svg');
    expect(addresses.pathOf(u), '/tmp/x/shot.svg');
  });

  test('a folder: its index.html; a file that is gone says so', () async {
    final docs = await get(plan().resolve('/docs'));
    expect(docs, startsWith('HTTP/1.1 302'));
    expect(docs, contains('Location: /docs/\r\n'));
    expect(await get(plan().resolve('/docs/')), endsWith('index'));
    expect(await get(plan().resolve('/none.js')), startsWith('HTTP/1.1 404'));
  });

  test('a part of a file, as videos are asked for', () async {
    final u = plan().resolve('/a.css');
    final head = await get(u, more: 'Range: bytes=0-1\r\n');
    expect(head, startsWith('HTTP/1.1 206'));
    expect(head, contains('Content-Range: bytes 0-1/10'));
    expect(head, endsWith('\r\n\r\n01'));
    final rest = await get(u, more: 'Range: bytes=7-\r\n');
    expect(rest, contains('Content-Range: bytes 7-9/10'));
    expect(rest, endsWith('\r\n\r\n789'));
  });

  test('not connected, or too old: closed without an answer, and the browser knows why', () async {
    disk.fails = TimeoutException('no link');
    expect(await get(plan()), isEmpty);
    expect(proxy.failureFor(plan().host), TunnelFailure.offline);
    disk.fails = const DownloadRefused(DownloadRefusal.old);
    expect(await get(plan()), isEmpty);
    expect(proxy.failureFor(plan().host), TunnelFailure.old);
    disk.fails = null;
    expect(await get(plan()), startsWith('HTTP/1.1 200'));
    expect(proxy.failureFor(plan().host), isNull);
  });

  test('a page with many files: a few at a time, all of them', () async {
    disk.slow = const Duration(milliseconds: 15);
    final all = await Future.wait([for (var i = 0; i < 30; i++) get(plan().resolve('/a.css'))]);
    expect(all.every((a) => a.endsWith('0123456789')), isTrue);
    expect(disk.most, lessThanOrEqualTo(FileSite.atOnce));
  });

  test('the address of a folder stays, also after a restart; old ones go', () {
    final u = plan();
    expect(FileAddresses(prefs).addressOf('pc', '$root/docs/b.html', root: root).host, u.host);
    expect(hostLabel('$u'), 'my plan.html');
    expect(Uri.parse('$u').host, isNot(contains('me')));
    for (var i = 0; i < FileAddresses.most; i++) {
      addresses.addressOf('pc', '/tmp/$i/a.html', root: root);
    }
    expect(addresses.folderOf(u.host), isNull);
    expect(prefs.get(browserFilesPref), hasLength(FileAddresses.most));
  });
}

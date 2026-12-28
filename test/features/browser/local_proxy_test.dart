// The proxy over real sockets on this machine; the tunnel is a plain socket
// here (LinkTunnels is tried against a real companion on the device).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/browser/data/local_proxy.dart';
import 'package:playdown_mobile/features/browser/data/tunnel.dart';

class SocketTunnel implements Tunnel {
  SocketTunnel(this.s) {
    s.done.ignore();
  }
  final Socket s;
  @override
  Stream<List<int>> get down => s;
  @override
  Future<void> send(Stream<List<int>> up) => s.addStream(up);
  @override
  void close() => s.destroy();
}

void main() {
  late LocalProxy proxy;
  final asked = <String>[];
  late Map<String, int> sites; // name → local port

  Future<Tunnel> open(String host, int port, {bool plain = false}) async {
    asked.add('$host:$port${plain ? ' plain' : ''}');
    final p = sites[host];
    if (p == null) throw const TunnelException(TunnelFailure.noSuchName);
    return SocketTunnel(await Socket.connect('127.0.0.1', p));
  }

  setUp(() async {
    HttpOverrides.global = null;
    asked.clear();
    sites = {};
    proxy = LocalProxy(open);
    await proxy.start();
  });
  tearDown(() => proxy.stop());

  String auth() => 'Proxy-Authorization: Basic ${base64.encode(utf8.encode('${LocalProxy.user}:${proxy.password}'))}\r\n';

  /// Everything the proxy answers to [request], until it closes.
  Future<String> ask(String request) async {
    final s = await Socket.connect('127.0.0.1', proxy.port);
    s.add(latin1.encode(request));
    final got = await s.fold(BytesBuilder(), (b, d) => b..add(d)).timeout(const Duration(seconds: 5));
    s.destroy();
    return latin1.decode(got.takeBytes());
  }

  test('nothing is opened without the password of this run', () async {
    final s = await Socket.connect('127.0.0.1', proxy.port);
    s.add(latin1.encode('CONNECT a.corp:443 HTTP/1.1\r\n\r\n'));
    final answer = latin1.decode(await s.first);
    expect(answer, startsWith('HTTP/1.1 407'));
    expect(answer, contains('realm="${proxy.realm}"'));
    s.destroy();
    final wrong = base64.encode(utf8.encode('playdown:nope'));
    final again = await ask('GET http://a.corp/ HTTP/1.1\r\nProxy-Authorization: Basic $wrong\r\nContent-Length: 1\r\n\r\nx');
    expect(again, startsWith('HTTP/1.1 407'));
    expect(asked, isEmpty);
    expect(LocalProxy(open).password, isNot(proxy.password));
  });

  test('CONNECT: asked again with the password on the same connection, then the bytes as they are', () async {
    final before = LocalProxy.passed;
    addTearDown(() => expect(LocalProxy.passed - before, inInclusiveRange(2000000, 4100000), reason: 'all of it is counted'));
    final site = await ServerSocket.bind('127.0.0.1', 0);
    final page = Uint8List.fromList([for (var i = 0; i < 2000000; i++) i % 251]);
    site.listen((c) async {
      final first = await c.first;
      expect(latin1.decode(first), 'early hello');
      c.add(page);
      await c.close();
    });
    sites['a.corp'] = site.port;
    final s = await Socket.connect('127.0.0.1', proxy.port);
    final it = StreamIterator<List<int>>(s);
    s.add(latin1.encode('CONNECT a.corp:443 HTTP/1.1\r\n\r\n'));
    await it.moveNext();
    expect(latin1.decode(it.current), startsWith('HTTP/1.1 407'));
    // The first bytes for the site may come along with the request.
    s.add(latin1.encode('CONNECT a.corp:443 HTTP/1.1\r\n${auth()}\r\nearly hello'));
    final got = BytesBuilder();
    while (await it.moveNext()) {
      got.add(it.current);
    }
    final all = got.takeBytes();
    const ok = 'HTTP/1.1 200 Connection established\r\n\r\n';
    expect(latin1.decode(all.sublist(0, ok.length)), ok);
    expect(all.sublist(ok.length), page);
    expect(asked, ['a.corp:443']);
    s.destroy();
    await site.close();
  });

  test('http://: the site gets a plain request, without the password, and both sides close after it', () async {
    final site = await ServerSocket.bind('127.0.0.1', 0);
    final seen = Completer<String>();
    site.listen((c) async {
      final b = StringBuffer();
      await for (final d in c) {
        b.write(latin1.decode(d));
        if (b.toString().endsWith('body')) break;
      }
      seen.complete(b.toString());
    });
    // Reading stops the socket: answer from a second kind of server below.
    sites['a.corp'] = site.port;
    unawaited(ask('POST http://a.corp:8080/x?y=1 HTTP/1.1\r\nHost: a.corp:8080\r\n${auth()}Proxy-Connection: keep-alive\r\nContent-Length: 4\r\n\r\nbody').then((_) {}, onError: (Object _) {}));
    final got = await seen.future.timeout(const Duration(seconds: 5));
    expect(got, 'POST /x?y=1 HTTP/1.1\r\nHost: a.corp:8080\r\nContent-Length: 4\r\nConnection: close\r\n\r\nbody');
    expect(asked, ['a.corp:8080 plain']);
    await site.close();
  });

  test('http://: a kept-alive answer is passed on as the last one', () async {
    final site = await ServerSocket.bind('127.0.0.1', 0);
    site.listen((c) {
      c.listen((_) {
        c.add(latin1.encode('HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nConnection: keep-alive\r\nSet-Cookie: a=1\r\nSet-Cookie: b=2\r\nContent-Length: 2\r\n\r\nhi'));
        unawaited(c.close());
      }, onError: (Object _) {});
    });
    sites['a.corp'] = site.port;
    final got = await ask('GET http://a.corp HTTP/1.1\r\n${auth()}\r\n');
    expect(got, 'HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nSet-Cookie: a=1\r\nSet-Cookie: b=2\r\nContent-Length: 2\r\nConnection: close\r\n\r\nhi');
    expect(asked, ['a.corp:80 plain']);
    await site.close();
  });

  test("a password asked by the computer's proxy is not a page, nor a question of ours", () async {
    final site = await ServerSocket.bind('127.0.0.1', 0);
    site.listen((c) => c.listen((_) {
      c.add(latin1.encode('HTTP/1.1 407 Proxy Authentication Required\r\nContent-Length: 0\r\n\r\n'));
      unawaited(c.close());
    }, onError: (Object _) {}));
    sites['a.corp'] = site.port;
    expect(await ask('GET http://a.corp/ HTTP/1.1\r\n${auth()}\r\n'), '');
    expect(proxy.failureFor('a.corp'), TunnelFailure.proxyPassword);
    await site.close();
  });

  test('why a site was not reached is kept for the page, until it is', () async {
    expect(await ask('CONNECT Gone.corp:443 HTTP/1.1\r\n${auth()}\r\n'), startsWith('HTTP/1.1 502'));
    expect(await ask('GET http://gone.corp/ HTTP/1.1\r\n${auth()}\r\n'), '', reason: 'not a page of the site');
    expect(proxy.failureFor('gone.corp'), TunnelFailure.noSuchName);
    final site = await ServerSocket.bind('127.0.0.1', 0);
    site.listen((c) => c.destroy());
    sites['gone.corp'] = site.port;
    await ask('CONNECT gone.corp:443 HTTP/1.1\r\n${auth()}\r\n');
    expect(proxy.failureFor('gone.corp'), isNull);
    await site.close();
  });

  test('the page leaves: the connection to the site ends', () async {
    final site = await ServerSocket.bind('127.0.0.1', 0);
    final ended = Completer<void>();
    site.listen((c) => c.listen((_) {}, onDone: ended.complete, onError: (Object _) => ended.isCompleted ? null : ended.complete()));
    sites['a.corp'] = site.port;
    final s = await Socket.connect('127.0.0.1', proxy.port);
    s.add(latin1.encode('CONNECT a.corp:443 HTTP/1.1\r\n${auth()}\r\n'));
    await s.first;
    s.destroy();
    await ended.future.timeout(const Duration(seconds: 5));
    await site.close();
  });

  test('stopped: not alive; junk gets 400', () async {
    expect(await ask('hello\r\n\r\n'), startsWith('HTTP/1.1 400'));
    expect(await ask('GET /x HTTP/1.1\r\n${auth()}\r\n'), startsWith('HTTP/1.1 400'));
    expect(await proxy.alive(), isTrue);
    await proxy.stop();
    expect(await proxy.alive(), isFalse);
  });

  test('authority', () {
    expect(splitAuthority('a.corp:443', null), ('a.corp', 443));
    expect(splitAuthority('[::1]:8080', null), ('::1', 8080));
    expect(splitAuthority('a.corp', 80), ('a.corp', 80));
    for (final bad in ['a.corp', ':80', 'a:0', 'a:70000', 'a b:80', '']) {
      expect(splitAuthority(bad, null), isNull, reason: bad);
    }
  });
}

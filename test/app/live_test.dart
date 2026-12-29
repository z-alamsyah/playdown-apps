// Wave 1 integration: the store drives the links and the links write back
// (lib/app/live.dart), and the router's start / pairing-link rules.

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/live.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/features/computers/data/cubits.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_add_screen.dart';
import 'package:playdown_mobile/screens/phone_a/p0.dart';
import 'package:playdown_mobile/screens/phone_a/p1.dart';

class _Sock implements LinkSocket {
  _Sock(this.addr, this.onText, this.onClosed);

  final String addr;
  final void Function(String) onText;
  final void Function() onClosed;
  bool closed = false;

  @override
  void send(String text) {}

  @override
  void close() => closed = true;

  void say(Json ev) => onText(jsonEncode(ev));
}

class _Server {
  final List<_Sock> socks = [];
  final List<(String, String)> dialed = []; // (addr, token)
  final Set<String> dead = {};
  bool revoked = false;

  /// Dials hang until [answer].
  bool silent = false;
  final List<Completer<void>> _held = [];
  void answer() {
    for (final c in _held) {
      c.complete();
    }
    _held.clear();
  }

  Future<LinkSocket> open(
    LinkTarget t,
    LinkAddr a, {
    required Duration timeout,
    required void Function(String) onText,
    required void Function() onClosed,
  }) async {
    dialed.add((a.addr, t.token));
    if (revoked) throw const LinkRevoked();
    if (silent) {
      final c = Completer<void>();
      _held.add(c);
      await c.future;
    }
    if (dead.contains(a.addr)) throw const LinkError('could not connect');
    final s = _Sock(a.addr, onText, onClosed);
    socks.add(s);
    return s;
  }
}

SavedComputer _pc(String id, List<String> addrs, {String? lastAddr, String access = 'full'}) => SavedComputer(
  id: id,
  name: 'Mac $id',
  addrs: [for (final a in addrs) SavedAddr(addr: a, kind: 'lan')],
  access: access,
  added: DateTime(2026, 12, 25),
  lastAddr: lastAddr,
);

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('mergeAddrs', () {
    test('the computer\'s list first, stored extras kept, at most 6', () {
      const a = SavedAddr(addr: '10.0.2.2:7499', kind: 'lan');
      const b = SavedAddr(addr: '192.168.1.5:7499', kind: 'lan');
      const t = SavedAddr(addr: '100.70.1.2:7499', kind: 'tailscale');
      expect(mergeAddrs([a, b], [t, b]), [t, b, a]);
      final many = [for (var i = 1; i <= 8; i++) SavedAddr(addr: '10.0.0.$i:1', kind: 'lan')];
      expect(mergeAddrs(many, [t]).length, maxSavedAddrs);
      expect(mergeAddrs(many, [t]).first, t);
      // A long list of Wi-Fi addresses does not push the encrypted one out.
      expect(mergeAddrs([t], many), contains(t));
      expect(mergeAddrs([t], many).length, maxSavedAddrs);
    });
  });

  group('ComputerLinkFeeder', () {
    late _Server server;
    late LinkHub hub;
    late JsonComputerStore store;
    late ComputerLinkFeeder feeder;

    void start(List<SavedComputer> list, Map<String, String> tokens) {
      server = _Server();
      hub = LinkHub(opener: server.open);
      store = JsonComputerStore.memory(computers: list, tokens: tokens);
      feeder = ComputerLinkFeeder(store: store, hub: hub);
    }

    tearDown(() {
      feeder.dispose();
      hub.dispose();
    });

    group('Wi-Fi beside Tailscale', () {
      const ts = '100.70.1.2:7499', lan = '192.168.1.5:7499';
      SavedComputer pc({bool wifiToo = false, String? last = lan}) => SavedComputer(
        id: 'a',
        name: 'Mac a',
        addrs: const [SavedAddr(addr: lan, kind: 'lan'), SavedAddr(addr: ts, kind: 'tailscale')],
        access: 'full',
        added: DateTime(2026, 12, 25),
        lastAddr: last,
        wifiToo: wifiToo,
      );
      Set<String> dialled() => {for (final d in server.dialed) d.$1};

      void startOn(SavedComputer c, {bool silent = false}) {
        server = _Server()..silent = silent;
        hub = LinkHub(opener: server.open);
        store = JsonComputerStore.memory(computers: [c], tokens: {'a': 'tok'});
        feeder = ComputerLinkFeeder(store: store, hub: hub);
      }

      test('off: Wi-Fi was the last good address, still only Tailscale is dialled', () async {
        startOn(pc());
        await _settle();
        expect(dialled(), {ts});
        expect(hub.link('a').status.addr, ts);
      });

      test('off: Tailscale fails, also when tried again: Wi-Fi is not dialled', () async {
        startOn(pc());
        server.dead.add(ts);
        await _settle();
        hub.retryNow('a');
        await _settle();
        expect(server.dialed.length, 2);
        expect(dialled(), {ts});
        expect(hub.link('a').status.state, LinkState.down);
      });

      test('off: Tailscale is silent: Wi-Fi is not tried beside it', () async {
        startOn(pc(), silent: true);
        await Future<void>.delayed(PdLink.nextAddrAfter * 2);
        expect(dialled(), {ts});
      });

      test('on: the last good address first, and the other one when it fails', () async {
        startOn(pc(wifiToo: true));
        server.dead.add(lan);
        await _settle();
        expect([for (final d in server.dialed) d.$1], [lan, ts]);
      });

      test('turned on while offline: tried at once; off again: the link leaves Wi-Fi', () async {
        startOn(pc());
        server.dead.add(ts);
        await _settle();
        expect(dialled(), {ts});
        await store.update('a', wifiToo: true);
        await _settle();
        expect(hub.link('a').status.addr, lan);
        final wifi = server.socks.single;
        expect(wifi.closed, isFalse);
        server.dialed.clear();
        await store.update('a', wifiToo: false);
        await _settle();
        expect(wifi.closed, isTrue);
        expect(dialled(), {ts});
      });

      test('turned off while still connecting over Wi-Fi: that try is dropped', () async {
        startOn(pc(wifiToo: true), silent: true);
        await _settle();
        expect(dialled(), {lan});
        server
          ..silent = false
          ..dialed.clear();
        await store.update('a', wifiToo: false);
        await _settle();
        expect(dialled(), {ts});
        server.answer();
        await _settle();
        expect(server.socks.where((s) => s.addr == lan).single.closed, isTrue);
        expect(hub.link('a').status.addr, ts);
      });

      test('only a Wi-Fi address: still connects', () async {
        start([_pc('a', [lan])], {'a': 'tok'});
        await _settle();
        expect(dialled(), {lan});
        expect(hub.link('a').status.state, LinkState.up);
      });
    });

    test('every saved computer is dialled with its token, last good address first', () async {
      start(
        [_pc('a', ['10.0.2.2:1', '10.0.2.2:7499'], lastAddr: '10.0.2.2:7499'), _pc('b', ['10.0.2.2:7500'])],
        {'a': 'tok-a', 'b': 'tok-b'},
      );
      await _settle();
      expect(server.dialed, [('10.0.2.2:7499', 'tok-a'), ('10.0.2.2:7500', 'tok-b')]);
      expect(hub.link('a').status.state, LinkState.up);
      expect(hub.link('a').target!.paired, isTrue);
    });

    test('a dead first address falls through; online writes lastAddr and lastOnline', () async {
      start([_pc('a', ['10.0.2.2:1', '10.0.2.2:7499'])], {'a': 'tok'});
      server.dead.add('10.0.2.2:1');
      await _settle();
      expect(server.dialed.map((d) => d.$1), ['10.0.2.2:1', '10.0.2.2:7499']);
      final c = store.all.single;
      expect(c.lastAddr, '10.0.2.2:7499');
      expect(c.lastOnline, isNotNull);
    });

    test('hello writes access, version, proto and merges the computer\'s addresses', () async {
      start([_pc('a', ['10.0.2.2:7499'])], {'a': 'tok'});
      await _settle();
      server.socks.single.say({
        'ev': 'hello',
        'proto': 4,
        'version': '0.7.0',
        'view_only': true,
        'addrs': [
          {'addr': '100.73.91.102:7499', 'kind': 'tailscale'},
          {'addr': '8.8.8.8:7499', 'kind': 'lan'}, // not allowed: dropped
        ],
      });
      await _settle();
      final c = store.all.single;
      expect(c.access, 'view');
      expect(c.version, '0.7.0');
      expect(c.proto, 4);
      expect(c.addrs.map((a) => a.addr), ['100.73.91.102:7499', '10.0.2.2:7499']);
      expect(c.addrs.first.kind, 'tailscale');
      // It has an encrypted address now: the link moves there.
      expect(server.socks.first.closed, isTrue);
      expect(server.socks.last.addr, '100.73.91.102:7499');
      expect(server.socks, hasLength(2));
    });

    test('an older companion (no view_only, no addrs) keeps what is stored', () async {
      start([_pc('a', ['10.0.2.2:7499'], access: 'view')], {'a': 'tok'});
      await _settle();
      server.socks.single.say({'ev': 'hello', 'proto': 3, 'version': '0.6.0'});
      await _settle();
      final c = store.all.single;
      expect(c.access, 'view');
      expect(c.addrs.map((a) => a.addr), ['10.0.2.2:7499']);
    });

    test('offline writes lastOnline; forget removes the link', () async {
      start([_pc('a', ['10.0.2.2:7499'])], {'a': 'tok'});
      await _settle();
      final first = store.all.single.lastOnline;
      server.socks.single.onClosed();
      await _settle();
      expect(hub.link('a').status.state, isNot(LinkState.up));
      expect(store.all.single.lastOnline, isNotNull);
      expect(first, isNotNull);
      await store.forget('a');
      await _settle();
      expect(hub.computers, isNot(contains('a')));
    });

    test('a removed computer (401) is not dialled again on later store changes', () async {
      start([_pc('a', ['10.0.2.2:7499'])], {'a': 'tok'});
      server.revoked = true;
      await _settle();
      expect(hub.link('a').status.removed, isTrue);
      final n = server.dialed.length;
      await store.update('a', alias: 'Desk');
      await _settle();
      expect(server.dialed.length, n);
    });

    test('a new pairing (new key) for the same id reconnects', () async {
      start([_pc('a', ['10.0.2.2:7499'])], {'a': 'old'});
      server.revoked = true;
      await _settle();
      server.revoked = false;
      await store.add(_pc('a', ['10.0.2.2:7499']), 'new');
      await _settle();
      expect(server.dialed.last, ('10.0.2.2:7499', 'new'));
      expect(hub.link('a').status.state, LinkState.up);
    });
  });

  group('router', () {
    Future<void> pump(WidgetTester tester, String location, {bool Function()? welcome, Size size = const Size(360, 760)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(AppScope(child: PlaydownApp(initialLocation: location, needsWelcome: welcome)));
      await tester.pumpAndSettle();
    }

    testWidgets('home opens P0 while no computer is saved', (tester) async {
      await pump(tester, Routes.sessions, welcome: () => true);
      expect(find.byType(P0Screen), findsOneWidget);
    });

    testWidgets('home opens P1 once a computer is saved', (tester) async {
      await pump(tester, Routes.sessions, welcome: () => false);
      expect(find.byType(P1Screen), findsOneWidget);
    });

    testWidgets('tablet: P0 is shown (no tablet twin) while no computer is saved', (tester) async {
      await pump(tester, Routes.tHome, welcome: () => true, size: const Size(1180, 720));
      expect(find.byType(P0Screen), findsOneWidget);
    });

    testWidgets('a pairing link on / opens the Add screen with that link', (tester) async {
      await pump(tester, '/?c=K7Q2-9XMF&a=10.0.2.2%3A7499&n=Office%20Mac', welcome: () => true);
      final add = tester.widget<PairAddScreen>(find.byType(PairAddScreen));
      expect(add.link?.code, 'K7Q2-9XMF');
      expect(add.link?.addrs, ['10.0.2.2:7499']);
    });

    testWidgets('pairing routes map to their tablet twins with the query', (tester) async {
      expect(phoneToTablet(Uri.parse('/pair/scan')), '/t/pair/scan');
      expect(phoneToTablet(Uri.parse('/pair?c=X&a=Y')), '/t/pair?c=X&a=Y');
      expect(tabletToPhone(Uri.parse('/t/pair/wait')), '/pair/wait');
      await pump(tester, '/pair', size: const Size(1180, 720));
      expect(find.byType(PairAddScreen), findsOneWidget);
    });
  });
}

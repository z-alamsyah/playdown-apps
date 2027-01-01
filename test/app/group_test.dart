// A group over one link: the Members of a Master are computers of their own
// (lib/data/link/nodes.dart, lib/app/live.dart, the store).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/live.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/link/nodes.dart' show Nodes;
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/features/computers/data/cubits.dart';
import 'package:playdown_mobile/features/computers/ui/computer_view.dart';

const _mini = '00000000000000aa', _linux = '00000000000000bb', _kantor = '00000000000000cc';
const _lan = '192.168.1.5:7423', _ts = '100.70.1.2:7423';

class _Sock implements LinkSocket {
  _Sock(this.addr, this.onText, this.onClosed);

  final String addr;
  final void Function(String) onText;
  final void Function() onClosed;
  final List<Json> sent = [];

  @override
  void send(String text) => sent.add(jsonDecode(text) as Json);

  @override
  void close() {}

  void say(Json ev) => onText(jsonEncode(ev));

  /// As the engine: the node last.
  void of(String node, Json ev) => onText(jsonEncode({...ev, 'node': node}));

  void hello({List<String> caps = const ['nodes'], String? node = _mini, bool viewOnly = false}) => say({
    'ev': 'hello',
    'proto': 12,
    'view_only': viewOnly,
    'engine': {'version': '2.0.0', 'node': ?node, 'caps': caps},
  });
}

class _Server {
  final Map<String, List<_Sock>> socks = {};
  final Set<String> dead = {};

  Future<LinkSocket> open(
    LinkTarget t,
    LinkAddr a, {
    required Duration timeout,
    required void Function(String) onText,
    required void Function() onClosed,
  }) async {
    if (dead.contains(a.addr)) throw const LinkError('could not connect');
    final s = _Sock(a.addr, onText, onClosed);
    (socks[a.addr] ??= []).add(s);
    return s;
  }

  _Sock get last => socks.values.expand((s) => s).last;
}

Json _node(String node, String name, {String status = 'online', bool self = false, bool viewOnly = false, String? home}) =>
    {'node': node, 'name': name, 'status': status, 'self': self, if (!self) 'view_only': viewOnly, 'home': ?home};

Json _nodes(List<Json> members) => {
  'ev': 'nodes',
  'nodes': [_node(_mini, 'Mac mini', self: true), ...members],
};

SavedComputer _pc(String id, String name, {List<String> addrs = const [_lan], String? last}) => SavedComputer(
  id: id,
  name: name,
  addrs: [for (final a in addrs) SavedAddr(addr: a, kind: a == _ts ? 'tailscale' : 'lan')],
  access: 'full',
  added: DateTime(2026, 12, 25),
  lastAddr: last,
  wifiToo: true,
);

Future<void> _settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _Server server;
  late LinkHub hub;
  late JsonComputerStore store;
  late ComputerLinkFeeder feeder;

  Future<void> start(List<SavedComputer> list, {JsonComputerStore? on, String? Function(String)? homeOf, Set<String> dead = const {}}) async {
    server = _Server()..dead.addAll(dead);
    hub = LinkHub(opener: server.open);
    store = on ?? JsonComputerStore.memory(computers: list, tokens: {for (final c in list) c.id: 'key-${c.id}'});
    feeder = ComputerLinkFeeder(store: store, hub: hub, homeOf: homeOf);
    addTearDown(() {
      feeder.dispose();
      hub.dispose();
    });
    await _settle();
  }

  Future<_Sock> joined([List<Json>? members]) async {
    final s = server.last..hello();
    await _settle();
    s.say(_nodes(members ?? [_node(_linux, 'Linux server'), _node(_kantor, 'PC Kantor', status: 'offline')]));
    await _settle();
    return s;
  }

  List<(String, String?)> saved() => [for (final c in store.all) (c.name, c.via)];

  test('the Members stand after their Master and answer on its link', () async {
    await start([_pc('m', 'Mac mini'), _pc('x', 'MacBook', addrs: [_ts])]);
    final s = server.socks[_lan]!.single..hello();
    await _settle();
    expect(s.sent.where((m) => m['cmd'] == 'nodes_watch'), hasLength(1));
    s.say(_nodes([_node(_linux, 'Linux server', viewOnly: true), _node(_kantor, 'PC Kantor', status: 'offline')]));
    await _settle();
    expect(saved(), [('Mac mini', null), ('Linux server', 'm'), ('PC Kantor', 'm'), ('MacBook', null)]);
    final linux = hub.link(_linux);
    expect(linux.status.online, isTrue);
    expect(linux.status.viewOnly, isTrue);
    expect(linux.proto, 12);
    expect(hub.link(_kantor).status.offline, isTrue);
    expect(s.sent.last, {'node': _linux, 'op': 'sessions'});

    // Each has its own list; the same ID may be in both.
    s.say({'ev': 'sessions', 'sessions': [{'id': 't1', 'label': 'mini'}]});
    s.of(_linux, {'ev': 'sessions', 'sessions': [{'id': 't1', 'label': 'linux'}]});
    expect(hub.link('m').status.sessions.single['label'], 'mini');
    expect(linux.status.sessions.single['label'], 'linux');

    final answer = linux.rpc<Object?>('stat', {'path': '/'});
    final rpc = s.sent.last;
    expect((rpc['node'], rpc['cmd']), (_linux, 'stat'));
    s.of(_linux, {'ev': 'rpc_result', 'ok': true, 'result': 7, 'rid': rpc['rid']});
    expect(await answer, 7);
  });

  test('lists that come right behind the news are not lost', () async {
    await start([_pc('m', 'Mac mini')]);
    final s = server.last..hello();
    await _settle();
    s.say(_nodes([_node(_linux, 'Linux server')]));
    s.of(_linux, {'ev': 'sessions', 'sessions': [{'id': 't1'}]});
    await _settle();
    expect(hub.link(_linux).status.sessions, hasLength(1));
  });

  test('a file of a Member is asked for at the address its Master is on', () async {
    await start([_pc('m', 'Mac mini', addrs: [_lan, _ts])], dead: {_lan});
    await joined();
    final link = hub.link(_linux), target = link.target!;
    expect(link.status.addr, _ts);
    final at = target.addrs.firstWhere((a) => a.addr == link.status.addr);
    expect(target.fileUriFor(at, '/a b').queryParameters, {'dt': 'key-m', 'path': '/a b', 'node': _linux});
    expect(target.filesUriFor(at, '/p').queryParameters['node'], _linux);
    expect(hub.link('m').target!.fileUriFor(at, '/a').queryParameters.containsKey('node'), isFalse);
  });

  test('the Master goes: they wait, and are back with it', () async {
    await start([_pc('m', 'Mac mini')]);
    final s = await joined();
    server.dead.add(_lan);
    s.onClosed();
    expect(hub.link(_linux).status.offline, isFalse, reason: 'it may be back in a moment');
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    expect(hub.link(_linux).status.offline, isTrue);
    expect(saved(), hasLength(3));
    final master = ComputerView.live(store.all[0], hub.link('m').status);
    final member = ComputerView.live(store.all[1], hub.link(_linux).status, master: master);
    expect(member.groupStatus, 'Waiting for Mac mini');
    expect(member.canRetry, isFalse);

    server.dead.clear();
    hub.retryNow(_linux); // a Member is tried through its Master
    await _settle();
    expect(hub.link('m').online, isTrue);
    await joined();
    expect(hub.link(_linux).online, isTrue);
  });

  test('a Member goes and comes back; one that has to be updated says so', () async {
    await start([_pc('m', 'Mac mini')]);
    final s = await joined();
    s.say(_nodes([_node(_linux, 'Linux server', status: 'offline'), _node(_kantor, 'PC Kantor', status: 'update')]));
    await _settle();
    expect(hub.link(_linux).online, isFalse);
    final master = ComputerView.live(store.all[0], hub.link('m').status);
    ComputerView view(int i) => ComputerView.live(store.all[i], hub.link(store.all[i].id).status, master: master);
    expect(view(1).groupStatus, startsWith('Offline since'));
    expect(view(2).groupStatus, 'Update Playdown there');
    s.say(_nodes([_node(_linux, 'Linux server'), _node(_kantor, 'PC Kantor')]));
    await _settle();
    expect([hub.link(_linux).online, hub.link(_kantor).online], [true, true]);
    expect(view(1).statusLine, 'via Mac mini · Full access');
  });

  test('a device that may only look at the Master may only look at all', () async {
    await start([_pc('m', 'Mac mini')]);
    final s = server.last..hello(viewOnly: true);
    await _settle();
    s.say(_nodes([_node(_linux, 'Linux server')]));
    await _settle();
    expect(store.all[1].viewOnly, isTrue);
    expect(hub.link(_linux).viewOnly, isTrue);
  });

  test('it left the group, or the Master was forgotten: gone', () async {
    await start([_pc('m', 'Mac mini')]);
    final s = await joined();
    s.say(_nodes([_node(_linux, 'Linux server')]));
    await _settle();
    expect(saved(), [('Mac mini', null), ('Linux server', 'm')]);
    expect(hub.computers, isNot(contains(_kantor)));
    await store.forget('m');
    await _settle();
    expect(store.all, isEmpty);
    expect(hub.computers, isEmpty);
  });

  test('keep connected is the Master\'s', () async {
    await start([_pc('m', 'Mac mini')]);
    await joined();
    await store.update('m', keepConnected: false);
    expect([for (final c in store.all) c.keepConnected], [false, false, false]);
  });

  test('a companion without a group is not asked for one', () async {
    await start([_pc('m', 'Mac mini')]);
    final s = server.last..say({'ev': 'hello', 'proto': 12});
    await _settle();
    expect(s.sent.where((m) => m['cmd'] == 'nodes_watch'), isEmpty);
    // And what looks like a Member's is then just a text of this one.
    s.of(_linux, {'ev': 'sessions', 'sessions': [{'id': 't1'}]});
    expect(hub.link('m').status.sessions, hasLength(1));
  });

  group('paired by itself before', () {
    test('known by its node: one computer, its id and key stay, back on its own later', () async {
      await start([_pc('m', 'Mac mini'), _pc('old', 'Linux', addrs: [_ts])]);
      server.socks[_ts]!.single.hello(node: _linux);
      final s = server.socks[_lan]!.single..hello();
      await _settle();
      s.say(_nodes([_node(_linux, 'Linux server')]));
      await _settle();
      expect([for (final c in store.all) (c.id, c.via)], [('m', null), ('old', 'm')]);
      expect(hub.link('old').target!.node, _linux);
      expect(hub.link('old').online, isTrue);
      s.say(_nodes([]));
      await _settle();
      expect([for (final c in store.all) (c.id, c.via)], [('m', null), ('old', null)]);
      expect(hub.link('old').target!.token, 'key-old');
      expect(hub.link('old').target!.node, isNull);
    });

    test('not known yet: by name and home, once it cannot be reached', () async {
      await start(
        [_pc('m', 'Mac mini'), _pc('old', 'Linux server', addrs: [_ts])],
        dead: {_ts},
        homeOf: (id) => id == 'old' ? '/home/me' : null,
      );
      final s = server.socks[_lan]!.single..hello();
      await _settle();
      s.say(_nodes([_node(_linux, 'Linux server', home: '/home/other')]));
      await _settle();
      expect(store.all, hasLength(3), reason: 'another home folder: another computer');
      s.say(_nodes([_node(_linux, 'Linux server', home: '/home/me')]));
      await _settle();
      expect([for (final c in store.all) (c.id, c.via)], [('m', null), ('old', 'm')]);
    });

    test('the same name, but reached by itself: two computers', () async {
      await start([_pc('m', 'Mac mini'), _pc('old', 'Linux server', addrs: [_ts])]);
      server.socks[_ts]!.single.hello(node: '00000000000000dd');
      final s = server.socks[_lan]!.single..hello();
      await _settle();
      s.say(_nodes([_node(_linux, 'Linux server')]));
      await _settle();
      expect(store.all, hasLength(3));
    });

    test('paired while it is in the group: still one', () async {
      await start([_pc('m', 'Mac mini')]);
      await joined();
      await store.add(_pc('new', 'Linux', addrs: [_ts]), 'key');
      await _settle();
      server.socks[_ts]!.single.hello(node: _linux);
      await _settle();
      expect([for (final c in store.all) (c.id, c.via)], [('m', null), ('new', 'm'), (_kantor, 'm')]);
    });
  });

  test('kept on disk; a new pairing with the Master keeps them', () async {
    final dir = Directory.systemTemp.createTempSync('pd-group');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/computers.json';
    final a = await JsonComputerStore.open(path: path);
    await a.add(_pc('m', 'Mac mini'), 'key');
    await a.setMembers('m', const [Member(node: _linux, name: 'Linux server')]);
    await a.update(_linux, alias: 'Box');
    await a.add(_pc('m2', 'Mac mini'), 'key2');
    await a.close();
    final b = await JsonComputerStore.open(path: path);
    expect([for (final c in b.all) (c.id, c.displayName, c.via)], [('m2', 'Mac mini', null), (_linux, 'Box', 'm2')]);
    expect(await b.token(_linux), isNull);
  });

  test('a big message of a Member names it in every part', () {
    final part = jsonDecode(Nodes.named(_linux, '{"op":"part","k":"1","i":0,"n":2,"d":"{\\"op\\":\\"ui_send\\""}')) as Json;
    expect(part['k'], '$_linux/1');
    expect(part['d'], startsWith('{"node":"$_linux","op"'));
    expect(Nodes.split('{"ev":"part","k":"$_linux/1","i":0}').$1, _linux);
  });
}

// Wave 2 integrator post-step: the stored hello (late listeners), S-C4 on the
// link (lists cleared, "Playdown is closed" card), workspace branch, the
// live /resume route, and the index reading a hello that went by.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/ui/computer_view.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/index.dart';
import 'package:playdown_mobile/features/sessions/data/local_store.dart';

import '../data/support.dart' show FakeClock;
import '../features/sessions/data/fakes.dart';

class _Sock implements LinkSocket {
  _Sock(this.onText);

  final void Function(String) onText;

  @override
  void send(String text) {}

  @override
  void close() {}

  void say(Json ev) => onText(jsonEncode(ev));
}

class _Server {
  final List<_Sock> socks = [];

  Future<LinkSocket> open(
    LinkTarget t,
    LinkAddr a, {
    required Duration timeout,
    required void Function(String) onText,
    required void Function() onClosed,
  }) async {
    final s = _Sock(onText);
    socks.add(s);
    return s;
  }
}

const _target = LinkTarget(host: '127.0.0.1', port: 7423, token: 't0k');

void main() {
  group('link', () {
    late _Server server;
    late PdLink link;

    setUp(() async {
      server = _Server();
      link = PdLink(opener: server.open, clock: FakeClock());
      link.connect(_target);
      await settle();
    });

    tearDown(() => link.dispose());

    test('keeps the hello of the open connection; forgets it on disconnect', () async {
      expect(link.status.hello, isNull);
      server.socks.last.say({'ev': 'hello', 'proto': 5, 'playdown': true, 'home': '/Users/me'});
      await settle();
      expect(link.status.hello?['home'], '/Users/me');
      expect(link.status.playdownClosed, isFalse);
      link.disconnect();
      expect(link.status.hello, isNull);
    });

    test('S-C4: Playdown going away clears the lists; coming back updates the hello', () async {
      final s = server.socks.last;
      s.say({'ev': 'hello', 'proto': 5, 'playdown': true});
      s.say({
        'ev': 'sessions',
        'sessions': [
          {'id': 't1', 'label': 'Terminal 1', 'status': 'idle', 'ws': 'main'},
        ],
      });
      s.say({
        'ev': 'workspaces',
        'workspaces': [
          {'ws': 'main', 'root': '/p', 'name': 'p', 'open': true, 'sessions': 1, 'blocked': 0, 'branch': 'feat/x'},
        ],
      });
      await settle();
      expect(link.status.workspaces.single.branch, 'feat/x');
      expect(link.status.sessions, hasLength(1));
      s.say({'ev': 'playdown', 'up': false});
      await settle();
      expect(link.status.sessions, isEmpty);
      expect(link.status.workspaces, isEmpty);
      expect(link.status.playdownClosed, isTrue);
      s.say({'ev': 'playdown', 'up': true});
      await settle();
      expect(link.status.playdownClosed, isFalse);
      expect(link.status.hello?['playdown'], isTrue);
    });

    test('a hello saying Playdown is closed drops the lists of a previous connection', () async {
      final s = server.socks.last;
      s.say({
        'ev': 'sessions',
        'sessions': [
          {'id': 't1', 'label': 'Terminal 1', 'status': 'idle', 'ws': 'main'},
        ],
      });
      s.say({'ev': 'hello', 'proto': 5, 'playdown': false});
      await settle();
      expect(link.status.sessions, isEmpty);
      expect(link.status.playdownClosed, isTrue);
    });

    test('branch is absent outside a repository or on an older desktop', () {
      expect(Workspace.fromJson({'ws': 'w', 'root': '/p'}).branch, isNull);
      expect(Workspace.fromJson({'ws': 'w', 'root': '/p', 'branch': ''}).branch, isNull);
    });
  });

  test('computer card: "Playdown is closed" instead of stale counts', () {
    final c = SavedComputer(id: 'A', name: 'Office Mac', addrs: const [SavedAddr(addr: '10.0.2.2:7499', kind: 'lan')], access: 'full', added: DateTime(2026, 12, 25));
    const closed = LinkStatus(state: LinkState.up, proto: 5, hello: {'ev': 'hello', 'playdown': false});
    expect(ComputerView.live(c, closed).summary, ComputerTexts.playdownClosed);
    const running = LinkStatus(state: LinkState.up, proto: 5, hello: {'ev': 'hello', 'playdown': true});
    expect(ComputerView.live(c, running).summary, isNot(ComputerTexts.playdownClosed));
  });

  test('index: a computer watched after its hello still learns home and Playdown state', () async {
    final link = FakeSessionLink();
    link.status = const LinkStatus(state: LinkState.up, proto: 5, hello: {'ev': 'hello', 'playdown': false, 'home': '/Users/me'});
    final index = SessionsIndex(linkOf: (_) => link, local: SessionsLocal(MemoryPrefsStore()), clock: FakeClock());
    addTearDown(index.dispose);
    index.setComputers(const [IndexComputer(id: 'A', name: 'Office Mac')]);
    await settle();
    final c = index.current.computer('A')!;
    expect(c.home, '/Users/me');
    expect(c.playdownClosed, isTrue);
  });

  group('routes', () {
    test('/resume with a live folder and computer opens that folder on the tablet', () {
      expect(
        phoneToTablet(Uri.parse('/resume?folder=${Uri.encodeQueryComponent('/Users/me/proj')}&cid=A')),
        Routes.tFolderOf('A', '/Users/me/proj'),
      );
    });

    test('/resume with a mock folder id keeps the mock mapping', () {
      expect(phoneToTablet(Uri.parse('/resume?folder=web-app')), startsWith('/t/folder/'));
    });

    test('a live session maps to its folder through the lookup', () {
      expect(
        phoneToTablet(Uri.parse(Routes.sessionOf('A', 'c1')), sessionRoot: (c, s) => c == 'A' && s == 'c1' ? '/p' : null),
        Routes.tFolderOf('A', '/p', session: 'c1'),
      );
    });
  });
}

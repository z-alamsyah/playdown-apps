// NOTIF-1 / NOTIF-2 at run time: the AlertCenter over fake links (banners in
// the foreground, posts in the background, withdraw, suppression, actions).
// testWidgets for its fake timers (4 s finished, 3 s peek wait).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/sync/clock.dart';
import 'package:playdown_mobile/features/alerts/alerts.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart';

import 'fakes.dart';

/// Wall time moved by hand (timers stay the test's fake ones).
class TestClock extends SyncClock {
  DateTime t = DateTime(2026, 12, 25, 14, 3);

  @override
  DateTime now() => t;
}

class Rig {
  Rig({
    bool foreground = true,
    AlertPrefs Function(String)? prefs,
    AlertPeek? peek,
    AlertSessionMuted? sessionMuted,
    bool lock = false,
  }) {
    center = AlertCenter(
      linkOf: (cid) => links.putIfAbsent(cid, FakeLink.new),
      prefsOf: prefs ?? (_) => const AlertPrefs(),
      poster: poster,
      peek: peek,
      sessionMuted: sessionMuted,
      lockVisible: () => lock,
      clock: clock,
    );
    center.setForeground(foreground);
  }

  final clock = TestClock();
  final links = <String, FakeLink>{};

  /// Moves the wall clock and the fake timers together.
  Future<void> advance(WidgetTester t, Duration d) async {
    clock.t = clock.t.add(d);
    await t.pump(d);
  }
  final poster = RecordingPoster();
  late final AlertCenter center;

  FakeLink link(String cid) => links[cid]!;

  /// Pairs [cids] and connects each with a baseline list.
  Future<void> connect(WidgetTester t, List<String> cids, {Map<String, List<Map<String, Object?>>> rows = const {}}) async {
    center.setComputers([for (final c in cids) AlertComputer(id: c, name: 'Name-$c')]);
    for (final c in cids) {
      final l = link(c);
      l.up();
      l.workspaces([wsRow('win-1', '/Users/me/proj/main')]);
      l.sessions(rows[c] ?? [row('t1', 'working'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    }
    await settle(t);
  }

  List<String> get titles => [for (final b in center.banners) b.title];
}

void main() {
  testWidgets('baseline: what already waits does not alert; a new block does (banner, no post)', (t) async {
    final r = Rig();
    await r.connect(t, ['c1'], rows: {
      'c1': [row('t1', 'blocked'), row('t2', 'working')],
    });
    expect(r.center.banners, isEmpty);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'blocked')]);
    await settle(t);
    expect(r.titles, ['Terminal 2 needs you']);
    expect(r.center.banners.single.where, 'Name-c1 · main');
    expect(r.poster.posts, isEmpty);
  });

  testWidgets('NOTIF-2: newest first; same session replaces; Finished closes after 4 s, Needs you stays', (t) async {
    final r = Rig();
    await r.connect(t, ['c1']);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'done'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.titles, ['Terminal 2 finished', 'Terminal 1 needs you']);
    expect(r.center.banners.first.expiresAt, isNotNull);
    await t.pump(const Duration(seconds: 3));
    expect(r.titles, hasLength(2));
    await t.pump(const Duration(milliseconds: 1100));
    expect(r.titles, ['Terminal 1 needs you']);
    await t.pump(const Duration(minutes: 5));
    expect(r.titles, ['Terminal 1 needs you']);
  });

  testWidgets('withdraw: leaving blocked removes the banner and cancels the notification by key', (t) async {
    final r = Rig();
    await r.connect(t, ['c1']);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.titles, ['Terminal 1 needs you']);
    // Allow on another device: the session runs again.
    r.link('c1').sessions([row('t1', 'working'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.center.banners, isEmpty);
    expect(r.poster.cancels, ['c1/t1']);
  });

  testWidgets('background: a system notification with the row pv text and Allow/Deny (full access)', (t) async {
    final r = Rig(foreground: false, lock: true);
    await r.connect(t, ['c1']);
    r.link('c1').sessions([
      row('t1', 'working'),
      row('t2', 'working'),
      row('u1', 'blocked', chat: true, pv: {'r': 'q7', 'n': 'Bash', 'cmd': 'pnpm test'}),
    ]);
    await settle(t);
    expect(r.center.banners, isEmpty, reason: 'no banners while in the background');
    final p = r.poster.posts.single;
    expect(p.key, 'c1/u1');
    expect(p.title, 'Needs you — main · Name-c1');
    expect(p.text, 'Bash: pnpm test');
    expect(p.req, 'q7');
    expect(p.lockVisible, isTrue);
    expect(p.root, '/Users/me/proj/main');
  });

  testWidgets('background, view-only computer: text but no buttons', (t) async {
    final r = Rig(foreground: false);
    r.center.setComputers([const AlertComputer(id: 'c1', name: 'A')]);
    final l = r.link('c1')..up(viewOnly: true);
    l.sessions([row('u1', 'working', chat: true)]);
    await settle(t);
    l.sessions([row('u1', 'blocked', chat: true, pv: {'r': 'q7', 'n': 'Bash', 'cmd': 'ls'})]);
    await settle(t);
    expect(r.poster.posts.single.text, 'Bash: ls');
    expect(r.poster.posts.single.req, '');
  });

  testWidgets('background chat without pv: the request is peeked first; a slow peek posts after 3 s', (t) async {
    final calls = <Alert>[];
    Completer<PendingRequest?>? pending;
    final r = Rig(
      foreground: false,
      peek: (a) {
        calls.add(a);
        pending = Completer<PendingRequest?>();
        return pending!.future;
      },
    );
    await r.connect(t, ['c1']);
    r.link('c1').sessions([row('t1', 'working'), row('t2', 'working'), row('u1', 'blocked', chat: true)]);
    await settle(t);
    expect(calls.single.session, 'u1');
    expect(r.poster.posts, isEmpty);
    pending!.complete(PendingRequest.fromJson({'r': 'q9', 'n': 'Bash', 'cmd': 'cargo test'}));
    await settle(t);
    expect(r.poster.posts.single.text, 'Bash: cargo test');
    expect(r.poster.posts.single.req, 'q9');

    // A peek that never answers: posted without buttons after 3 s.
    r.link('c1').sessions([row('t1', 'working'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    await r.advance(t, const Duration(seconds: 31));
    r.link('c1').sessions([row('t1', 'working'), row('t2', 'working'), row('u1', 'blocked', chat: true)]);
    await settle(t);
    expect(r.poster.posts, hasLength(1));
    await r.advance(t, const Duration(seconds: 3));
    await settle(t);
    expect(r.poster.posts, hasLength(2));
    expect(r.poster.posts.last.req, '');
    expect(r.poster.posts.last.text, 'Claude');
  });

  testWidgets('background: answered during the peek = no post (withdrawn first)', (t) async {
    final pending = Completer<PendingRequest?>();
    final r = Rig(foreground: false, peek: (_) => pending.future);
    await r.connect(t, ['c1']);
    r.link('c1').sessions([row('t1', 'working'), row('t2', 'working'), row('u1', 'blocked', chat: true)]);
    await settle(t);
    r.link('c1').sessions([row('t1', 'working'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    pending.complete(PendingRequest.fromJson({'r': 'q', 'n': 'Bash'}));
    await settle(t);
    expect(r.poster.posts, isEmpty);
    expect(r.poster.cancels, ['c1/u1']);
  });

  testWidgets('foreground chat without pv: banner at once, preview filled in by the peek', (t) async {
    final pending = Completer<PendingRequest?>();
    final r = Rig(peek: (_) => pending.future);
    await r.connect(t, ['c1']);
    r.link('c1').sessions([row('t1', 'working'), row('t2', 'working'), row('u1', 'blocked', chat: true)]);
    await settle(t);
    expect(r.titles, ['Claude needs you']);
    expect(r.center.banners.single.preview, isNull);
    pending.complete(PendingRequest.fromJson({'r': 'q', 'q': [{'q': 'Ship 1.0.1 to the store?'}]}));
    await settle(t);
    expect(r.center.banners.single.preview, 'Asks: "Ship 1.0.1 to the store?"');
  });

  testWidgets('no banner for the session on screen; opening a session drops its banner', (t) async {
    final r = Rig();
    await r.connect(t, ['c1']);
    r.center.setLocation('/session/c1/t1');
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'blocked'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.titles, ['Terminal 2 needs you']);
    r.center.setLocation('/session/c1/t2');
    expect(r.center.banners, isEmpty);
    expect(r.poster.cancels, contains('c1/t2'));
    // A tablet pane that reports its active tab.
    r.center.setLocation('/t');
    r.center.reportOnScreen('pane', {const SessionKey('c1', 'u1')});
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'blocked'), row('u1', 'blocked', chat: true)]);
    await settle(t);
    expect(r.center.banners, isEmpty);
  });

  testWidgets('dismiss (✕ / swipe) closes; open returns the location and closes', (t) async {
    final r = Rig();
    await r.connect(t, ['c1']);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'blocked'), row('u1', 'working', chat: true)]);
    await settle(t);
    // Same list: the later row is the newer banner.
    expect(r.titles, ['Terminal 2 needs you', 'Terminal 1 needs you']);
    r.center.dismiss('c1/t2');
    expect(r.titles, ['Terminal 1 needs you']);
    expect(r.center.open('c1/t1', tablet: false), '/session/c1/t1');
    expect(r.center.banners, isEmpty);
    expect(r.center.open('c1/t1', tablet: false), isNull);
  });

  testWidgets('tablet open: the folder with the session tab active', (t) async {
    final r = Rig();
    await r.connect(t, ['c1']);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.center.open('c1/t1', tablet: true), '/t/folder/c1/%2FUsers%2Fme%2Fproj%2Fmain?session=t1');
  });

  testWidgets('answer (notification Allow / Deny): ui_allow / ui_deny {id, req}, notification cancelled', (t) async {
    final r = Rig(foreground: false);
    await r.connect(t, ['c1']);
    expect(r.center.answer(computer: 'c1', session: 'u1', req: 'q7', act: 'allow'), isTrue);
    expect(r.link('c1').ops('ui_allow'), [
      {'op': 'ui_allow', 'id': 'u1', 'req': 'q7'},
    ]);
    expect(r.center.answer(computer: 'c1', session: 'u1', req: 'q8', act: 'deny'), isTrue);
    expect(r.link('c1').ops('ui_deny'), [
      {'op': 'ui_deny', 'id': 'u1', 'req': 'q8'},
    ]);
    expect(r.poster.cancels, ['c1/u1', 'c1/u1']);
    expect(r.center.answer(computer: 'c1', session: 'u1', req: 'q8', act: 'maybe'), isFalse);
    expect(r.center.answer(computer: 'zz', session: 'u1', req: 'q8', act: 'allow'), isFalse);
    r.link('c1').down();
    expect(r.center.answer(computer: 'c1', session: 'u1', req: 'q8', act: 'allow'), isFalse);
  });

  testWidgets('reconnect in the background: what began to wait or finished meanwhile is posted, what was answered is withdrawn', (t) async {
    final r = Rig(foreground: false);
    await r.connect(t, ['c1']);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'blocked'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.poster.posts, hasLength(2));
    r.link('c1').down();
    await settle(t);
    r.link('c1').up();
    r.link('c1').deliver({'ev': 'hello', 'proto': 12, 'playdown': true});
    r.link('c1').sessions([row('t1', 'working'), row('t2', 'blocked'), row('u1', 'blocked', chat: true)]);
    await settle(t);
    expect(r.poster.posts, hasLength(3), reason: 'u1 began to wait while away; t2 waited before and is not said twice');
    expect(r.poster.posts.last.key, 'c1/u1');
    expect(r.poster.cancels, ['c1/t1']);
    // The connection is lost again, and t1 finishes.
    r.link('c1').down();
    await settle(t);
    r.link('c1').up();
    r.link('c1').sessions([row('t1', 'done'), row('t2', 'blocked'), row('u1', 'blocked', chat: true)]);
    await settle(t);
    expect(r.poster.posts, hasLength(4));
    expect(r.poster.posts.last.key, 'c1/t1');
  });

  testWidgets('background: the next request of a waiting chat replaces the notification, and is heard', (t) async {
    final r = Rig(foreground: false);
    await r.connect(t, ['c1']);
    for (final (req, cmd) in [('q1', 'pnpm test'), ('q2', 'git push')]) {
      r.link('c1').sessions([
        row('t1', 'working'),
        row('t2', 'working'),
        row('u1', 'blocked', chat: true, pv: {'r': req, 'n': 'Bash', 'cmd': cmd}),
      ]);
      await settle(t);
    }
    expect([for (final p in r.poster.posts) (p.key, p.req, p.text, p.toArgs()['again'])], [
      ('c1/u1', 'q1', 'Bash: pnpm test', null),
      ('c1/u1', 'q2', 'Bash: git push', true),
    ]);
    expect(r.poster.cancels, isEmpty);
  });

  testWidgets('reconnect on screen: alerts after a short loss, not for what the opened app shows anyway', (t) async {
    final r = Rig();
    await r.connect(t, ['c1']);
    r.link('c1').down();
    await settle(t);
    r.link('c1').up();
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.titles, ['Terminal 1 needs you']);
    // Lost while in the background, back once the app was opened.
    r.center.setForeground(false);
    r.link('c1').down();
    await settle(t);
    r.center.setForeground(true);
    r.link('c1').up();
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'blocked'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.titles, ['Terminal 1 needs you']);
  });

  testWidgets('reconnect while Playdown is not running: a baseline', (t) async {
    final r = Rig(foreground: false);
    await r.connect(t, ['c1']);
    r.link('c1').down();
    await settle(t);
    r.link('c1').up();
    r.link('c1').deliver({'ev': 'hello', 'proto': 12, 'playdown': false});
    r.link('c1').sessions([row('t1', 'blocked')]);
    await settle(t);
    expect(r.poster.posts, isEmpty);
  });

  testWidgets('Playdown quits (S-C4): a new baseline when it is back', (t) async {
    final r = Rig();
    await r.connect(t, ['c1']);
    r.link('c1').deliver({'ev': 'playdown', 'up': false});
    r.link('c1').sessions([]);
    r.link('c1').deliver({'ev': 'playdown', 'up': true});
    r.link('c1').deliver({'ev': 'playdown', 'up': false});
    r.link('c1').sessions([row('t1', 'blocked')]);
    await settle(t);
    expect(r.center.banners, isEmpty);
  });

  testWidgets('watched late: the lists the link already holds are the baseline', (t) async {
    final r = Rig();
    final l = r.links['c1'] = FakeLink();
    l.up();
    l.workspaces([wsRow('win-1', '/p/x')]);
    l.sessions([row('t1', 'blocked'), row('t2', 'working')]);
    r.center.setComputers([const AlertComputer(id: 'c1', name: 'A')]);
    await settle(t);
    expect(r.center.banners, isEmpty);
    l.sessions([row('t1', 'blocked'), row('t2', 'blocked')]);
    await settle(t);
    expect(r.titles, ['Terminal 2 needs you']);
    expect(r.center.banners.single.where, 'A · x');
  });

  testWidgets('a forgotten computer: its alerts are taken back, its links unwatched', (t) async {
    final r = Rig();
    await r.connect(t, ['c1', 'c2']);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    r.link('c2').sessions([row('t1', 'blocked'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.center.banners, hasLength(2));
    r.center.setComputers([const AlertComputer(id: 'c2', name: 'Name-c2')]);
    expect([for (final b in r.center.banners) b.key], ['c2/t1']);
    expect(r.poster.cancels, ['c1/t1']);
    expect(r.link('c1').handlers('sessions'), 0);
  });

  testWidgets('session muted by its chat id (async): nothing shows', (t) async {
    final r = Rig(sessionMuted: (k, chat) async => chat && k.id == 'u1');
    await r.connect(t, ['c1']);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'working'), row('u1', 'blocked', chat: true)]);
    await settle(t);
    expect(r.titles, ['Terminal 1 needs you']);
  });

  testWidgets('toggles and project mutes apply to banners and posts alike', (t) async {
    var prefs = const AlertPrefs(needsYou: false);
    final r = Rig(prefs: (_) => prefs);
    await r.connect(t, ['c1']);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'done'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.titles, ['Terminal 2 finished'], reason: 'Needs you is off, Finished on');
    await r.advance(t, const Duration(seconds: 5));
    expect(r.center.banners, isEmpty);
    prefs = AlertPrefs(projectMuted: (root) => root == '/Users/me/proj/main');
    r.link('c1').sessions([row('t1', 'working'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'done'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.center.banners, isEmpty);
  });

  testWidgets('foreground ↔ background switches where alerts go', (t) async {
    final r = Rig();
    await r.connect(t, ['c1']);
    r.center.setForeground(false);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.poster.posts, hasLength(1));
    expect(r.center.banners, isEmpty);
    r.center.setForeground(true);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'blocked'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.poster.posts, hasLength(1));
    expect(r.titles, ['Terminal 2 needs you']);
  });

  testWidgets('W6V-2: an alert while inactive (leaving after Home) is a banner, then posted when the app goes to the background', (t) async {
    final r = Rig();
    await r.connect(t, ['c1']);
    r.center.setActive(false); // Home pressed: Android still STOPPING
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.titles, ['Terminal 1 needs you']);
    expect(r.poster.posts, isEmpty);
    r.center.setForeground(false); // hidden / paused
    await settle(t);
    expect(r.poster.posts.single.key, 'c1/t1');
    expect(r.poster.posts.single.title, 'Needs you — main · Name-c1');
    expect(r.center.banners, isEmpty, reason: 'the notification replaces the toast (no toast on resume)');
    // Still withdrawn by key when the session runs again.
    r.link('c1').sessions([row('t1', 'working'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    expect(r.poster.cancels, ['c1/t1']);
  });

  testWidgets('W6V-2: back to active first = seen (no post); closed or withdrawn while inactive = not posted', (t) async {
    final r = Rig();
    await r.connect(t, ['c1']);
    // A system sheet over the app, then back: the banner was seen.
    r.center.setActive(false);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'working'), row('u1', 'working', chat: true)]);
    await settle(t);
    r.center.setActive(true);
    r.center.setActive(false);
    r.center.setForeground(false);
    await settle(t);
    expect(r.poster.posts, isEmpty);
    expect(r.titles, ['Terminal 1 needs you']);

    r.center.setForeground(true);
    r.center.setActive(true);
    r.center.dismiss('c1/t1');
    r.center.setActive(false);
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'blocked'), row('u1', 'blocked', chat: true)]);
    await settle(t);
    expect(r.titles, hasLength(2));
    expect(r.titles, contains('Terminal 2 needs you'));
    r.center.dismiss('c1/t2');
    r.link('c1').sessions([row('t1', 'blocked'), row('t2', 'blocked'), row('u1', 'working', chat: true)]);
    await settle(t);
    r.center.setForeground(false);
    await settle(t);
    expect(r.poster.posts, isEmpty, reason: 't2 closed by hand, u1 withdrawn');
  });

  testWidgets('W6V-2: a chat posted while its request is still read is re-posted with Allow / Deny', (t) async {
    Completer<PendingRequest?>? pending;
    final r = Rig(
      peek: (a) {
        pending = Completer<PendingRequest?>();
        return pending!.future;
      },
    );
    await r.connect(t, ['c1']);
    r.center.setActive(false);
    r.link('c1').sessions([row('t1', 'working'), row('t2', 'working'), row('u1', 'blocked', chat: true)]);
    await settle(t);
    expect(r.center.banners, hasLength(1));
    r.center.setForeground(false);
    await settle(t);
    expect(r.poster.posts.single.req, '');
    pending!.complete(PendingRequest.fromJson({'r': 'q9', 'n': 'Bash', 'cmd': 'cargo test'}));
    await settle(t);
    expect(r.poster.posts, hasLength(2));
    expect(r.poster.posts.last.key, 'c1/u1');
    expect(r.poster.posts.last.req, 'q9');
    expect(r.poster.posts.last.text, 'Bash: cargo test');
  });

  testWidgets('at most maxBanners kept (oldest dropped)', (t) async {
    final r = Rig();
    await r.connect(t, ['c1'], rows: {
      'c1': [for (var i = 0; i < 25; i++) row('t$i', 'working')],
    });
    r.link('c1').sessions([for (var i = 0; i < 25; i++) row('t$i', 'blocked')]);
    await settle(t);
    expect(r.center.banners, hasLength(20));
    expect(r.center.banners.first.alert.session, 't24');
  });
}

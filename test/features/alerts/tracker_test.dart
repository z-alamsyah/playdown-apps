// NOTIF-1: the Dart AlertTracker mirrors TR/alerts.rs and its tests, plus the
// Flutter additions (withdraw, per-session mutes, display name).
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/alerts/alerts.dart';

Map<String, Object?> ev(List<(String, String, String)> items) => {
  'ev': 'sessions',
  'sessions': [
    for (final (i, st, ws) in items) {'id': i, 'label': 'L$i', 'status': st, 'ws': ws},
  ],
};

DateTime t(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000);

AlertTracker tracker() => AlertTracker(computer: 'c1');

void main() {
  const p = AlertPrefs();

  group('alerts.rs tests', () {
    test('first_snapshot_is_baseline', () {
      final tr = tracker();
      expect(tr.sessions(ev([('a', 'blocked', 'main')]), t(100), p).alerts, isEmpty);
      // still blocked: not a transition
      expect(tr.sessions(ev([('a', 'blocked', 'main')]), t(200), p).alerts, isEmpty);
    });

    test('working_to_blocked_and_done_alert', () {
      final tr = tracker();
      tr.sessions(ev([('a', 'working', 'main'), ('b', 'working', 'main')]), t(100), p);
      final r = tr.sessions(ev([('a', 'blocked', 'main'), ('b', 'done', 'main')]), t(101), p).alerts;
      expect(r, hasLength(2));
      expect(r[0].kind, AlertKind.needsYou);
      expect(r[1].kind, AlertKind.finished);
      expect(r[0].name, 'La');
      expect(r[0].computer, 'c1');
    });

    test('idle_to_done_is_not_finished_work', () {
      final tr = tracker();
      tr.sessions(ev([('a', 'idle', 'main')]), t(100), p);
      expect(tr.sessions(ev([('a', 'done', 'main')]), t(101), p).alerts, isEmpty);
    });

    test('new_session_that_starts_blocked_alerts', () {
      final tr = tracker();
      tr.sessions(ev([]), t(100), p);
      expect(tr.sessions(ev([('a', 'blocked', 'main')]), t(101), p).alerts, hasLength(1));
    });

    test('cooldown_stops_flapping', () {
      final tr = tracker();
      tr.sessions(ev([('a', 'working', 'main')]), t(100), p);
      expect(tr.sessions(ev([('a', 'blocked', 'main')]), t(101), p).alerts, hasLength(1));
      tr.sessions(ev([('a', 'working', 'main')]), t(105), p);
      expect(tr.sessions(ev([('a', 'blocked', 'main')]), t(110), p).alerts, isEmpty, reason: 'within 30 s');
      tr.sessions(ev([('a', 'working', 'main')]), t(150), p);
      expect(tr.sessions(ev([('a', 'blocked', 'main')]), t(160), p).alerts, hasLength(1));
    });

    test('prefs_and_mutes_apply', () {
      final tr = tracker();
      tr.workspaces({
        'workspaces': [
          {'ws': 'win-1', 'root': '/p/x', 'name': 'x'},
        ],
      });
      var muted = <String>[];
      AlertPrefs prefs({bool needsYou = true}) =>
          AlertPrefs(needsYou: needsYou, projectMuted: (root) => muted.contains(root));
      tr.sessions(ev([('a', 'working', 'win-1'), ('b', 'working', 'main')]), t(100), prefs());
      muted = ['/p/x'];
      final r = tr.sessions(ev([('a', 'blocked', 'win-1'), ('b', 'blocked', 'main')]), t(101), prefs()).alerts;
      expect(r, hasLength(1));
      expect(r[0].session, 'b');
      tr.sessions(ev([('b', 'working', 'main')]), t(200), prefs(needsYou: false));
      expect(tr.sessions(ev([('b', 'blocked', 'main')]), t(201), prefs(needsYou: false)).alerts, isEmpty);
    });

    test('project_name_comes_from_workspaces', () {
      final tr = tracker();
      tr.workspaces({
        'workspaces': [
          {'ws': 'win-1', 'root': '/p/x', 'name': 'x'},
        ],
      });
      tr.sessions(ev([('a', 'working', 'win-1')]), t(1), p);
      final r = tr.sessions(ev([('a', 'blocked', 'win-1')]), t(2), p).alerts;
      expect(r[0].project, 'x');
      expect(r[0].root, '/p/x');
    });
  });

  group('Flutter additions', () {
    test('Finished toggle off: no finished alert, needs you still', () {
      final tr = tracker();
      const off = AlertPrefs(finished: false);
      tr.sessions(ev([('a', 'working', 'main'), ('b', 'working', 'main')]), t(1), off);
      final r = tr.sessions(ev([('a', 'done', 'main'), ('b', 'blocked', 'main')]), t(2), off).alerts;
      expect([for (final a in r) (a.session, a.kind)], [('b', AlertKind.needsYou)]);
    });

    test('a muted session is skipped (row id), others alert', () {
      final tr = tracker();
      final prefs = AlertPrefs(sessionMuted: (id) => id == 'a');
      tr.sessions(ev([('a', 'working', 'main'), ('b', 'working', 'main')]), t(1), prefs);
      final r = tr.sessions(ev([('a', 'blocked', 'main'), ('b', 'blocked', 'main')]), t(2), prefs).alerts;
      expect([for (final a in r) a.session], ['b']);
    });

    test('an empty root is never a muted project', () {
      final tr = tracker();
      final prefs = AlertPrefs(projectMuted: (_) => true);
      tr.sessions(ev([('a', 'working', 'unlisted')]), t(1), prefs);
      expect(tr.sessions(ev([('a', 'blocked', 'unlisted')]), t(2), prefs).alerts, hasLength(1));
    });

    test('ws defaults to main; display name is custom || title || label || id; chat kind', () {
      final tr = tracker();
      tr.sessions({'sessions': []}, t(1), p);
      final r = tr.sessions({
        'sessions': [
          {'id': 'u1', 'label': 'Claude', 'title': 'Fix login', 'custom': '', 'status': 'blocked', 'kind': 'claude-ui'},
          {'id': 't2', 'label': 'zsh', 'custom': 'API tests', 'status': 'blocked', 'ws': 'win-2'},
          {'id': 't3', 'status': 'blocked', 'ws': ''},
        ],
      }, t(2), p).alerts;
      expect(r[0].name, 'Fix login');
      expect(r[0].ws, 'main');
      expect(r[0].chat, isTrue);
      expect(r[1].name, 'API tests');
      expect(r[1].chat, isFalse);
      expect(r[2].name, 't3');
      expect(r[2].ws, 'main');
      expect(r[0].notificationKey, 'c1/u1');
    });

    test('withdraw: leaving blocked takes the needs-you alert back', () {
      final tr = tracker();
      tr.sessions(ev([('a', 'working', 'main')]), t(1), p);
      final b1 = tr.sessions(ev([('a', 'blocked', 'main')]), t(2), p);
      expect(b1.alerts, hasLength(1));
      expect(b1.withdrawn, isEmpty);
      expect(tr.alerted, {'a'});
      final b2 = tr.sessions(ev([('a', 'working', 'main')]), t(3), p);
      expect(b2.withdrawn, ['a']);
      expect(tr.alerted, isEmpty);
      // Once only.
      expect(tr.sessions(ev([('a', 'idle', 'main')]), t(4), p).withdrawn, isEmpty);
    });

    test('withdraw: a closed (gone) session is taken back', () {
      final tr = tracker();
      tr.sessions(ev([('a', 'working', 'main')]), t(1), p);
      tr.sessions(ev([('a', 'blocked', 'main')]), t(2), p);
      expect(tr.sessions(ev([]), t(3), p).withdrawn, ['a']);
    });

    test('withdraw across a reconnect: the baseline takes back what was answered meanwhile', () {
      final tr = tracker();
      tr.sessions(ev([('a', 'working', 'main'), ('b', 'working', 'main')]), t(1), p);
      tr.sessions(ev([('a', 'blocked', 'main'), ('b', 'blocked', 'main')]), t(2), p);
      tr.reset();
      expect(tr.baselined, isFalse);
      final b = tr.sessions(ev([('a', 'idle', 'main'), ('b', 'blocked', 'main')]), t(50), p);
      expect(b.alerts, isEmpty, reason: 'baseline');
      expect(b.withdrawn, ['a']);
      expect(tr.alerted, {'b'});
    });

    test('reset: the next list is a baseline again (no alert for what waited meanwhile)', () {
      final tr = tracker();
      tr.sessions(ev([('a', 'working', 'main')]), t(1), p);
      tr.reset();
      expect(tr.sessions(ev([('a', 'blocked', 'main')]), t(2), p).alerts, isEmpty);
      tr.sessions(ev([('a', 'working', 'main')]), t(3), p);
      expect(tr.sessions(ev([('a', 'blocked', 'main')]), t(4), p).alerts, hasLength(1));
    });

    test('dropped: the next list alerts for what happened meanwhile', () {
      final tr = tracker();
      tr.dropped();
      expect(tr.sessions(ev([('a', 'blocked', 'main')]), t(1), p).alerts, isEmpty, reason: 'nothing known before');
      tr.sessions(ev([('a', 'blocked', 'main'), ('b', 'idle', 'main'), ('c', 'done', 'main'), ('d', 'working', 'main')]), t(2), p);
      tr.dropped();
      final b = tr.sessions(
        ev([('a', 'blocked', 'main'), ('b', 'done', 'main'), ('c', 'done', 'main'), ('d', 'blocked', 'main'), ('e', 'blocked', 'main'), ('f', 'done', 'main')]),
        t(3),
        p,
      );
      expect([for (final a in b.alerts) (a.session, a.kind)], [
        ('b', AlertKind.finished),
        ('d', AlertKind.needsYou),
        ('e', AlertKind.needsYou),
      ]);
      tr.dropped();
      expect(tr.sessions(ev([('b', 'blocked', 'main')]), t(90), p, catchUp: false).alerts, isEmpty);
    });

    test('was: finished, though the work was never listed (companion proto 12, off screen)', () {
      final tr = tracker();
      tr.sessions(ev([('a', 'idle', 'main'), ('b', 'idle', 'main')]), t(1), p);
      final list = ev([('a', 'done', 'main'), ('b', 'done', 'main')]);
      final b = tr.sessions({...list, 'was': {'a': 'working'}}, t(2), p);
      expect([for (final a in b.alerts) (a.session, a.kind)], [('a', AlertKind.finished)]);
    });

    test('another request of a session that still waits alerts again', () {
      Map<String, Object?> asks(String st, [String? r]) => {
        'sessions': [
          {'id': 'a', 'status': st, 'ws': 'main', if (r != null) 'pv': {'r': r, 'n': 'Bash'}},
        ],
      };
      final tr = tracker();
      tr.sessions(asks('working'), t(1), p);
      expect(tr.sessions(asks('blocked', 'p1'), t(2), p).alerts.single.again, isFalse);
      expect(tr.sessions(asks('blocked', 'p1'), t(3), p).alerts, isEmpty, reason: 'the same one');
      // Within the cooldown, and with nothing taken back in between.
      final b = tr.sessions(asks('blocked', 'p2'), t(4), p);
      expect(b.alerts.single.again, isTrue);
      expect(b.withdrawn, isEmpty);
      expect(tr.sessions(asks('blocked', 'p2'), t(5), p).alerts, isEmpty);
      // Answered, and soon after it asks for something else.
      tr.sessions(asks('working'), t(6), p);
      expect(tr.sessions(asks('blocked', 'p3'), t(7), p).alerts.single.again, isFalse);
      tr.sessions(asks('working'), t(8), p);
      expect(tr.sessions(asks('blocked', 'p3'), t(9), p).alerts, isEmpty, reason: 'the cooldown holds for the same request');
      // Not said at first: no second alert once it is.
      tr.sessions(asks('working'), t(60), p);
      expect(tr.sessions(asks('blocked'), t(61), p).alerts, hasLength(1));
      expect(tr.sessions(asks('blocked', 'p4'), t(62), p).alerts, isEmpty);
      // The first was answered while the connection was lost.
      tr.dropped();
      expect(tr.sessions(asks('blocked', 'p5'), t(63), p).alerts, hasLength(1));
    });

    test('a dropped alert (closed by hand) is not withdrawn', () {
      final tr = tracker();
      tr.sessions(ev([('a', 'working', 'main')]), t(1), p);
      tr.sessions(ev([('a', 'blocked', 'main')]), t(2), p);
      tr.dropAlerted('a');
      expect(tr.sessions(ev([('a', 'working', 'main')]), t(3), p).withdrawn, isEmpty);
    });

    test('a suppressed needs-you (muted) is not alerted, so not withdrawn', () {
      final tr = tracker();
      final prefs = AlertPrefs(sessionMuted: (_) => true);
      tr.sessions(ev([('a', 'working', 'main')]), t(1), prefs);
      tr.sessions(ev([('a', 'blocked', 'main')]), t(2), prefs);
      expect(tr.sessions(ev([('a', 'working', 'main')]), t(3), prefs).withdrawn, isEmpty);
    });

    test('duplicate ids and rows without an id are ignored; non-list events are no-ops', () {
      final tr = tracker();
      tr.sessions(ev([('a', 'working', 'main')]), t(1), p);
      final r = tr.sessions({
        'sessions': [
          {'id': 'a', 'status': 'blocked'},
          {'id': 'a', 'status': 'blocked'},
          {'status': 'blocked'},
          'junk',
        ],
      }, t(2), p);
      expect(r.alerts, hasLength(1));
      expect(tr.sessions({'ev': 'sessions'}, t(3), p).isEmpty, isTrue);
      expect(tr.statusOf('a'), 'blocked');
    });
  });
}

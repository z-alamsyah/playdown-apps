// NOTIF-3 words (TR/monitor.rs compose tests), tap locations, on-screen
// location parsing, banner texts.
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/alerts/alerts.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart';

Alert alert(AlertKind kind) => Alert(
  kind: kind,
  computer: 'c1',
  session: 's1',
  name: 'refactor',
  chat: true,
  ws: 'main',
  project: 'api',
  root: '/p/api',
);

PendingRequest req(Map<String, Object?> j) => PendingRequest.fromJson(j)!;

void main() {
  group('monitor.rs compose tests', () {
    test('lock_screen_is_private_by_default', () {
      final p = composePost(computerName: 'Home Mac', a: alert(AlertKind.needsYou), lockVisible: false, canAct: false);
      expect(p.lockVisible, isFalse);
      expect(p.publicText, 'A session needs you');
      expect(p.publicTitle.contains('api'), isFalse, reason: 'project name must not leak to the lock screen');
      expect(p.title, 'Needs you — api · Home Mac');
      expect(p.req, '');
      expect(p.key, 'c1/s1');
    });

    test('question_text_and_buttons_only_for_full_access', () {
      final r = req({'r': 'q7', 'n': 'Bash', 'cmd': 'rm -rf build'});
      final p = composePost(computerName: 'Mac', a: alert(AlertKind.needsYou), req: r, lockVisible: false, canAct: true);
      expect(p.text, 'Bash: rm -rf build');
      expect(p.req, 'q7');
      final v = composePost(computerName: 'Mac', a: alert(AlertKind.needsYou), req: r, lockVisible: false, canAct: false);
      expect(v.req, '', reason: 'a view-only device gets no buttons');
    });

    test('questions_and_plans_have_no_buttons', () {
      expect(simpleRequest(req({'r': 'q1', 'n': 'AskUserQuestion', 'q': [{'q': 'Ship?'}]})), isNull);
      expect(simpleRequest(req({'r': 'q1', 'n': 'ExitPlanMode', 'plan': 'x'})), isNull);
      expect(simpleRequest(req({'r': '', 'n': 'Bash'})), isNull);
      expect(simpleRequest(PendingRequest.firstOf(const [])), isNull);
      expect(simpleRequest(req({'r': 'q1', 'n': 'Bash'})), isNotNull);
    });

    test('long_commands_are_cut', () {
      final r = req({'r': 'q7', 'n': 'Bash', 'cmd': 'x' * 500});
      final p = composePost(computerName: 'Mac', a: alert(AlertKind.needsYou), req: r, lockVisible: false, canAct: true);
      expect(p.text.runes.length, lessThan(140));
    });

    test('finished_says_the_session_name', () {
      final p = composePost(computerName: 'Mac', a: alert(AlertKind.finished), lockVisible: false, canAct: false);
      expect(p.title, 'Finished — api · Mac');
      expect(p.text, 'refactor');
      expect(p.publicText, 'A session finished');
      expect(p.kind, AlertKind.finished);
    });
  });

  group('Flutter additions', () {
    test('no project: the computer alone; lock screen details on', () {
      const a = Alert(kind: AlertKind.needsYou, computer: 'c2', session: 't1', name: 'Terminal 1', chat: false);
      final p = composePost(computerName: 'A', a: a, lockVisible: true, canAct: true);
      expect(p.title, 'Needs you — A');
      expect(p.text, 'Terminal 1');
      expect(p.lockVisible, isTrue);
      expect(p.req, '', reason: 'no request, no buttons');
    });

    test('a question says what it asks (no buttons); a plan says the plan card', () {
      final q = composePost(
        computerName: 'Mac',
        a: alert(AlertKind.needsYou),
        req: req({'r': 'q1', 'n': 'AskUserQuestion', 'q': {'q': 'Ship 1.0.1 to the store?'}}),
        lockVisible: false,
        canAct: true,
      );
      expect(q.text, 'Asks: "Ship 1.0.1 to the store?"');
      expect(q.req, '');
      final plan = composePost(
        computerName: 'Mac',
        a: alert(AlertKind.needsYou),
        req: req({'r': 'q2', 'n': 'ExitPlanMode', 'plan': true}),
        lockVisible: false,
        canAct: true,
      );
      expect(plan.text, "Ready to code? Claude's plan");
      expect(plan.req, '');
    });

    test('request detail falls back to d, then v; a name alone; no name = session name', () {
      String text(Map<String, Object?> j) =>
          composePost(computerName: 'M', a: alert(AlertKind.needsYou), req: req(j), lockVisible: false, canAct: true).text;
      expect(text({'r': 'r', 'n': 'Edit', 'd': 'src/a.ts'}), 'Edit: src/a.ts');
      expect(text({'r': 'r', 'n': 'Edit', 'v': 'Write'}), 'Edit: Write');
      expect(text({'r': 'r', 'n': 'WebFetch'}), 'WebFetch');
      expect(text({'r': 'r', 'v': 'Run'}), 'refactor');
    });

    test('channel arguments carry every field', () {
      final p = composePost(
        computerName: 'Mac',
        a: alert(AlertKind.needsYou),
        req: req({'r': 'q7', 'n': 'Bash', 'cmd': 'ls'}),
        lockVisible: false,
        canAct: true,
      );
      expect(p.toArgs(), {
        'key': 'c1/s1',
        'kind': 'needsYou',
        'title': 'Needs you — api · Mac',
        'text': 'Bash: ls',
        'publicTitle': 'Playdown',
        'publicText': 'A session needs you',
        'lockVisible': false,
        'computer': 'c1',
        'ws': 'main',
        'session': 's1',
        'root': '/p/api',
        'req': 'q7',
      });
    });

    test('tap locations: phone P4, tablet folder with the session tab, tablet without a folder', () {
      expect(alertLocation(computer: 'c 1', session: 't1', root: '/p/x', tablet: false), '/session/c%201/t1');
      expect(alertLocation(computer: 'c1', session: 't1', root: '/p/x', tablet: true), '/t/folder/c1/%2Fp%2Fx?session=t1');
      expect(alertLocation(computer: 'c1', session: 't1', tablet: true), '/session/c1/t1');
    });
  });

  group('on screen', () {
    test('session at a location', () {
      expect(sessionAtLocation('/session/c1/t1'), const SessionKey('c1', 't1'));
      expect(sessionAtLocation('/session/c%201/u%2F1'), const SessionKey('c 1', 'u/1'));
      expect(sessionAtLocation('/session/c1/t1/meters'), isNull);
      expect(sessionAtLocation('/t/folder/c1/%2Fp%2Fx?session=t1'), const SessionKey('c1', 't1'));
      expect(sessionAtLocation('/t/folder/c1/%2Fp%2Fx'), isNull);
      expect(sessionAtLocation('/'), isNull);
      expect(sessionAtLocation('/computers/c1'), isNull);
    });

    test('union of location and reports; background = nothing', () {
      final o = OnScreenSessions();
      expect(o.setLocation('/session/c1/t1'), isTrue);
      expect(o.report('pane', {const SessionKey('c1', 'u2')}), isTrue);
      expect(o.current, {const SessionKey('c1', 't1'), const SessionKey('c1', 'u2')});
      expect(o.setLocation('/session/c1/t1'), isFalse);
      expect(o.setForeground(false), isTrue);
      expect(o.current, isEmpty);
      o.setForeground(true);
      expect(o.clear('pane'), isTrue);
      expect(o.current, {const SessionKey('c1', 't1')});
    });
  });

  group('banner model', () {
    test('titles, where, preview only for needs you, timer only for finished', () {
      final now = DateTime(2026, 12, 25, 14, 3);
      final n = InAppAlert(alert: alert(AlertKind.needsYou), computerName: 'MacBook Kerja', at: now, preview: 'Allow Bash: `pnpm test`?');
      expect(n.title, 'refactor needs you');
      expect(n.where, 'MacBook Kerja · api');
      final nn = n.toNotification();
      expect(nn.status, SessionStatus.needsYou);
      expect(nn.kind, SessionKind.agent);
      expect(nn.preview, 'Allow Bash: `pnpm test`?');
      expect(nn.timerProgress, isNull);
      expect(n.remainingAt(now), isNull);

      final f = InAppAlert(
        alert: alert(AlertKind.finished),
        computerName: 'Mac',
        at: now,
        preview: 'ignored',
        expiresAt: now.add(const Duration(seconds: 4)),
      );
      expect(f.title, 'refactor finished');
      expect(f.remainingAt(now.add(const Duration(seconds: 1))), closeTo(0.75, 1e-9));
      expect(f.remainingAt(now.add(const Duration(seconds: 9))), 0);
      final fn = f.toNotification(timerProgress: 0.5);
      expect(fn.status, SessionStatus.finished);
      expect(fn.preview, isNull);
      expect(fn.timerProgress, 0.5);
      expect(AlertTexts.more(1, 'Release notes finished'), '+1 more · Release notes finished');
    });
  });
}

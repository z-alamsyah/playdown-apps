import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/features/sessions/data/format.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart';

void main() {
  group('homeRewrite', () {
    test('uses hello.home when known', () {
      expect(homeRewrite('/srv/me/work/web-app', home: '/srv/me'), '~/work/web-app');
      expect(homeRewrite('/srv/me', home: '/srv/me/'), '~');
      expect(homeRewrite('/srv/meow/x', home: '/srv/me'), '/srv/meow/x');
    });
    test('falls back to macOS, Linux and Windows homes', () {
      expect(homeRewrite('/Users/zico/oss/playdown'), '~/oss/playdown');
      expect(homeRewrite('/home/zico/dotfiles'), '~/dotfiles');
      expect(homeRewrite('/Users/zico'), '~');
      expect(homeRewrite(r'C:\Users\zico\src\app'), r'~\src\app');
      expect(homeRewrite('/opt/work'), '/opt/work');
      expect(homeRewrite('/Users/zico/x', home: '/'), '~/x');
    });
  });

  test('sameRoot ignores trailing separators', () {
    expect(sameRoot('/p/api/', '/p/api'), isTrue);
    expect(sameRoot('/p/api', '/p/apix'), isFalse);
    expect(sameRoot(r'C:\Src\App', 'c:/src/app'), isTrue);
    expect(normalizeRoot('/'), '/');
  });

  test('cleanSessionName: one line, collapsed, at most 80 characters', () {
    expect(cleanSessionName('  build\n\tlogs  '), 'build logs');
    expect(cleanSessionName(''), '');
    expect(cleanSessionName('a' * 100).length, 80);
    expect(cleanSessionName('${'é' * 79}xyz').runes.length, 80);
  });

  test('relative age and elapsed time', () {
    final t0 = DateTime(2026, 12, 24, 14);
    expect(relativeAge(t0, t0.add(const Duration(seconds: 59))), 'now');
    expect(relativeAge(t0, t0.add(const Duration(minutes: 2))), '2m');
    expect(relativeAge(t0, t0.add(const Duration(hours: 3, minutes: 59))), '3h');
    expect(relativeAge(t0, t0.add(const Duration(days: 4))), '4d');
    expect(formatElapsed(const Duration(seconds: 45)), '45s');
    expect(formatElapsed(const Duration(minutes: 12)), '12m');
    expect(formatElapsed(const Duration(hours: 1, minutes: 2)), '1h 2m');
    expect(formatElapsed(const Duration(hours: 2)), '2h');
  });

  group('history times (mockup: Thu Dec 24 2026, 14:02)', () {
    final now = DateTime(2026, 12, 24, 14, 2);
    test('groups follow the calendar week from Sunday', () {
      expect(historyGroupOf(DateTime(2026, 12, 24, 9), now), HistoryGroup.today);
      expect(historyGroupOf(DateTime(2026, 12, 23, 21, 40), now), HistoryGroup.yesterday);
      expect(historyGroupOf(DateTime(2026, 12, 21, 10), now), HistoryGroup.thisWeek); // Mon
      expect(historyGroupOf(DateTime(2026, 12, 20, 10), now), HistoryGroup.thisWeek); // Sun
      expect(historyGroupOf(DateTime(2026, 12, 19, 10), now), HistoryGroup.earlier);
      expect(historyGroupOf(DateTime(2027, 1, 1, 10), DateTime(2027, 1, 2, 9)), HistoryGroup.yesterday);
    });
    test('row times read as in the design', () {
      expect(historyWhen(DateTime(2026, 12, 23, 21, 40), now), 'Yesterday 21:40');
      expect(historyWhen(DateTime(2026, 12, 21, 10), now), 'Mon');
      expect(historyWhen(DateTime(2026, 12, 19, 10), now), 'Dec 19');
      expect(historyWhen(DateTime(2026, 12, 24, 9, 5), now), 'Today 09:05');
      expect(historyWhen(DateTime(2025, 12, 19, 10), now), 'Dec 19, 2025');
      expect(historyWhenInGroup(DateTime(2026, 12, 23, 21, 40), now), '21:40');
      expect(historyWhenInGroup(DateTime(2026, 12, 20, 10), now), 'Sun');
      expect(messageCount(1), '1 message');
      expect(messageCount(142), '142 messages');
    });
  });

  group('rows', () {
    test('status mapping: blocked / working / idle, done and unknown are Idle', () {
      expect(statusOfRaw('blocked'), SessionStatus.needsYou);
      expect(statusOfRaw('working'), SessionStatus.working);
      expect(statusOfRaw('idle'), SessionStatus.idle);
      expect(statusOfRaw('done'), SessionStatus.idle);
      expect(statusOfRaw('?'), SessionStatus.idle);
    });

    test('display name: custom || title || label || id', () {
      LiveSession s({String label = '', String? title, String? custom}) => LiveSession(
        key: const SessionKey('c', 't1'),
        label: label,
        title: title,
        custom: custom,
        rawStatus: 'idle',
        chat: false,
        ws: 'main',
        computerName: 'A',
      );
      expect(s(label: 'Terminal 1').name, 'Terminal 1');
      expect(s(label: 'Terminal 1', title: 'vim').name, 'vim');
      expect(s(label: 'Terminal 1', title: 'vim', custom: 'build').name, 'build');
      expect(s().name, 't1');
      expect(s().where, 'A');
    });

    test('pending previews match the design text', () {
      final bash = PendingRequest.fromJson({'r': 'p1', 'n': 'Bash', 'v': 'Run', 'd': 'pnpm test', 'cmd': 'pnpm test'})!;
      expect(bash.preview, Mock.projectModuleRevamp.preview);
      expect(bash.simple, isTrue);
      final ask = PendingRequest.fromJson({
        'r': 'p2',
        'q': [
          {'q': 'Ship 1.0.1 to the store?', 'h': 'Release', 'm': false, 'o': [{'l': 'Yes', 'd': 'now'}]},
        ],
      })!;
      expect(ask.preview, Mock.releaseNotes.preview);
      expect(ask.simple, isFalse);
      expect(ask.questions.single.options.single.label, 'Yes');
      // S-D1 pv: q is the first question only, plan a flag.
      final pvAsk = PendingRequest.fromJson({'r': 'p3', 'q': {'q': 'Which one?'}})!;
      expect(pvAsk.questions.single.question, 'Which one?');
      final plan = PendingRequest.fromJson({'r': 'p4', 'plan': true})!;
      expect(plan.plan, isTrue);
      expect(plan.simple, isFalse);
      expect(PendingRequest.fromJson({'r': 'p5', 'plan': '# steps'})!.planText, '# steps');
      expect(PendingRequest.fromJson({'n': 'Edit', 'd': 'src/a.ts'})!.simple, isFalse); // no r
      expect(PendingRequest.fromJson({'r': 'x', 'n': 'WebFetch'})!.preview, 'Allow WebFetch?');
      expect(PendingRequest.firstOf(const []), isNull);
    });

    test('workflow progress line and bar', () {
      final wf = WorkflowProgress.fromJson({'nm': 'dg-wave', 'cur': 3, 'of': 7, 'el': 3720000})!;
      expect(wf.preview, Mock.wave2Build.preview);
      expect(wf.fraction, closeTo(0.43, 0.005));
      expect(WorkflowProgress.fromJson({'nm': 'x', 'cur': 1, 'of': 0, 'el': 0})!.fraction, isNull);
    });

    test('preview: the request when blocked, else the workflow (muted)', () {
      final s = LiveSession(
        key: const SessionKey('c', 'c1'),
        label: 'Claude',
        rawStatus: 'working',
        chat: true,
        ws: 'main',
        computerName: 'A',
        workflow: WorkflowProgress.fromJson({'nm': 'w', 'cur': 1, 'of': 2, 'el': 0}),
        pending: const PendingRequest(req: 'p', name: 'Bash', cmd: 'ls'),
      );
      expect(s.preview, 'Workflow w · phase 1 of 2');
      expect(s.previewMuted, isTrue);
      expect(s.progress, 0.5);
      expect(s.quickAnswer, isFalse);
      final b = LiveSession(
        key: s.key,
        label: 'Claude',
        rawStatus: 'blocked',
        chat: true,
        ws: 'main',
        computerName: 'A',
        pending: s.pending,
      );
      expect(b.preview, 'Allow Bash: `ls`?');
      expect(b.previewMuted, isFalse);
      expect(b.quickAnswer, isTrue);
      expect(b.toSession().badge, 'UI');
      expect(b.toSession().kind, SessionKind.agent);
    });
  });
}

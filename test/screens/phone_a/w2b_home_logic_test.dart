// Unit tests of the W2-B phone home logic: preview / time / history formats,
// the filter (matching, sections, JSON, persistence), the default "Where",
// the folder helpers and the mock data the goldens draw.
//
// Owner: W2-B (phone home + new session).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_filter.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_mock.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_models.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_port.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_texts.dart';
import 'package:playdown_mobile/screens/phone_a/widgets/another_folder.dart';

import 'w2b_support.dart';

void main() {
  group('preview', () {
    test('a simple request reads like the mockup', () {
      expect(pendingPreview(const PendingAsk(req: 'p1', tool: 'Bash', cmd: 'pnpm test')), 'Allow Bash: `pnpm test`?');
    });

    test('the tool name wins over the verb (design, Tauri compose); detail when there is no command', () {
      expect(pendingPreview(const PendingAsk(req: 'p', tool: 'Bash', verb: 'Run', cmd: 'cargo test')),
          'Allow Bash: `cargo test`?');
      expect(pendingPreview(const PendingAsk(req: 'p', tool: 'Edit', verb: 'Edit file', detail: 'src/a.ts')),
          'Allow Edit: `src/a.ts`?');
      expect(pendingPreview(const PendingAsk(req: 'p', verb: 'Edit file', detail: 'src/a.ts')),
          'Allow Edit file: `src/a.ts`?');
      expect(pendingPreview(const PendingAsk(req: 'p', tool: 'WebFetch')), 'Allow WebFetch?');
    });

    test('backticks and new lines are kept out of the code span', () {
      expect(pendingPreview(const PendingAsk(req: 'p', tool: 'Bash', cmd: 'echo `id`\nls')), "Allow Bash: `echo 'id' ls`?");
    });

    test('long commands are cut at 120 characters', () {
      final p = pendingPreview(PendingAsk(req: 'p', tool: 'Bash', cmd: 'x' * 300))!;
      expect(p.length, lessThan(140));
      expect(p, contains('…'));
    });

    test('questions and plans', () {
      expect(pendingPreview(const PendingAsk(req: 'q', question: 'Ship 1.0.1 to the store?')),
          'Asks: "Ship 1.0.1 to the store?"');
      expect(pendingPreview(const PendingAsk(req: 'q', plan: true)), 'Asks: "Ready to code?"');
      expect(pendingPreview(null), isNull);
    });

    test('only a plain request is simple (TR/monitor.rs simple_request)', () {
      expect(const PendingAsk(req: 'p1', tool: 'Bash').simple, isTrue);
      expect(const PendingAsk(req: '', tool: 'Bash').simple, isFalse);
      expect(const PendingAsk(req: 'q', question: 'x').simple, isFalse);
      expect(const PendingAsk(req: 'q', plan: true).simple, isFalse);
    });

    test('PendingAsk.fromJson reads pending[] and S-D1 pv', () {
      final a = PendingAsk.fromJson({'r': 'p1', 'n': 'Bash', 'cmd': 'pnpm test', 'always': 'npm *'})!;
      expect((a.req, a.tool, a.cmd, a.simple), ('p1', 'Bash', 'pnpm test', true));
      final q = PendingAsk.fromJson({
        'r': 'p2',
        'q': [
          {'q': 'Which one?', 'h': 'Pick', 'm': false, 'o': []},
        ],
      })!;
      expect((q.question, q.simple), ('Which one?', false));
      expect(PendingAsk.fromJson({'r': 'p3', 'plan': '# plan'})!.plan, isTrue);
      expect(PendingAsk.fromJson({'r': 'p4', 'plan': null})!.plan, isFalse);
      expect(PendingAsk.fromJson('x'), isNull);
    });

    test('workflow line and progress', () {
      const w = WorkflowProgress(name: 'dg-wave', current: 3, total: 7, elapsed: Duration(minutes: 62));
      expect(workflowPreview(w), 'Workflow dg-wave · phase 3 of 7 · 1h 2m');
      expect(w.fraction, closeTo(3 / 7, 1e-9));
      expect(workflowPreview(const WorkflowProgress(name: 'x')), 'Workflow x');
      final j = WorkflowProgress.fromJson({'nm': 'dg', 'cur': 1, 'of': 4, 'el': 90000})!;
      expect((j.name, j.current, j.total, j.elapsed), ('dg', 1, 4, const Duration(seconds: 90)));
    });

    test('a card shows mock text first, then pending, then workflow', () {
      const s = HomeSession(
        computerId: 'a',
        id: 'c',
        title: 'C',
        kind: SessionKind.agent,
        status: SessionStatus.working,
        workflow: WorkflowProgress(name: 'w', current: 1, total: 2),
      );
      expect(sessionPreview(s), 'Workflow w · phase 1 of 2');
      expect(sessionPreviewMuted(s), isTrue);
      expect(sessionProgress(s), 0.5);
    });
  });

  group('time', () {
    final now = DateTime(2026, 12, 25, 14, 2);
    test('relative card time', () {
      expect(relativeTime(now.subtract(const Duration(seconds: 20)), now), 'now');
      expect(relativeTime(now.subtract(const Duration(minutes: 2)), now), '2m');
      expect(relativeTime(now.subtract(const Duration(hours: 3)), now), '3h');
      expect(relativeTime(now.subtract(const Duration(days: 2)), now), '2d');
    });

    test('history groups and lines', () {
      final yesterday = DateTime(2026, 12, 24, 21, 40);
      final monday = DateTime(2026, 12, 21, 10, 0); // Mon
      final old = DateTime(2026, 12, 12, 9, 0);
      final lastYear = DateTime(2025, 12, 12, 9, 0);
      expect(historyGroup(DateTime(2026, 12, 25, 9), now), 'Today');
      expect(historyGroup(yesterday, now), 'Yesterday');
      expect(historyGroup(monday, now), 'This week');
      expect(historyGroup(old, now), 'Earlier');
      expect(historyGroup(null, now), 'Earlier');

      expect(historyWhen(DateTime(2026, 12, 25, 13, 20), now), 'Today 13:20');
      expect(historyWhen(yesterday, now), 'Yesterday 21:40');
      expect(historyWhen(monday, now), 'Mon');
      expect(historyWhen(DateTime(2026, 12, 19, 8), now), 'Dec 19');
      expect(historyWhen(lastYear, now), 'Dec 12 2025');

      final e = hist('a', 'Project module revamp', m: yesterday, c: 142, br: 'feat/projects', f: 'bikin modul project baru');
      expect(historyLine(e, now), 'Yesterday 21:40 · 142 messages');
      expect(historyDetail(e, now), '21:40 · 142 messages · feat/projects');
      expect(historyQuote(e), '"bikin modul project baru"');

      // Without S-D3: no count, no branch, the last prompt quoted.
      final bare = hist('b', '', m: monday, p: 'page 2 kosong');
      expect(historyLine(bare, now), 'Mon');
      expect(historyDetail(bare, now), 'Mon');
      expect(historyQuote(bare), '"page 2 kosong"');
      expect(historyTitle(bare), '(untitled)');
      expect(messageCount(1), '1 message');
    });

    test('HistoryEntry.fromJson reads ui_history rows (m in seconds)', () {
      final e = HistoryEntry.fromJson({'id': 's1', 't': 'T', 'p': 'last', 'm': 1766674800, 'sz': 10, 'rid': 'c1', 'c': 4, 'br': 'main', 'f': 'first'})!;
      expect((e.id, e.title, e.lastPrompt, e.firstPrompt, e.count, e.branch, e.openId), ('s1', 'T', 'last', 'first', 4, 'main', 'c1'));
      expect(e.modified, DateTime.fromMillisecondsSinceEpoch(1766674800 * 1000));
      expect(HistoryEntry.fromJson({'id': 's2', 'rid': null})!.open, isFalse);
      expect(HistoryEntry.fromJson({'t': 'no id'}), isNull);
    });

    test('client search over title and prompts', () {
      final e = hist('a', 'Set up Playwright', p: 'pasang playwright');
      expect(historyMatches(e, 'PLAYWRIGHT'), isTrue);
      expect(historyMatches(e, 'pasang'), isTrue);
      expect(historyMatches(e, 'zzz'), isFalse);
      expect(historyMatches(e, ''), isTrue);
    });
  });

  group('paths', () {
    test('home-relative display path', () {
      expect(shortHomePath('/Users/me/work/web-app'), '~/work/web-app');
      expect(shortHomePath('/home/me'), '~');
      expect(shortHomePath('/srv/x'), '/srv/x');
      expect(shortHomePath('/data/u/x', home: '/data/u'), '~/x');
      expect(shortHomePath('/data/u', home: '/data/u/'), '~');
      expect(folderNameOf('/Users/me/work/web-app/'), 'web-app');
      expect(const HomeFolder(computerId: 'a', root: '/Users/me/x', name: 'x').path, '~/x');
    });

    test('typed folders and parents', () {
      expect(absoluteFolder('/Users/me/x/'), '/Users/me/x');
      expect(absoluteFolder('  /srv  '), '/srv');
      expect(absoluteFolder('/'), '/');
      expect(absoluteFolder('~/x', home: '/Users/me'), '/Users/me/x');
      expect(absoluteFolder('~', home: '/Users/me/'), '/Users/me');
      expect(absoluteFolder('~/x'), isNull);
      expect(absoluteFolder('relative/x'), isNull);
      expect(absoluteFolder(''), isNull);
      expect(absoluteFolder(r'C:\Users\me'), r'C:\Users\me');
      expect(parentPath('/Users/me/x'), '/Users/me');
      expect(parentPath('/Users'), '/');
      expect(parentPath('/'), '/');
    });

    test('FolderRef JSON', () {
      const f = FolderRef('a', '/x');
      expect(FolderRef.fromJson(f.toJson()), f);
      expect(FolderRef.fromJson(['a']), isNull);
    });
  });

  group('filter', () {
    final data = twoComputers();
    HomeSession s(String id) => data.sessions.firstWhere((x) => x.id == id);

    test('nothing picked shows everything; a computer or a folder picks rows', () {
      expect(data.sessions.every(HomeFilter.live.matches), isTrue);
      final studio = HomeFilter.live.toggleComputer(studioId);
      expect([for (final x in data.sessions) if (studio.matches(x)) x.id], ['c3', 't9']);
      final win1 = HomeFilter.live.toggleFolder(const FolderRef(officeId, '/Users/me/proj/win-1'));
      expect([for (final x in data.sessions) if (win1.matches(x)) x.id], ['t2']);
      // Union: Studio or win-1.
      final both = studio.toggleFolder(const FolderRef(officeId, '/Users/me/proj/win-1'));
      expect([for (final x in data.sessions) if (both.matches(x)) x.id], ['t2', 'c3', 't9']);
      expect(both.count, 2);
    });

    test('"Show N" counts only ticked statuses', () {
      expect(data.sessions.where(HomeFilter.live.counts).length, 5); // all but idle t1
      expect(data.sessions.where(HomeFilter.reset.counts).length, 6);
      expect(HomeFilter.live.counts(s('t1')), isFalse);
    });

    test('sections: unticked Needs you / Working hidden, Idle always counted', () {
      final sec = homeSections(data.sessions, filter: HomeFilter.live);
      expect(sec.needsYou.map((x) => x.id), ['c1', 'c3']);
      expect(sec.working.map((x) => x.id), ['c2', 't2', 't9']);
      expect(sec.idle.map((x) => x.id), ['t1']);
      final noWork = homeSections(data.sessions, filter: HomeFilter.live.toggleStatus(SessionStatus.working));
      expect(noWork.working, isEmpty);
      expect(noWork.idle.map((x) => x.id), ['t1']);
      final hidden = homeSections(data.sessions, filter: HomeFilter.live, hidden: (x) => x.id == 'c1');
      expect(hidden.needsYou.map((x) => x.id), ['c3']);
    });

    test('search matches name, folder and computer', () {
      String computer(HomeSession x) => x.computerId == officeId ? 'Office Mac' : 'Studio';
      String folder(HomeSession x) => folderNameOf(x.root!);
      List<String> q(String text) => [
        for (final x in [
          ...homeSections(data.sessions, filter: HomeFilter.reset, query: text, computerName: computer, folderName: folder)
              .needsYou,
          ...homeSections(data.sessions, filter: HomeFilter.reset, query: text, computerName: computer, folderName: folder)
              .working,
          ...homeSections(data.sessions, filter: HomeFilter.reset, query: text, computerName: computer, folderName: folder)
              .idle,
        ])
          x.id,
      ];
      expect(q('build'), ['c2', 't2']); // "Wave build", "build"
      expect(q('studio'), ['c3', 't9']);
      expect(q('WIN-1'), ['t2']);
    });

    test('JSON round trip; bad JSON reads as unset', () {
      final f = HomeFilter.reset.toggleComputer('a').toggleFolder(const FolderRef('b', '/x'));
      expect(HomeFilter.fromJson(f.toJson()), f);
      expect(HomeFilter.fromJson({'statuses': 'x'}), isNull);
      expect(homeFilterKey.decode('junk'), isNull);
    });

    test('the filter is saved in the prefs and read back', () async {
      final prefs = MemoryPrefsStore();
      final port = FakePort();
      final c = ProviderContainer(overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        phoneSessionsPortProvider.overrideWithValue(port),
      ]);
      addTearDown(c.dispose);
      expect(c.read(homeFilterProvider), HomeFilter.live);
      final f = HomeFilter.live.toggleComputer(studioId);
      c.read(homeFilterProvider.notifier).set(f);
      await prefs.flush();
      expect(prefs.get(homeFilterKey), f);

      final c2 = ProviderContainer(overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        phoneSessionsPortProvider.overrideWithValue(port),
      ]);
      addTearDown(c2.dispose);
      expect(c2.read(homeFilterProvider), f);
    });

    test('mock data starts with the mockup filter (MacBook Kerja + web-app)', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final f = c.read(homeFilterProvider);
      expect(f, HomeFilter.mock);
      final sec = homeSections(c.read(phoneHomeSessionsProvider), filter: f);
      expect(sec.needsYou.map((x) => x.title), ['Project module revamp']);
      expect(sec.working.map((x) => x.title), ['Wave 2 build', 'pnpm dev']);
      expect(sec.idle.map((x) => x.title), ['api tests']);
      expect(c.read(phoneHomeSessionsProvider).where(f.counts).length, 3); // "Show 3 sessions"
      expect(c.read(phoneNeedsYouCountProvider), 2); // nav badge
    });
  });

  group('where', () {
    final data = twoComputers();

    test('last used folder first, else the first open folder of a computer that can start', () {
      expect(pickDefaultWhere(data.folders, data.computers, null), const FolderRef(officeId, '/Users/me/proj/main'));
      expect(pickDefaultWhere(data.folders, data.computers, const FolderRef(studioId, '/home/me/site')),
          const FolderRef(studioId, '/home/me/site'));
      // A forgotten computer's folder is not offered.
      expect(pickDefaultWhere(data.folders, data.computers, const FolderRef('gone', '/x')),
          const FolderRef(officeId, '/Users/me/proj/main'));
      // Office offline: Studio's folder.
      final computers = [
        const HomeComputer(id: officeId, name: 'Office Mac'),
        data.computers[1],
      ];
      expect(pickDefaultWhere(data.folders, computers, null), const FolderRef(studioId, '/home/me/site'));
      expect(pickDefaultWhere(const [], const [], null), isNull);
    });

    test('folderFor makes a closed folder from a typed root', () {
      final f = folderFor(data.folders, const FolderRef(officeId, '/Users/me/new/thing'));
      expect((f.name, f.path, f.open, f.recent), ('thing', '~/new/thing', false, true));
      expect(folderFor(data.folders, const FolderRef(officeId, '/Users/me/proj/main')).ws, 'main');
    });

    test('canStart needs online, full access and Playdown running', () {
      expect(const HomeComputer(id: 'a', name: 'A', online: true).canStart, isTrue);
      expect(const HomeComputer(id: 'a', name: 'A').canStart, isFalse);
      expect(const HomeComputer(id: 'a', name: 'A', online: true, viewOnly: true).canStart, isFalse);
      expect(const HomeComputer(id: 'a', name: 'A', online: true, playdownClosed: true).canStart, isFalse);
    });
  });

  group('mock port', () {
    test('history: web-app has the mockup list, the open row carries its session', () async {
      final port = MockPhoneSessions();
      final folders = mockHomeFolders(const [
        Folder(id: 'web-app', name: 'web-app', path: '~/work/web-app', computerId: 'macbook'),
      ]);
      final page = await port.history(folders.single);
      expect(page.entries.map((e) => e.title).toList(), [
        'Project module revamp',
        'Fix pagination on chats list',
        'Wave 2 build',
        'Wave 1 release notes',
        'Set up Playwright',
      ]);
      expect(page.entries[2].openId, 'wave-2-build');
      final closed = page.entries.where((e) => !e.open).take(3).map((e) => historyLine(e, DateTime(2026))).toList();
      expect(closed, ['Yesterday 21:40 · 142 messages', 'Mon · 38 messages', 'Dec 19 · 12 messages']);
      expect(await port.resume('macbook', 'web-app', page.entries.first.id), 'project-module-revamp');
    });
  });
}

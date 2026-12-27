import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/features/sessions/data/format.dart';
import 'package:playdown_mobile/features/sessions/data/history.dart';
import 'package:playdown_mobile/features/sessions/data/mock.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart';
import 'package:playdown_mobile/features/sessions/data/peek.dart';

import '../../../data/support.dart' show FakeClock;
import 'fakes.dart';

void main() {
  late FakeClock clock;
  late FakeSessionLink a;

  setUp(() {
    clock = FakeClock();
    a = FakeSessionLink()..up();
  });

  final fbRows = [
    {'id': '11111111-1111-1111-1111-111111111111', 't': 'Refactor the parser', 'p': 'split lexer and parser', 'm': 1797980000, 'sz': 12345, 'rid': null},
    {'id': '8f0c2a5e-1b7d-4c39-9a51-0d6e2f4b7a10', 't': 'Fix the discount bug', 'p': 'find out why', 'm': 1797985000, 'sz': 999, 'rid': 'c1'},
  ];

  group('history', () {
    test('old desktop: answer matched by cwd = the folder root; fields parsed', () async {
      final f = fetchHistory(a, ws: 'main', root: '/p/main', clock: clock);
      expect(a.ops('ui_history').single['ws'], 'main');
      // Another phone's answer for another folder is not ours.
      a.deliver({'ev': 'ui_history', 'cwd': '/p/other', 'sessions': []});
      a.deliver({'ev': 'ui_history', 'cwd': '/p/main/', 'sessions': fbRows});
      final page = await f;
      expect(page.entries.length, 2);
      expect(page.echoed, isFalse);
      expect(page.entries[1].open, isTrue);
      expect(page.entries[1].rowId, 'c1');
      expect(page.entries[0].modified, DateTime.fromMillisecondsSinceEpoch(1797980000 * 1000));
      expect(page.entries[0].quote, '"split lexer and parser"');
      expect(page.entries[0].count, isNull);
      expect(a.handlers('ui_history'), 0);
    });

    test('S-D3 desktop: matched by the request id (or ws echo)', () async {
      final f = fetchHistory(a, ws: 'win-1', root: '/p/one', clock: clock);
      final q = a.ops('ui_history').single['q'] as String;
      a.deliver({'ev': 'ui_history', 'cwd': '/p/one', 'q': 'other', 'sessions': []});
      a.deliver({
        'ev': 'ui_history',
        'cwd': '/p/one',
        'q': q,
        'ws': 'win-1',
        'more': true,
        'sessions': [
          {'id': 'x1', 't': 'T', 'p': 'last', 'f': 'first', 'm': 1797980000, 'c': 3, 'br': 'main'},
        ],
      });
      final page = await f;
      expect(page.echoed, isTrue);
      expect(page.more, isTrue);
      expect(page.entries.single.quote, '"first"');
      expect(page.entries.single.branch, 'main');
    });

    test('by folder path (cwd) for a folder without a window; refused when view-only', () async {
      final f = fetchHistory(a, cwd: '/p/closed', find: ' parser ', clock: clock);
      final op = a.ops('ui_history').single;
      expect(op['cwd'], '/p/closed');
      expect(op['find'], 'parser');
      expect(op.containsKey('ws'), isFalse);
      a.deliver({'ev': 'ui_history', 'cwd': '/p/closed', 'sessions': []});
      expect((await f).entries, isEmpty);
      a.up(viewOnly: true);
      expect(fetchHistory(a, cwd: '/p/closed', clock: clock), throwsA(HistoryError.readonly));
    });

    test('no answer: timeout after 10 s; offline: at once', () async {
      final f = fetchHistory(a, ws: 'main', root: '/p/main', clock: clock);
      clock.advance(const Duration(seconds: 9));
      var done = false;
      f.then<void>((_) {}, onError: (Object _) => done = true);
      await settle();
      expect(done, isFalse);
      clock.advance(const Duration(seconds: 1));
      await expectLater(f, throwsA(HistoryError.timeout));
      expect(a.handlers('ui_history'), 0);
      a.down();
      expect(fetchHistory(a, ws: 'main', clock: clock), throwsA(HistoryError.offline));
    });

    test('the design rows: groups, lines and the open tag from the mock page', () {
      final page = mockHistoryPage();
      final groups = page.grouped(mockNow);
      expect([for (final g in groups) g.$1.label], ['Yesterday', 'This week', 'Earlier']);
      final all = [for (final g in groups) ...g.$2];
      for (var i = 0; i < all.length; i++) {
        final want = Mock.resumeAllEntries[i];
        expect(all[i].displayTitle, want.title);
        expect(all[i].quote, want.firstMessage);
        expect(all[i].detail(mockNow), want.detail);
        expect(all[i].open, want.open);
        expect(all[i].groupAt(mockNow).label, want.group);
      }
      final p3 = [for (final e in page.entries) if (!e.open) e].take(3).toList();
      expect([for (final e in p3) e.line(mockNow)], [for (final r in Mock.resumeRecent) r.subtitle]);
      expect(page.grouped(mockNow, query: 'playwright').single.$2.single.title, 'Set up Playwright');
      expect(HistoryEntry(id: 'x', modified: DateTime(2026)).displayTitle, '(untitled)');
      expect(HistoryGroup.values.first.label, 'Today');
    });
  });

  group('pending peek', () {
    LiveSession chat(String status, {PendingRequest? pv, bool isChat = true}) => LiveSession(
      key: const SessionKey('A', 'c1'),
      label: 'Claude',
      rawStatus: status,
      chat: isChat,
      ws: 'main',
      computerName: 'A',
      pending: pv,
    );

    PendingPeeker peeker({bool open = false, List<Map<String, dynamic>>? openPending}) => PendingPeeker(
      linkOf: (_) => a,
      clock: clock,
      isOpen: (_) => open,
      openPending: (_) => openPending,
      haveOf: (_) async => [
        [228, 'h228'],
      ],
    );

    test('the row pv answers without asking', () async {
      const pv = PendingRequest(req: 'p1', name: 'Bash', cmd: 'ls');
      expect(await peeker().peek(chat('blocked', pv: pv)), same(pv));
      expect(a.sent, isEmpty);
    });

    test('old desktop: attach v2 with have, read pending, detach', () async {
      final p = peeker();
      final f = p.peek(chat('blocked'));
      await settle();
      expect(a.ops('ui_attach').single, {
        'op': 'ui_attach',
        'id': 'c1',
        'v': 2,
        'have': [
          [228, 'h228'],
        ],
      });
      // A second card asking meanwhile shares the request.
      final g = p.peek(chat('blocked'));
      a.deliver({'ev': 'ui', 'id': 'c2', 'pending': []});
      a.deliver({
        'ev': 'ui',
        'id': 'c1',
        'pending': [
          {'r': 'p1', 'n': 'Bash', 'v': 'Run', 'd': 'cargo test', 'cmd': 'cargo test --lib cart', 'always': 'Always allow `cargo test`'},
        ],
      });
      final r = await f;
      expect(await g, same(r));
      expect(r!.simple, isTrue);
      expect(r.always, 'Always allow `cargo test`');
      expect(a.ops('ui_attach').length, 1);
      expect(a.ops('ui_detach').single, {'op': 'ui_detach', 'id': 'c1'});
      // Kept while still blocked on the same request.
      expect(await p.peek(chat('blocked')), same(r));
      expect(a.ops('ui_attach').length, 1);
    });

    test('a chat open on this phone is never detached; its own pending is used', () async {
      final f = peeker(open: true).peek(chat('blocked'));
      await settle();
      a.deliver({'ev': 'ui', 'id': 'c1', 'pending': []});
      expect(await f, isNull);
      expect(a.ops('ui_detach'), isEmpty);
      final r = await peeker(openPending: [
        {'r': 'p9', 'q': [{'q': 'Which?'}]},
      ]).peek(chat('blocked'));
      expect(r!.simple, isFalse);
      expect(r.questions.single.question, 'Which?');
    });

    test('no answer within 3 s: null, detached', () async {
      final f = peeker().peek(chat('blocked'));
      await settle();
      clock.advance(const Duration(seconds: 3));
      expect(await f, isNull);
      expect(a.ops('ui_detach').length, 1);
    });

    test('nothing to read: not blocked, a terminal, offline', () async {
      expect(await peeker().peek(chat('working')), isNull);
      expect(await peeker().peek(chat('blocked', isChat: false)), isNull);
      a.status = a.status.copyWith(state: LinkState.down);
      expect(await peeker().peek(chat('blocked')), isNull);
      expect(a.sent, isEmpty);
    });
  });

  test('homeRewrite is applied to history cwd only by the screens (raw here)', () {
    expect(homeRewrite(mockHistoryPage().cwd), '~/work/web-app');
  });
}

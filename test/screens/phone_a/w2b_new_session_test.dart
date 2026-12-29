// New session (P3), Where (P3b), Another folder and Resume all (P3c) with a
// fake sessions port (SESS-5, SESS-6): Agent = ui_open, Terminal = open,
// a closed folder opened first, the 8 s "nothing showed up" result, the
// folder's resume list (closed rows, open rows not duplicated), history
// timeout + retry, switching folder refreshes the list, view-only and
// offline computers, the typed path and the list_dir browser, the last
// folder kept for next time, P3c groups / lines / search / paging.
//
// Owner: W2-B (phone home + new session).

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_models.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_port.dart';
import 'package:playdown_mobile/screens/phone_a/p3.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import 'w2b_support.dart';

const _main = '/Users/me/proj/main';
const _site = '/home/me/site';

final _now = DateTime(2026, 12, 25, 14, 2);

/// The text field of the sheet (P1's search field is behind it), or P3c's.
Finder _field() {
  final inSheet = find.descendant(of: find.byType(PdSheet), matching: find.byType(TextField));
  return inSheet.evaluate().isNotEmpty ? inSheet : find.byType(TextField);
}

FakePort _port() => FakePort()
  ..historyByRoot[_main] = HistoryPage([
    hist('h1', 'Project module revamp', m: DateTime(2026, 12, 24, 21, 40), c: 142, br: 'feat/projects', f: 'bikin modul'),
    hist('h2', 'Wave 2 build', m: DateTime(2026, 12, 23, 10), rid: 'c2'),
    hist('h3', 'Fix pagination', m: DateTime(2026, 12, 21, 9), c: 38),
    hist('h4', 'Wave 1 notes', m: DateTime(2026, 12, 19, 8), c: 12),
    hist('h5', 'Set up Playwright', m: DateTime(2026, 12, 12, 8), p: 'pasang playwright'),
  ])
  ..historyByRoot[_site] = HistoryPage([hist('s1', 'Release notes', m: DateTime(2026, 12, 25, 13, 20))]);

Future<NavLog> _openSheet(WidgetTester tester, {HomeData? data, FakePort? port, PrefsStore? prefs}) async {
  final log = await pumpHome(tester, data: data ?? twoComputers(), port: port ?? _port(), prefs: prefs, clock: () => _now);
  await tester.tap(find.text('New session'));
  await tester.pumpAndSettle();
  return log;
}

void main() {
  testWidgets('opens on the first open folder with its resume list (closed rows only)', (tester) async {
    final port = _port();
    await _openSheet(tester, port: port);
    expect(find.text('Office Mac · ~/proj/main'), findsOneWidget);
    expect(find.text('RESUME IN MAIN'), findsOneWidget);
    expect(port.calls, contains('history office $_main'));
    // The open row (Wave 2 build) is not offered here; three closed rows.
    expect(find.text('Project module revamp'), findsOneWidget);
    expect(find.text('Fix pagination'), findsOneWidget);
    expect(find.text('Wave 1 notes'), findsOneWidget);
    expect(find.text('Wave 2 build'), findsNothing);
    expect(find.text('Set up Playwright'), findsNothing);
  });

  testWidgets('Start agent: ui_open in that window, then the new session opens', (tester) async {
    final port = _port();
    final prefs = MemoryPrefsStore();
    final log = await _openSheet(tester, port: port, prefs: prefs);
    await tester.tap(find.text('Start agent'));
    await tester.pumpAndSettle();
    expect(port.calls, containsAllInOrder(['newChat office main', 'remember office $_main']));
    expect(log.pushed.last, '/session/office/new-1');
    await prefs.flush();
    expect(prefs.get(lastWhereKey), const FolderRef(officeId, _main));
  });

  testWidgets('Terminal: open {agent:false}; Resume hidden', (tester) async {
    final port = _port();
    final log = await _openSheet(tester, port: port);
    await tester.tap(find.text('Terminal'));
    await tester.pumpAndSettle();
    expect(find.text('RESUME IN MAIN'), findsNothing);
    await tester.tap(find.text('Start terminal'));
    await tester.pumpAndSettle();
    expect(port.calls, contains('newTerminal office main'));
    expect(log.pushed.last, '/session/office/new-1');
  });

  testWidgets('nothing showed up within the wait: the sheet stays with a message', (tester) async {
    final port = _port()..newId = null;
    final log = await _openSheet(tester, port: port);
    await tester.tap(find.text('Start agent'));
    await tester.pumpAndSettle();
    expect(find.text('No new session showed up on Office Mac.'), findsOneWidget);
    expect(log.pushed, isEmpty);
    expect(find.text('Start agent'), findsOneWidget);
  });

  testWidgets('a short screen: the failure is in view without scrolling', (tester) async {
    final port = _port()..newId = null;
    await _openSheet(tester, port: port);
    tester.view.physicalSize = const Size(400, 480);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start agent'));
    await tester.pumpAndSettle();
    expect(find.text('No new session showed up on Office Mac.').hitTestable(), findsOneWidget);
    expect(find.text('Start agent').hitTestable(), findsOneWidget);
  });

  testWidgets('resume a closed row: ui_open resume; the new session opens', (tester) async {
    final port = _port();
    final log = await _openSheet(tester, port: port);
    await tester.tap(find.text('Fix pagination'));
    await tester.pumpAndSettle();
    expect(port.calls, contains('resume office main h3'));
    expect(log.pushed.last, '/session/office/new-1');
  });

  testWidgets('history timeout: message, then Try again asks again', (tester) async {
    final port = _port()..historyError = const HistoryTimeout();
    await _openSheet(tester, port: port);
    expect(find.text('The computer did not answer.'), findsOneWidget);
    port.historyError = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Project module revamp'), findsOneWidget);
    expect(port.calls.where((c) => c == 'history office $_main').length, 2);
  });

  testWidgets('loading row, then an empty folder says so', (tester) async {
    final port = _port()
      ..historyByRoot.remove(_main)
      ..historyGate = Completer<void>();
    await pumpHome(tester, data: twoComputers(), port: port, clock: () => _now);
    await tester.tap(find.text('New session'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Loading…'), findsOneWidget);
    port.historyGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('No past chats in this folder.'), findsOneWidget);
  });

  testWidgets('Change → another computer → Use: the resume list follows', (tester) async {
    final port = _port();
    await _openSheet(tester, port: port);
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(find.text('OPEN ON OFFICE MAC'), findsOneWidget);
    expect(find.text('3 sessions'), findsOneWidget);
    expect(find.text('RECENT'), findsOneWidget);
    expect(find.text('old'), findsOneWidget);
    await tester.tap(inSheet('Studio'));
    await tester.pumpAndSettle();
    expect(find.text('OPEN ON STUDIO'), findsOneWidget);
    await tester.tap(find.text('Use site'));
    await tester.pumpAndSettle();
    expect(find.text('RESUME IN SITE'), findsOneWidget);
    expect(find.text('Studio · ~/site'), findsOneWidget);
    expect(find.text('Release notes'), findsOneWidget);
    expect(port.calls, contains('history studio $_site'));
  });

  testWidgets('a recent (closed) folder is opened on the computer first', (tester) async {
    final port = _port();
    final log = await _openSheet(tester, port: port);
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('old'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use old'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start agent'));
    await tester.pumpAndSettle();
    expect(port.calls, containsAllInOrder(['openFolder office /Users/me/old', 'newChat office win-new']));
    expect(log.pushed.last, '/session/office/new-1');
  });

  testWidgets('opening the folder fails: its text is shown', (tester) async {
    final port = _port()..openError = const SessionsActionError('There is no folder /Users/me/old on Office Mac.');
    await _openSheet(tester, port: port);
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('old'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use old'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start agent'));
    await tester.pumpAndSettle();
    expect(find.text('There is no folder /Users/me/old on Office Mac.'), findsOneWidget);
  });

  testWidgets('view-only and offline computers cannot be picked or started', (tester) async {
    final data = twoComputers()
      ..computers = const [
        HomeComputer(id: officeId, name: 'Office Mac', online: true, viewOnly: true),
        HomeComputer(id: studioId, name: 'Studio', online: false),
      ];
    final port = _port();
    await pumpHome(tester, data: data, port: port, prefs: MemoryPrefsStore(), clock: () => _now);
    // Office is view-only, but some computer is not: the FAB is there.
    await tester.tap(find.text('New session'));
    await tester.pumpAndSettle();
    expect(find.text('View only: start sessions on the computer.'), findsOneWidget);
    await tester.tap(find.text('Start agent'));
    await tester.pumpAndSettle();
    expect(port.calls.where((c) => c.startsWith('newChat')), isEmpty);
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    await tester.tap(inSheet('Studio'), warnIfMissed: false);
    await tester.pumpAndSettle();
    // Studio is offline: still on Office.
    expect(find.text('OPEN ON OFFICE MAC'), findsOneWidget);
  });

  testWidgets('the last folder used is where the next sheet opens', (tester) async {
    final prefs = MemoryPrefsStore();
    await prefs.set<FolderRef?>(lastWhereKey, const FolderRef(studioId, _site));
    await _openSheet(tester, prefs: prefs);
    expect(find.text('Studio · ~/site'), findsOneWidget);
    expect(find.text('RESUME IN SITE'), findsOneWidget);
  });

  testWidgets('All opens P3c for that folder (computer + root in the location)', (tester) async {
    await _openSheet(tester);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('Resume a session'), findsOneWidget);
    expect(find.text('Office Mac · main'), findsOneWidget);
    expect(resumeLocation(const FolderRef(officeId, _main)), '/resume?folder=%2FUsers%2Fme%2Fproj%2Fmain&cid=office');
    expect(resumeLocation(const FolderRef('macbook', '~/work/web-app')), '/resume?folder=web-app');
  });

  group('Another folder', () {
    Future<void> openPage(WidgetTester tester, FakePort port) async {
      await _openSheet(tester, port: port);
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Another folder…'));
      await tester.pumpAndSettle();
    }

    testWidgets('without list_dir: a typed full path', (tester) async {
      final port = _port();
      await openPage(tester, port);
      expect(find.text('Another folder'), findsOneWidget);
      expect(find.text('Folder on the computer'), findsOneWidget);
      await tester.enterText(_field(), 'relative/x');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Type the full path of the folder.'), findsOneWidget);
      await tester.enterText(_field(), '/Users/me/new/thing/');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use thing'));
      await tester.pumpAndSettle();
      expect(find.text('RESUME IN THING'), findsOneWidget);
      expect(find.text('Office Mac · ~/new/thing'), findsOneWidget);
      await tester.tap(find.text('Start agent'));
      await tester.pumpAndSettle();
      expect(port.calls, containsAllInOrder(['openFolder office /Users/me/new/thing', 'newChat office win-new']));
    });

    testWidgets('with list_dir: browse from the home folder, up, Use', (tester) async {
      final port = _port()
        ..homeDir = '/Users/me'
        ..dirs = {
          '/Users/me': const [
            DirEntry(name: 'proj', path: '/Users/me/proj'),
            DirEntry(name: 'Code', path: '/Users/me/Code'),
          ],
          '/Users/me/Code': const [DirEntry(name: 'app', path: '/Users/me/Code/app')],
          '/Users/me/Code/app': const [],
        };
      await openPage(tester, port);
      expect(port.calls, contains('listDir office /Users/me'));
      expect(find.text('Code'), findsOneWidget);
      await tester.tap(find.text('Code'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('app'));
      await tester.pumpAndSettle();
      expect(find.text('No folders here.'), findsOneWidget);
      await tester.tap(find.text('..'));
      await tester.pumpAndSettle();
      expect(find.text('app'), findsOneWidget);
      await tester.tap(find.text('Use Code'));
      await tester.pumpAndSettle();
      expect(find.text('RESUME IN CODE'), findsOneWidget);
      expect(find.text('Office Mac · ~/Code'), findsOneWidget);
    });

    testWidgets('Cancel goes back to Where', (tester) async {
      await openPage(tester, _port());
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('OPEN ON OFFICE MAC'), findsOneWidget);
    });
  });

  group('P3c', () {
    Future<NavLog> openAll(WidgetTester tester, FakePort port) =>
        pumpHome(tester, data: twoComputers(), port: port, clock: () => _now, initial: resumeLocation(const FolderRef(officeId, _main)));

    testWidgets('groups by last change; lines with count and branch; open tag', (tester) async {
      await openAll(tester, _port());
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('This week'), findsOneWidget);
      expect(find.text('Earlier'), findsOneWidget);
      expect(find.text('21:40 · 142 messages · feat/projects'), findsOneWidget);
      expect(find.text('"bikin modul"'), findsOneWidget);
      expect(find.text('"pasang playwright"'), findsOneWidget);
      expect(find.text('Dec 19 · 12 messages'), findsOneWidget);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('an open row opens that session; a closed one resumes', (tester) async {
      final port = _port();
      final log = await openAll(tester, port);
      await tester.tap(find.text('Wave 2 build'));
      await tester.pumpAndSettle();
      expect(log.pushed.last, '/session/office/c2');
      expect(port.calls.where((c) => c.startsWith('resume')), isEmpty);
    });

    testWidgets('a closed row resumes in place of P3c', (tester) async {
      final port = _port();
      final log = await openAll(tester, port);
      await tester.tap(find.text('Set up Playwright'));
      await tester.pumpAndSettle();
      expect(port.calls, contains('resume office main h5'));
      expect(log.pushed.last, '/session/office/new-1');
    });

    testWidgets('resuming fails far down the list: the message is in view', (tester) async {
      final port = _port()..newId = null;
      final log = await openAll(tester, port);
      tester.view.physicalSize = const Size(400, 420);
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(find.text('Set up Playwright'), find.byType(ListView), const Offset(0, -80));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set up Playwright'));
      await tester.pumpAndSettle();
      expect(find.text('No new session showed up on Office Mac.').hitTestable(), findsOneWidget);
      expect(log.pushed, isEmpty);
    });

    testWidgets('search filters here; with S-D3 the computer searches', (tester) async {
      final port = _port();
      await openAll(tester, port);
      await tester.enterText(_field(), 'playwright');
      await tester.pumpAndSettle();
      expect(find.text('Set up Playwright'), findsOneWidget);
      expect(find.text('Wave 2 build'), findsNothing);
      await tester.enterText(_field(), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No sessions match.'), findsOneWidget);

      port
        ..searchable = true
        ..found['token'] = [hist('h9', 'Deep hit', m: DateTime(2026, 12, 1))];
      await tester.enterText(_field(), 'token');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(port.calls, contains('history office $_main find=token'));
      expect(find.text('Deep hit'), findsOneWidget);
    });

    testWidgets('Show older sessions pages back (S-D3 before)', (tester) async {
      final port = _port();
      port.historyByRoot[_main] = HistoryPage(port.historyByRoot[_main]!.entries, more: true);
      port.olderByRoot[_main] = HistoryPage([hist('h6', 'Very old', m: DateTime(2026, 10, 1))]);
      await openAll(tester, port);
      await tester.ensureVisible(find.text('Show older sessions'));
    await tester.pumpAndSettle();
      await tester.tap(find.text('Show older sessions'));
      await tester.pumpAndSettle();
      expect(port.calls, contains('history office $_main before'));
      expect(find.text('Very old'), findsOneWidget);
      expect(find.text('Show older sessions'), findsNothing);
    });

    testWidgets('timeout: message and Try again', (tester) async {
      final port = _port()..historyError = const HistoryTimeout();
      await openAll(tester, port);
      expect(find.text('The computer did not answer.'), findsOneWidget);
      port.historyError = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Wave 2 build'), findsOneWidget);
    });

    testWidgets('an old link with only the root finds the folder', (tester) async {
      await pumpHome(tester, data: twoComputers(), port: _port(), clock: () => _now, initial: '/resume?folder=%2Fhome%2Fme%2Fsite');
      expect(find.text('Studio · site'), findsOneWidget);
      expect(find.text('Release notes'), findsOneWidget);
    });
  });
}

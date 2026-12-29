// P7c live (FILE-1, FILE-2) on a fake computer: the golden look is kept,
// folders / breadcrumb / editor taps, marks and meta, live refresh on
// fs_change, errors as text, the long-press and FAB actions, upload limits,
// multi-select and view-only hiding.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/data/offline/offline_store.dart';
import 'package:playdown_mobile/features/files/ui/files_port.dart';
import 'package:playdown_mobile/features/files/ui/files_texts.dart';
import 'package:playdown_mobile/features/files/ui/p7c_live.dart';

import 'support.dart';

const _chats = '$kRoot/src/chats';

Widget _screen({String path = 'src/chats'}) => P7cLiveScreen(computerId: kComputer, root: kRoot, path: path);

Future<FakeFilesPort> _open(WidgetTester tester, {FakeFilesPort? port, RecordingNav? nav, String path = 'src/chats', dynamic picker}) async {
  final p = port ?? p7cFixture();
  await setPhoneSize(tester);
  await tester.pumpWidget(phoneApp(_screen(path: path), filesOverrides(p, nav: nav ?? RecordingNav(), picker: picker)));
  await tester.pumpAndSettle();
  return p;
}

Future<void> _longPress(WidgetTester tester, String name) async {
  await tester.longPress(find.text(name));
  await tester.pumpAndSettle();
}

void main() {
  setUp(clipboardLog.clear);

  testWidgets('same pixels as the P7c golden with the mock project (+ open)', (tester) async {
    await expectPhoneGolden(
      tester,
      'P7c',
      _screen(),
      filesOverrides(p7cFixture(), nav: RecordingNav()),
      before: (t) async => t.tap(find.byKey(const ValueKey('p7c-fab'))),
    );
  });

  testWidgets('FAB menu strings are the design strings', (tester) async {
    expect(BrowserTexts.fabMenu, Mock.filesFabMenu);
  });

  testWidgets('lists the folder: meta, marks, branch, breadcrumb', (tester) async {
    await _open(tester);
    expect(find.text('web-app'), findsWidgets);
    expect(find.text('feat/chats'), findsOneWidget);
    expect(find.text('MacBook Kerja ·'), findsOneWidget);
    expect(find.text('6 items'), findsOneWidget);
    expect(find.text('3 items'), findsOneWidget);
    expect(find.text('4.1 KB · 14:01'), findsOneWidget);
    expect(find.text('2.3 KB · Mon'), findsOneWidget);
    expect(find.text('0.9 KB · Dec 19'), findsOneWidget);
    expect(find.text('M'), findsNWidgets(2));
    expect(find.text('U'), findsOneWidget);
    expect(find.text('chats'), findsOneWidget); // last crumb
  });

  testWidgets('no git_status: no marks, the window branch (S-D2) in the header', (tester) async {
    final port = p7cFixture()
      ..git = null
      ..windowBranch = 'main';
    await _open(tester, port: port);
    expect(find.text('M'), findsNothing);
    expect(find.text('main'), findsOneWidget);
  });

  testWidgets('no branch at all: just the computer name', (tester) async {
    final port = p7cFixture()..git = null;
    await _open(tester, port: port);
    expect(find.text('MacBook Kerja'), findsOneWidget);
  });

  testWidgets('tap a folder opens it; the breadcrumb goes up', (tester) async {
    final nav = RecordingNav();
    await _open(tester, nav: nav);
    await tester.tap(find.text('components'));
    await tester.pumpAndSettle();
    expect(nav.folders.last, '$_chats/components');
    expect(find.text('c0.tsx'), findsOneWidget);
    // web-app › src › chats › components: tap "src".
    await tester.tap(find.text('src'));
    await tester.pumpAndSettle();
    expect(nav.folders.last, '$kRoot/src');
    expect(find.text('chats'), findsOneWidget);
    expect(find.text('db'), findsOneWidget);
    await tester.tap(find.text('web-app').last);
    await tester.pumpAndSettle();
    expect(find.text('package.json'), findsOneWidget);
  });

  testWidgets('with a router the folder opens as a new page (no in-place change)', (tester) async {
    final nav = RecordingNav(inPlace: false);
    await _open(tester, nav: nav);
    await tester.tap(find.text('components'));
    await tester.pumpAndSettle();
    expect(nav.folders.last, '$_chats/components');
    expect(find.text('api.ts'), findsOneWidget);
  });

  testWidgets('tap a file opens the editor', (tester) async {
    final nav = RecordingNav();
    await _open(tester, nav: nav);
    await tester.tap(find.text('list.ts'));
    await tester.pumpAndSettle();
    expect(nav.files, ['$_chats/list.ts']);
  });

  testWidgets('a file created on the computer shows within 1 s (fs_change)', (tester) async {
    final port = await _open(tester);
    expect(port.calls, contains('watch $kRoot'));
    port.file('$_chats/new.ts', size: 10, mtime: kNow);
    port.emitChange(['$_chats/new.ts']);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('new.ts'), findsOneWidget);
  });

  testWidgets('a change elsewhere in the project does not re-list this folder', (tester) async {
    final port = await _open(tester);
    final lists = port.calls.where((c) => c == 'list $_chats').length;
    port.emitChange(['$kRoot/src/db/x.ts']);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(port.calls.where((c) => c == 'list $_chats').length, lists);
  });

  testWidgets('a listing error is text, not an empty list; Try again lists again', (tester) async {
    final port = p7cFixture()..listError = const BrowserError('failed', 'Outside the folders open in Playdown.');
    await _open(tester, port: port);
    expect(find.text('Outside the folders open in Playdown.'), findsOneWidget);
    expect(find.text(BrowserTexts.emptyFolder), findsNothing);
    port.listError = null;
    await tester.tap(find.text(BrowserTexts.tryAgain));
    await tester.pumpAndSettle();
    expect(find.text('api.ts'), findsOneWidget);
  });

  testWidgets('offline: says so; lists when the link comes back', (tester) async {
    final port = p7cFixture()..online = false;
    await _open(tester, port: port);
    expect(find.text(BrowserTexts.notKept), findsOneWidget, reason: 'never opened on this device');
    expect(find.byKey(const ValueKey('p7c-fab')), findsNothing);
    port.setOnline(true);
    await tester.pumpAndSettle();
    expect(find.text('api.ts'), findsOneWidget);
  });

  testWidgets('goes offline: the list and marks stay, look only; also after a restart', (tester) async {
    final store = MemoryOfflineStore();
    final port = p7cFixture();
    Future<void> start(FakeFilesPort p) async {
      await setPhoneSize(tester);
      await tester.pumpWidget(
        KeyedSubtree(
          key: UniqueKey(),
          child: phoneApp(_screen(), [...filesOverrides(p, nav: RecordingNav()), put<OfflineStore>(store)]),
        ),
      );
      await tester.pumpAndSettle();
    }

    await start(port);
    expect(find.byKey(const ValueKey('p7c-fab')), findsOneWidget);
    port.setOnline(false);
    await tester.pumpAndSettle();
    expect(find.text('api.ts'), findsOneWidget);
    expect(find.text('M'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('p7c-fab')), findsNothing);
    await _longPress(tester, 'export.ts');
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Delete'), findsNothing);

    await start(p7cFixture()..online = false);
    expect(find.text('api.ts'), findsOneWidget);
    expect(find.text('M'), findsNWidgets(2));
    expect(find.text('feat/chats'), findsOneWidget);
    expect(find.byKey(const ValueKey('p7c-fab')), findsNothing);
  });

  testWidgets('a folder gone from the computer is not kept', (tester) async {
    final store = MemoryOfflineStore();
    await store.put(kComputer, OfflineKeys.dir(_chats), {'entries': <Object>[]});
    final port = p7cFixture()..listError = const BrowserError('failed', 'No such folder.');
    await setPhoneSize(tester);
    await tester.pumpWidget(
      phoneApp(_screen(), [...filesOverrides(port, nav: RecordingNav()), put<OfflineStore>(store)]),
    );
    await tester.pumpAndSettle();
    expect(find.text('No such folder.'), findsOneWidget);
    expect(await store.get(kComputer, OfflineKeys.dir(_chats)), isNull);
  });

  testWidgets('empty folder text', (tester) async {
    final port = p7cFixture()..dir('$kRoot/empty');
    await _open(tester, port: port, path: 'empty');
    expect(find.text(BrowserTexts.emptyFolder), findsOneWidget);
  });

  testWidgets('long press → Rename', (tester) async {
    final port = await _open(tester);
    await _longPress(tester, 'export.ts');
    for (final t in ['Rename', 'Move', 'Copy path', 'Select', 'Delete']) {
      expect(find.text(t), findsOneWidget);
    }
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('files-name-field')), 'export2.ts');
    await tester.pump();
    await tester.tap(find.text('Rename').last);
    await tester.pumpAndSettle();
    expect(port.calls, contains('rename $_chats/export.ts -> $_chats/export2.ts'));
    expect(find.text('export2.ts'), findsOneWidget);
  });

  testWidgets('rename refuses a name with /', (tester) async {
    await _open(tester);
    await _longPress(tester, 'export.ts');
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('files-name-field')), 'a/b.ts');
    await tester.pump();
    await tester.pump();
    expect(find.text("A name can't contain / or \\."), findsOneWidget);
  });

  testWidgets('a failed rename flashes the computer text', (tester) async {
    final port = await _open(tester);
    port.writeError = const BrowserError('failed', 'Already exists.');
    await _longPress(tester, 'export.ts');
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('files-name-field')), 'list.ts');
    await tester.pump();
    await tester.tap(find.text('Rename').last);
    await tester.pumpAndSettle();
    expect(find.text("Couldn't rename export.ts: Already exists."), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text("Couldn't rename export.ts: Already exists."), findsNothing);
  });

  testWidgets('long press → Delete confirms with the Tauri text', (tester) async {
    final port = await _open(tester);
    await _longPress(tester, 'export.ts');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Move "export.ts" to Trash?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(port.trashed, ['$_chats/export.ts']);
    expect(find.text('export.ts'), findsNothing);
  });

  testWidgets('long press → Move into a folder with the picker', (tester) async {
    final port = await _open(tester);
    await _longPress(tester, 'export.ts');
    await tester.tap(find.text('Move'));
    await tester.pumpAndSettle();
    expect(find.text('Move export.ts to folder'), findsOneWidget);
    // Moving into the folder it is in: nothing to do.
    await tester.tap(find.byKey(const ValueKey('files-move-here')));
    await tester.pumpAndSettle();
    expect(find.text('Move export.ts to folder'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('move-$_chats/components')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('files-move-here')));
    await tester.pumpAndSettle();
    expect(port.calls, contains('rename $_chats/export.ts -> $_chats/components/export.ts'));
    expect(find.text('export.ts'), findsNothing);
    expect(find.text('7 items'), findsOneWidget);
  });

  testWidgets('long press → Copy path', (tester) async {
    await _open(tester);
    await _longPress(tester, 'api.ts');
    await tester.tap(find.text('Copy path'));
    await tester.pumpAndSettle();
    expect(clipboardLog, ['$_chats/api.ts']);
    expect(find.text(BrowserTexts.pathCopied), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('+ → New file a/b.ts creates parents and opens it', (tester) async {
    final nav = RecordingNav();
    final port = await _open(tester, nav: nav);
    await tester.tap(find.byKey(const ValueKey('p7c-fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New file'));
    await tester.pumpAndSettle();
    expect(find.text('New file'), findsOneWidget); // dialog title
    await tester.enterText(find.byKey(const ValueKey('files-name-field')), 'a/b.ts');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(port.calls, contains('create_file $_chats/a/b.ts'));
    expect(nav.files, ['$_chats/a/b.ts']);
    expect(find.text('a'), findsOneWidget);
  });

  testWidgets('+ → New folder', (tester) async {
    final port = await _open(tester);
    await tester.tap(find.byKey(const ValueKey('p7c-fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('files-name-field')), 'docs');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(port.calls, contains('create_dir $_chats/docs'));
    expect(find.text('docs'), findsOneWidget);
  });

  testWidgets('+ → Upload from phone: " (1)" on the second upload, 10 MB cap', (tester) async {
    final files = [picked('photo.jpg', 2000)];
    final port = await _open(tester, picker: () async => files);
    Future<void> upload() async {
      await tester.tap(find.byKey(const ValueKey('p7c-fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upload from phone'));
      await tester.pumpAndSettle();
    }

    await upload();
    expect(find.text('Uploaded photo.jpg'), findsOneWidget);
    expect(find.text('photo.jpg'), findsOneWidget);
    await upload();
    expect(port.imported.keys, contains('$_chats/photo (1).jpg'));
    expect(find.text('photo (1).jpg'), findsOneWidget);

    files
      ..clear()
      ..add(picked('big.mov', 11 * 1024 * 1024));
    await upload();
    expect(find.text('big.mov is over 10 MB: not uploaded.'), findsOneWidget);
    expect(port.calls.where((c) => c.contains('big.mov')), isEmpty);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Select: pick two, Delete both with one confirm', (tester) async {
    final port = await _open(tester);
    await _longPress(tester, 'export.ts');
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byKey(const ValueKey('p7c-fab')), findsNothing);
    await tester.tap(find.text('privacy.ts'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Move 2 items (export.ts, privacy.ts) to Trash?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(port.trashed, unorderedEquals(['$_chats/export.ts', '$_chats/privacy.ts']));
    expect(find.text('Moved 2 items to Trash'), findsOneWidget);
    expect(find.text('2 selected'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Select: Copy paths, then back leaves the selection', (tester) async {
    await _open(tester);
    await _longPress(tester, 'api.ts');
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('list.ts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Copy paths'));
    await tester.pumpAndSettle();
    expect(clipboardLog, ['$_chats/api.ts\n$_chats/list.ts']);
    expect(find.text('2 paths copied'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('view-only: no +, long press offers Copy path and Select only', (tester) async {
    await _open(tester, port: p7cFixture(viewOnly: true));
    expect(find.byKey(const ValueKey('p7c-fab')), findsNothing);
    await _longPress(tester, 'api.ts');
    expect(find.text('Copy path'), findsOneWidget);
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Move'), findsNothing);
    expect(find.text('Delete'), findsNothing);
  });

  testWidgets('becoming view-only while open hides the +', (tester) async {
    final port = await _open(tester);
    expect(find.byKey(const ValueKey('p7c-fab')), findsOneWidget);
    port.setViewOnly(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('p7c-fab')), findsNothing);
  });

  testWidgets('⋮ → Refresh lists again; the search icon calls the search entry', (tester) async {
    final searched = <String>[];
    final nav = RecordingNav(search: (_, at) => searched.add(at.dir));
    final port = await _open(tester, nav: nav);
    final before = port.calls.where((c) => c == 'list $_chats').length;
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(port.calls.where((c) => c == 'list $_chats').length, before + 1);
    await tester.tap(find.byTooltip('Search'));
    expect(searched, [_chats]);
  });

  testWidgets('leaving the screen closes the watch', (tester) async {
    final port = await _open(tester);
    expect(port.watches, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(port.watches, isEmpty);
    unawaited(Future<void>.value());
  });
}

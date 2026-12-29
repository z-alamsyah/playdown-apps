// Wave 4 device-lane fixes in the editor:
// - W4-DEV-8: a picture / non-text file in P8 has no ☰ Outline and no ✎;
// - W4-DEV-4: system back with the Outline sheet open closes the sheet;
// - W4-DEV-1: documents follow renames / close on deletes; a file gone from
//   the computer shows why instead of a blank buffer, and a save of a stale
//   tab never quietly creates it again.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/features/editor/editor.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';

import 'fixtures.dart';

Future<void> _drain() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _logo = '$root/assets/logo.png';
const _blob = '$root/data.bin';

Widget _app(FakeEditorLink pc, Widget home) => AppScope(
  setups: [
    makeKeyed<EditorLink, String>((deps, c) => pc),
    put<PrefsStore>(MemoryPrefsStore()),
    stubWith<EditorSendTargetsCubit>((deps, f) => const []),
  ],
  child: MaterialApp(theme: buildPdTheme(), debugShowCheckedModeBanner: false, home: home),
);

Future<void> _pump(WidgetTester tester, FakeEditorLink pc, Widget home) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(412, 915);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(pc, home));
  await _settle(tester);
}

FakeEditorLink _pc() => FakeEditorLink()
  ..files[listPath] = listTs
  ..heads[listPath] = listTs;

void main() {
  group('W4-DEV-8 P8 on a picture / non-text file', () {
    testWidgets('a picture: no Outline, no Edit; ⋮ keeps Copy path and Close file', (tester) async {
      final pc = _pc()..images[_logo] = [137, 80, 78, 71];
      await _pump(tester, pc, const Scaffold(body: LiveP8Screen(computerId: 'pc', root: root, path: _logo)));
      expect(find.byKey(const ValueKey('p8-outline')), findsNothing);
      expect(find.byKey(const ValueKey('p8-edit')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('p8-more')));
      await _settle(tester);
      expect(find.text(EditorTexts.copyPath), findsOneWidget);
      expect(find.text(EditorTexts.closeFile), findsOneWidget);
      expect(find.text(EditorTexts.find), findsNothing);
      expect(find.text(EditorTexts.annotate), findsNothing);
    });

    testWidgets('a file refused as not text: no Outline, no Edit', (tester) async {
      final pc = _pc()..files[_blob] = 'a\u0000b';
      await _pump(tester, pc, const Scaffold(body: LiveP8Screen(computerId: 'pc', root: root, path: _blob)));
      expect(find.text(EditorTexts.notText), findsOneWidget);
      expect(find.byKey(const ValueKey('p8-outline')), findsNothing);
      expect(find.byKey(const ValueKey('p8-edit')), findsNothing);
      expect(find.byKey(const ValueKey('p8-more')), findsOneWidget);
    });

    testWidgets('a text file keeps exactly ☰ and ✎', (tester) async {
      await _pump(tester, _pc(), const Scaffold(body: LiveP8Screen(computerId: 'pc', root: root, path: listPath)));
      expect(find.byKey(const ValueKey('p8-outline')), findsOneWidget);
      expect(find.byKey(const ValueKey('p8-edit')), findsOneWidget);
      expect(find.byKey(const ValueKey('p8-more')), findsNothing);
    });
  });

  testWidgets('W4-DEV-4 system back with the Outline sheet open closes the sheet, not P8', (tester) async {
    await _pump(
      tester,
      _pc(),
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(body: LiveP8Screen(computerId: 'pc', root: root, path: listPath)),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('p8-outline')));
    await _settle(tester);
    expect(find.text('Outline'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1)); // a page transition, if any
    expect(find.text('Outline'), findsNothing);
    expect(find.byType(LiveP8Screen), findsOneWidget);

    // The next back leaves P8 as before.
    await tester.binding.handlePopRoute();
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1)); // the page transition
    expect(find.byType(LiveP8Screen), findsNothing);
  });

  group('W4-DEV-1 documents of renamed / deleted files', () {
    late FakeEditorLink pc;
    late EditorDocs docs;
    setUp(() {
      pc = _pc()..files['$root/a/b.ts'] = '';
      docs = EditorDocs(pc);
    });
    tearDown(() => docs.dispose());

    test('renamed: a file, and the files of a folder, move with their edits', () async {
      docs
        ..open('$root/a/b.ts', root: root)
        ..open(listPath, root: root);
      await _drain();
      docs.setContent('$root/a/b.ts', 'typed');
      docs.renamed('$root/a/b.ts', '$root/a/c.ts');
      expect(docs['$root/a/b.ts'], isNull);
      expect(docs['$root/a/c.ts']!.content, 'typed');
      expect(docs.isDirty('$root/a/c.ts'), isTrue);
      docs.renamed('$root/src', '$root/lib');
      expect(docs['$root/lib/chats/list.ts']?.path, '$root/lib/chats/list.ts');
      expect(movedPath('$root/srcx/a.ts', '$root/src', '$root/lib'), isNull);
    });

    test('closeUnder: a deleted folder closes the files inside', () async {
      docs
        ..open('$root/a/b.ts', root: root)
        ..open(listPath, root: root);
      await _drain();
      docs.closeUnder('$root/a');
      expect(docs['$root/a/b.ts'], isNull);
      expect(docs[listPath], isNotNull);
    });

    test('a clean file deleted on the computer shows "gone", not a blank buffer', () async {
      final d = docs.open('$root/a/b.ts', root: root);
      await _drain();
      expect(d.ready, isTrue);
      pc.files.remove('$root/a/b.ts');
      pc.emit('fs_change', {'paths': ['$root/a/b.ts']});
      await _drain();
      expect(d.state, DocState.failed);
      expect(d.error, EditorTexts.gone);
    });

    test('saving a stale tab of a deleted file asks first and never recreates it', () async {
      final d = docs.open('$root/a/b.ts', root: root);
      await _drain();
      docs.setContent('$root/a/b.ts', 'typed');
      pc.files.remove('$root/a/b.ts'); // deleted, no fs_change seen
      expect(await docs.save('$root/a/b.ts'), isA<SaveConflict>());
      expect(pc.files.containsKey('$root/a/b.ts'), isFalse);
      expect(pc.count('fs_write_stamped'), 0);
      expect(d.content, 'typed'); // the edits stay
      // An autosave is flagged for the screen to ask.
      docs.autosave = true;
      expect(await docs.save('$root/a/b.ts', auto: true), isA<SaveConflict>());
      expect(d.conflictPending, isTrue);
      // Replace writes it again on purpose.
      expect(await docs.resolveConflict('$root/a/b.ts', ConflictChoice.replace), isA<SaveDone>());
      expect(pc.files['$root/a/b.ts'], 'typed');
      expect(d.gone, isFalse);
    });

    test("Use the server's on a deleted file shows it is gone", () async {
      final d = docs.open('$root/a/b.ts', root: root);
      await _drain();
      docs.setContent('$root/a/b.ts', 'typed');
      pc.files.remove('$root/a/b.ts');
      expect(await docs.save('$root/a/b.ts'), isA<SaveConflict>());
      await docs.resolveConflict('$root/a/b.ts', ConflictChoice.theirs);
      expect(d.state, DocState.failed);
      expect(d.error, EditorTexts.gone);
      expect(pc.files.containsKey('$root/a/b.ts'), isFalse);
    });
  });
}

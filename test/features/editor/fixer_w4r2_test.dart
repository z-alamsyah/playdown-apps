// Wave 4 round 2 device-lane fixes in the editor:
// - W4-DEV-13: P8 on a file that failed to open (gone from the computer) has
//   no ☰ Outline and no ✎ Edit;
// - W4-DEV-10: an older desktop (no `stat`): a tab with unsaved edits of a
//   file deleted on the computer is marked gone on fs_change, so its save
//   asks first instead of creating the file again.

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

const _api = '$root/src/api.ts';

FakeEditorLink _pc({bool hasStat = true}) => FakeEditorLink(hasStat: hasStat)
  ..files[listPath] = listTs
  ..heads[listPath] = listTs
  ..files[_api] = 'export const api = 1;\n';

void main() {
  testWidgets('W4-DEV-13 P8 on a file gone from the computer: no Outline, no Edit', (tester) async {
    final pc = _pc();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        setups: [
          makeKeyed<EditorLink, String>((deps, c) => pc),
          put<PrefsStore>(MemoryPrefsStore()),
          stubWith<EditorSendTargetsCubit>((deps, f) => const []),
        ],
        child: MaterialApp(
          theme: buildPdTheme(),
          debugShowCheckedModeBanner: false,
          home: const Scaffold(body: LiveP8Screen(computerId: 'pc', root: root, path: _api)),
        ),
      ),
    );
    await _settle(tester);
    expect(find.byKey(const ValueKey('p8-outline')), findsOneWidget);
    expect(find.byKey(const ValueKey('p8-edit')), findsOneWidget);

    pc.files.remove(_api);
    pc.emit('fs_change', {
      'paths': [_api],
    });
    await _settle(tester);
    expect(find.text(EditorTexts.gone), findsOneWidget);
    expect(find.byKey(const ValueKey('p8-outline')), findsNothing);
    expect(find.byKey(const ValueKey('p8-edit')), findsNothing);
    expect(find.byKey(const ValueKey('p8-more')), findsOneWidget);

    // Back on the computer: Try again brings ☰ and ✎ back.
    pc.files[_api] = 'export const api = 2;\n';
    await tester.tap(find.text(EditorTexts.tryAgain));
    await _settle(tester);
    expect(find.byKey(const ValueKey('p8-outline')), findsOneWidget);
    expect(find.byKey(const ValueKey('p8-edit')), findsOneWidget);
  });

  test('W4-DEV-13 isTextualDoc: any failed open is not text', () {
    final d = EditorDocument(_api, root)
      ..state = DocState.failed
      ..error = EditorTexts.gone;
    expect(isTextualDoc(_api, d), isFalse);
    d.state = DocState.loading;
    expect(isTextualDoc(_api, d), isTrue);
    expect(isTextualDoc(_api, null), isTrue);
  });

  group('W4-DEV-10 a tab with unsaved edits of a file deleted on the computer', () {
    for (final hasStat in [false, true]) {
      final label = hasStat ? 'Wave 4 desktop' : 'older desktop (no stat)';

      test('$label: fs_change marks it gone; Save asks and never recreates it', () async {
        final pc = _pc(hasStat: hasStat);
        final docs = EditorDocs(pc);
        addTearDown(docs.dispose);
        final d = docs.open(_api, root: root);
        await _drain();
        docs.setContent(_api, 'typed');

        pc.files.remove(_api);
        pc.emit('fs_change', {
          'paths': [_api],
        });
        await _drain();
        expect(d.gone, isTrue);
        expect(d.ready, isTrue);
        expect(d.content, 'typed'); // the buffer is untouched

        expect(await docs.save(_api), isA<SaveConflict>());
        expect(pc.files.containsKey(_api), isFalse);
        expect(pc.count('fs_write_stamped'), 0);
        expect(d.content, 'typed');

        // Replace writes it again on purpose.
        expect(await docs.resolveConflict(_api, ConflictChoice.replace), isA<SaveDone>());
        expect(pc.files[_api], 'typed');
        expect(d.gone, isFalse);
      });
    }

    test('older desktop: a file back on the computer is no longer gone', () async {
      final pc = _pc(hasStat: false);
      final docs = EditorDocs(pc);
      addTearDown(docs.dispose);
      final d = docs.open(_api, root: root);
      await _drain();
      docs.setContent(_api, 'typed');
      pc.files.remove(_api);
      pc.emit('fs_change', {
        'paths': [_api],
      });
      await _drain();
      expect(d.gone, isTrue);

      pc.editOnComputer(_api, 'restored');
      pc.emit('fs_change', {
        'paths': [_api],
      });
      await _drain();
      expect(d.gone, isFalse);
      expect(d.content, 'typed');
      // The restored file is a newer version: the save still asks.
      expect(await docs.save(_api), isA<SaveConflict>());
      expect(pc.files[_api], 'restored');
    });

    test('offline while checking: the tab is left as it was', () async {
      final pc = _pc(hasStat: false);
      final docs = EditorDocs(pc);
      addTearDown(docs.dispose);
      final d = docs.open(_api, root: root);
      await _drain();
      docs.setContent(_api, 'typed');
      pc.online = false;
      pc.emit('fs_change', {
        'paths': [_api],
      });
      await _drain();
      expect(d.gone, isFalse);
      expect(d.content, 'typed');
    });
  });
}

// The ✕ on the file tabs of P8, and the widest a tab may get (phone and
// tablet).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/features/editor/editor.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import 'fixtures.dart';

const _a = '$root/a.ts';
const _b = '$root/b.ts';
const _folder = EditorFolder('pc', root);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// P8 on b.ts with a.ts open beside it, pushed over a "home" page.
Future<ProviderContainer> _open(WidgetTester tester) async {
  final pc = FakeEditorLink()
    ..files[_a] = 'const a = 1;'
    ..files[_b] = 'const b = 1;';
  final c = ProviderContainer(
    overrides: [
      editorLinkProvider.overrideWith((ref, _) => pc),
      prefsStoreProvider.overrideWithValue(MemoryPrefsStore()),
      editorSendTargetsProvider.overrideWith((ref, _) => const []),
    ],
  );
  addTearDown(c.dispose);
  c.read(openFilesProvider(_folder).notifier).open(_a);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(412, 915);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: buildPdTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: LiveP8Screen(computerId: 'pc', root: root, path: _b)),
              ),
            ),
            child: const Text('home'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('home'));
  await _settle(tester);
  await _settle(tester);
  expect(c.read(openFilesProvider(_folder)).paths, [_a, _b]);
  return c;
}

Finder _x(int i) => find.byKey(ValueKey('file-tab-close-$i'));
String _shown(WidgetTester tester) => tester.widget<EditorBody>(find.byType(EditorBody)).path;

void main() {
  testWidgets('P8: ✕ closes that tab; the last one goes back', (tester) async {
    final c = await _open(tester);
    expect(_shown(tester), _b);
    expect(tester.getSize(_x(0)).width, greaterThanOrEqualTo(38));
    expect(tester.getSize(_x(0)).height, greaterThanOrEqualTo(37));

    await tester.tap(_x(0)); // Not the shown one: the shown file stays.
    await _settle(tester);
    expect(c.read(openFilesProvider(_folder)).paths, [_b]);
    expect(_shown(tester), _b);

    await tester.tap(_x(0));
    await _settle(tester);
    await _settle(tester);
    expect(c.read(openFilesProvider(_folder)).paths, isEmpty);
    expect(find.byType(LiveP8Screen), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('P8: ✕ on the shown tab shows the one beside it', (tester) async {
    final c = await _open(tester);
    await tester.tap(_x(1));
    await _settle(tester);
    expect(c.read(openFilesProvider(_folder)).paths, [_a]);
    expect(_shown(tester), _a);
  });

  testWidgets('P8: ✕ on a file with unsaved edits asks first', (tester) async {
    final c = await _open(tester);
    await tester.tap(find.text('a.ts'));
    await _settle(tester);
    c.read(editorDocsProvider('pc')).replaceContent(_a, 'const a = 2;');
    await tester.tap(find.text('b.ts'));
    await _settle(tester);
    expect(_shown(tester), _b);

    await tester.tap(_x(0));
    await _settle(tester);
    expect(_shown(tester), _a, reason: 'the file asked about is shown');
    await tester.tap(find.text(EditorTexts.dirtyCancel));
    await _settle(tester);
    expect(c.read(openFilesProvider(_folder)).paths, [_a, _b]);
    expect(c.read(editorDocsProvider('pc')).isDirty(_a), isTrue);

    await tester.tap(_x(0));
    await _settle(tester);
    await tester.tap(find.text(EditorTexts.dirtyDiscard));
    await _settle(tester);
    expect(c.read(openFilesProvider(_folder)).paths, [_b]);
    expect(_shown(tester), _b);
  });

  testWidgets('a long name is cut and its ✕ stays: phone and tablet', (tester) async {
    const long = 'a very long name of a session or a file that would fill the whole strip.dart';
    final closed = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPdTheme(),
        home: Material(
          child: Column(
            children: [
              PdFileTabs(labels: const [long, 'b.ts'], selected: 0, onSelect: (_) {}, onClose: closed.add),
              PdTabStrip(
                tabs: const [
                  WorkspaceTab(kind: WorkspaceTabKind.agent, label: long, dot: Dot.run, active: true),
                  WorkspaceTab(kind: WorkspaceTabKind.file, label: long, ext: 'DART'),
                  WorkspaceTab(kind: WorkspaceTabKind.terminal, label: 'zsh'),
                ],
                onClose: closed.add,
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text(long), findsNWidgets(3));
    for (var i = 0; i < 3; i++) {
      final t = find.text(long).at(i);
      expect(tester.getSize(t).width, i == 0 ? PdFileTabs.maxLabel : 160);
      expect(tester.widget<Text>(t).overflow, TextOverflow.ellipsis);
    }
    // A short name keeps its own width.
    expect(tester.getSize(find.text('zsh')).width, lessThan(100));
    await tester.tap(_x(0));
    await tester.tap(find.descendant(of: find.byType(PdTabStrip), matching: find.byType(PdCloseGlyph)).at(1));
    expect(closed, [0, 1]);
  });
}

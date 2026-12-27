// The editor screens against a fake computer: P8 live (phone) and the
// tablet LiveEditorPane. Open, edit, save, conflict, dirty prompt, outline,
// find / replace, go to line, JSON, changes, preview, picture, annotate and
// send notes.
// Owner: W4-C (editor).

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/sync/chat_sync.dart' show ChatRef;
import 'package:playdown_mobile/features/editor/editor.dart';
import 'package:playdown_mobile/features/editor/ui/code_view.dart';
import 'package:playdown_mobile/features/editor/ui/diff_view.dart';
import 'package:playdown_mobile/features/editor/ui/edit_field.dart';
import 'package:playdown_mobile/features/editor/ui/image_view.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';

import 'fixtures.dart';

/// A 1×1 PNG.
final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class FakeChat implements NotesChat {
  FakeChat(this.why);
  final String? why;
  final sent = <String>[];

  @override
  String? send(String text) {
    sent.add(text);
    return 'c${sent.length}';
  }

  @override
  Future<String?> outcome(String cid) async => why;
}

class Env {
  Env({bool viewOnly = false}) : pc = FakeEditorLink(viewOnly: viewOnly) {
    pc
      ..files[listPath] = listTs
      ..heads[listPath] = listTs;
  }

  final FakeEditorLink pc;
  final prefs = MemoryPrefsStore();
  FakeChat chat = FakeChat(null);
  final copied = <String>[];
  late ProviderContainer container;

  static const chatRef = ChatRef('pc', 'row-1');

  Widget app(Widget child) => ProviderScope(
    overrides: [
      editorLinkProvider.overrideWith((ref, c) => pc),
      prefsStoreProvider.overrideWithValue(prefs),
      editorSendTargetsProvider.overrideWith((ref, f) => const [SendTarget(chatRef, 'Wave 2 build')]),
      editorNotesChatProvider.overrideWith((ref, c) => chat),
    ],
    child: Consumer(
      builder: (context, ref, _) {
        container = ProviderScope.containerOf(context);
        return MaterialApp(
          theme: buildPdTheme(),
          debugShowCheckedModeBanner: false,
          home: Scaffold(body: child),
        );
      },
    ),
  );

  EditorDocs get docs => container.read(editorDocsProvider('pc'));
  EditorSession session(String path) => container.read(editorSessionProvider(DocKey('pc', path)));

  Future<void> pump(WidgetTester tester, Widget child, {bool tablet = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = tablet ? const Size(1200, 900) : const Size(412, 915);
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    await tester.pumpWidget(app(child));
    await settle(tester);
  }
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Text of every RichText under [of], joined (code rows are spans).
String screenText(WidgetTester tester) => tester
    .widgetList<RichText>(find.byType(RichText))
    .map((r) => r.text.toPlainText())
    .join('\n');

Widget phone() => const LiveP8Screen(computerId: 'pc', root: root, path: listPath);

Widget pane(String path) => SizedBox(
  width: 1000,
  height: 800,
  child: LiveEditorPane(computer: 'pc', root: root, path: path),
);

void main() {
  group('P8 live (phone)', () {
    testWidgets('opens the file: title, folder line, tab, code', (tester) async {
      final e = Env();
      await e.pump(tester, phone());
      expect(find.text('list.ts'), findsWidgets);
      expect(find.text('web-app › src › chats'), findsOneWidget);
      expect(find.byType(EditorCodeView), findsOneWidget);
      expect(screenText(tester), contains('listChats'));
      // View mode keeps exactly ☰ and ✎ (the P8 golden).
      expect(find.byKey(const ValueKey('p8-outline')), findsOneWidget);
      expect(find.byKey(const ValueKey('p8-edit')), findsOneWidget);
      expect(find.byKey(const ValueKey('p8-more')), findsNothing);
      expect(e.container.read(openFilesProvider(const EditorFolder('pc', root))).paths, [listPath]);
    });

    testWidgets('✎ edits, Save writes and goes back to view mode', (tester) async {
      final e = Env();
      await e.pump(tester, phone());
      await tester.tap(find.byKey(const ValueKey('p8-edit')));
      await settle(tester);
      expect(find.byType(EditorTextField), findsOneWidget);
      expect(find.byKey(const ValueKey('editor-save')), findsOneWidget);
      expect(find.byKey(const ValueKey('p8-more')), findsOneWidget);

      e.docs.setContent(listPath, '$listTs\n// edited');
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('editor-save')));
      await settle(tester);
      expect(e.pc.files[listPath], '$listTs\n// edited');
      expect(e.docs.isDirty(listPath), isFalse);
      expect(find.byType(EditorTextField), findsNothing);
      expect(find.byKey(const ValueKey('p8-edit')), findsOneWidget);
    });

    testWidgets('a stale save asks: Replace writes mine', (tester) async {
      final e = Env();
      await e.pump(tester, phone());
      await tester.tap(find.byKey(const ValueKey('p8-edit')));
      await settle(tester);
      e.pc.editOnComputer(listPath, 'theirs');
      e.docs.setContent(listPath, 'mine');
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('editor-save')));
      await settle(tester);
      expect(find.textContaining(EditorTexts.conflictWhy), findsOneWidget);
      await tester.tap(find.text(EditorTexts.conflictReplace));
      await settle(tester);
      expect(e.pc.files[listPath], 'mine');
      expect(e.docs.isDirty(listPath), isFalse);
    });

    testWidgets("a stale save asks: Use the server's takes theirs", (tester) async {
      final e = Env();
      await e.pump(tester, phone());
      await tester.tap(find.byKey(const ValueKey('p8-edit')));
      await settle(tester);
      e.pc.editOnComputer(listPath, 'theirs');
      e.docs.setContent(listPath, 'mine');
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('editor-save')));
      await settle(tester);
      await tester.tap(find.text(EditorTexts.conflictTheirs));
      await settle(tester);
      expect(e.pc.files[listPath], 'theirs');
      expect(e.docs[listPath]!.content, 'theirs');
    });

    testWidgets('a stale save asks: Compare first shows both, keeps mine unsaved', (tester) async {
      final e = Env();
      await e.pump(tester, phone());
      await tester.tap(find.byKey(const ValueKey('p8-edit')));
      await settle(tester);
      e.pc.editOnComputer(listPath, 'theirs');
      e.docs.setContent(listPath, 'mine');
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('editor-save')));
      await settle(tester);
      await tester.tap(find.text(EditorTexts.conflictCompare));
      await settle(tester);
      expect(find.byType(EditorDiffView), findsOneWidget);
      expect(find.text('${EditorTexts.onComputer} → ${EditorTexts.yours}'), findsOneWidget);
      expect(e.pc.files[listPath], 'theirs');
      expect(e.docs.isDirty(listPath), isTrue);
      // Saving again now replaces (the stamp was taken from the computer).
      await tester.tap(find.byTooltip(EditorTexts.close));
      await settle(tester);
      expect(find.byType(EditorDiffView), findsNothing);
    });

    testWidgets('back with unsaved edits asks; Cancel stays', (tester) async {
      final e = Env();
      await e.pump(tester, phone());
      await tester.tap(find.byKey(const ValueKey('p8-edit')));
      await settle(tester);
      e.docs.setContent(listPath, 'changed');
      await settle(tester);
      await tester.tap(find.byTooltip('Back').evaluate().isEmpty ? find.byIcon(Icons.arrow_back).first : find.byTooltip('Back'));
      await settle(tester);
      expect(find.text(EditorTexts.dirtyTitle('list.ts')), findsOneWidget);
      await tester.tap(find.text(EditorTexts.dirtyCancel));
      await settle(tester);
      expect(e.docs[listPath]!.content, 'changed');
      expect(find.text(EditorTexts.dirtyTitle('list.ts')), findsNothing);
    });

    testWidgets('the Outline sheet lists symbols; a tap shows the line', (tester) async {
      final e = Env();
      await e.pump(tester, phone());
      await tester.tap(find.byKey(const ValueKey('p8-outline')));
      await settle(tester);
      expect(find.text('Outline'), findsOneWidget);
      expect(find.text('listChats'), findsOneWidget);
      expect(find.text('Exporter'), findsOneWidget);
      await tester.tap(find.text('canRead'));
      await settle(tester);
      expect(find.text('Outline'), findsNothing);
      expect(e.session(listPath).highlightLine, 12);
    });

    testWidgets('view-only: no ✎, ⋮ instead (no Annotate)', (tester) async {
      final e = Env(viewOnly: true);
      await e.pump(tester, phone());
      expect(find.byKey(const ValueKey('p8-edit')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('p8-more')));
      await settle(tester);
      expect(find.text(EditorTexts.find), findsOneWidget);
      expect(find.text(EditorTexts.annotate), findsNothing);
      expect(find.text(EditorTexts.formatJson), findsNothing);
      await tester.tap(find.text(EditorTexts.copyRelativePath));
      await settle(tester);
      expect(e.copied, ['src/chats/list.ts']);
    });

    testWidgets('the edit route form: path relative to the folder, &line=', (tester) async {
      final e = Env();
      await e.pump(tester, const LiveP8Screen(computerId: 'pc', root: root, path: 'src/chats/list.ts', line: 21));
      expect(find.text('web-app › src › chats'), findsOneWidget);
      expect(e.docs[listPath]?.ready, isTrue);
      expect(e.session(listPath).highlightLine, 21);
      expect(e.session(listPath).topLine, 21);
    });

    testWidgets('tabs switch files', (tester) async {
      final e = Env();
      e.pc.files['$root/README.md'] = '# Web app\n\nHello.';
      await e.pump(tester, phone());
      e.container.read(openFilesProvider(const EditorFolder('pc', root)).notifier).open('$root/README.md');
      await settle(tester);
      // open() made README active, but the screen shows what was tapped.
      await tester.tap(find.text('README.md'));
      await settle(tester);
      expect(find.text('web-app'), findsOneWidget);
      expect(screenText(tester), contains('Hello.'));
    });
  });

  group('LiveEditorPane (tablet)', () {
    testWidgets('find: count and Replace all', (tester) async {
      final e = Env();
      await e.pump(tester, pane(listPath), tablet: true);
      await tester.tap(find.text('Find'));
      await settle(tester);
      await tester.enterText(find.byKey(const ValueKey('editor-find-field')), 'canRead');
      await settle(tester);
      expect(find.text('1 of 3'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('editor-replace-field')), 'mayRead');
      await tester.tap(find.text('All'));
      await settle(tester);
      expect(e.docs[listPath]!.content, isNot(contains('canRead')));
      expect('mayRead'.allMatches(e.docs[listPath]!.content).length, 3);
      expect(e.docs.isDirty(listPath), isTrue);
    });

    testWidgets('go to line', (tester) async {
      final e = Env();
      await e.pump(tester, pane(listPath), tablet: true);
      await tester.tap(find.text('Go to line'));
      await settle(tester);
      await tester.enterText(find.byKey(const ValueKey('editor-goto-field')), '21');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(e.session(listPath).topLine, 21);
    });

    testWidgets('JSON: Format, already formatted, invalid', (tester) async {
      final e = Env();
      const p = '$root/package.json';
      e.pc.files[p] = '{"a":1,"b":[1,2]}';
      await e.pump(tester, pane(p), tablet: true);
      await tester.tap(find.byTooltip(EditorTexts.more));
      await settle(tester);
      await tester.tap(find.text(EditorTexts.formatJson));
      await settle(tester);
      expect(e.docs[p]!.content, '{\n  "a": 1,\n  "b": [\n    1,\n    2\n  ]\n}');
      expect(find.text(EditorTexts.jsonFormatted), findsOneWidget);

      e.docs.replaceContent(p, '{"a": 1,\n "b": }');
      await settle(tester);
      await tester.tap(find.byTooltip(EditorTexts.more));
      await settle(tester);
      await tester.tap(find.text(EditorTexts.formatJson));
      await settle(tester);
      expect(find.textContaining('Invalid JSON (line 2)'), findsOneWidget);
      expect(e.docs[p]!.content, '{"a": 1,\n "b": }');
    });

    testWidgets('Changes shows the diff against HEAD', (tester) async {
      final e = Env();
      e.pc.heads[listPath] = listTs.replaceFirst('// A page of chats the user may read.\n', '');
      await e.pump(tester, pane(listPath), tablet: true);
      await tester.tap(find.text('Changes'));
      await settle(tester);
      expect(find.byType(EditorDiffView), findsOneWidget);
      expect(screenText(tester), contains('A page of chats the user may read.'));
    });

    testWidgets('Markdown opens in Preview; Edit shows the source', (tester) async {
      final e = Env();
      const p = '$root/README.md';
      e.pc.files[p] = '# Web app\n\nSome **bold** text.';
      await e.pump(tester, pane(p), tablet: true);
      expect(find.byType(EditorTextField), findsNothing);
      expect(screenText(tester), contains('Web app'));
      expect(screenText(tester), isNot(contains('# Web app')));
      await tester.tap(find.text('Edit'));
      await settle(tester);
      expect(find.byType(EditorTextField), findsOneWidget);
    });

    testWidgets('opens at a line (search result)', (tester) async {
      final e = Env();
      await e.pump(tester, const SizedBox(width: 1000, height: 800, child: LiveEditorPane(computer: 'pc', root: root, path: listPath, line: 25)), tablet: true);
      expect(e.session(listPath).highlightLine, 25);
    });

    testWidgets('a picture shows as an image', (tester) async {
      final e = Env();
      const p = '$root/logo.png';
      e.pc.images[p] = png;
      await e.pump(tester, pane(p), tablet: true);
      expect(find.byType(EditorImageView), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('Annotate: tap a line, write a note, send it to a session', (tester) async {
      final e = Env();
      await e.pump(tester, pane(listPath), tablet: true);
      await tester.tap(find.text('Annotate'));
      await settle(tester);
      expect(find.byType(EditorCodeView), findsOneWidget);
      await tester.tap(find.textContaining('export function canRead').first);
      await settle(tester);
      await tester.enterText(find.byKey(const ValueKey('editor-note-field')), 'Explain why');
      await tester.tap(find.text(EditorTexts.noteAdd));
      await settle(tester);
      expect(find.text(EditorTexts.notesLabel(1, 1)), findsOneWidget);
      expect(find.text(EditorTexts.sendTo('Wave 2 build')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('editor-send-notes')));
      await settle(tester);
      await tester.tap(find.text('Wave 2 build').last);
      await settle(tester);
      expect(e.chat.sent, hasLength(1));
      expect(e.chat.sent.single, contains('## src/chats/list.ts'));
      expect(e.chat.sent.single, contains('1. Line 12 — "export function canRead(user, chat) {"'));
      expect(e.chat.sent.single, contains('   Explain why'));
      expect(find.text(EditorTexts.notesSent('Wave 2 build')), findsOneWidget);
      expect(e.container.read(notesStoreProvider).count('pc'), 0);
    });

    testWidgets('Edit ⇄ Annotate keeps the first visible line (W4-DEV-5)', (tester) async {
      final e = Env();
      const p = '$root/src/long.ts';
      String name(int n) => 'v${n.toString().padLeft(3, '0')}';
      e.pc.files[p] = [for (var i = 1; i <= 200; i++) 'const ${name(i)} = $i;'].join('\n');
      await e.pump(tester, pane(p), tablet: true);
      expect(find.byType(EditorTextField), findsOneWidget);
      // Outline / go to line: the field scrolls down to line 120.
      e.session(p).reveal(120);
      await settle(tester);
      final top = e.session(p).topLine;
      expect(top, greaterThan(60));

      await tester.tap(find.text('Annotate'));
      await settle(tester);
      expect(find.byType(EditorCodeView), findsOneWidget);
      expect(e.session(p).topLine, top);
      final text = screenText(tester);
      expect(text, contains('const ${name(top)} ='));
      expect(text, isNot(contains('const ${name(1)} =')));
      // A tap where the first visible row is notes that line, not line 15.
      final row = find.textContaining('const ${name(top)} =').first;
      await tester.tap(row);
      await settle(tester);
      expect(find.text(EditorTexts.noteLabel(top)), findsOneWidget);
      await tester.tap(find.text(EditorTexts.noteCancel));
      await settle(tester);

      await tester.tap(find.text('Annotate'));
      await settle(tester);
      expect(find.byType(EditorTextField), findsOneWidget);
      final vertical = tester
          .stateList<ScrollableState>(find.descendant(of: find.byType(EditorTextField), matching: find.byType(Scrollable)))
          .firstWhere((s) => s.position.axis == Axis.vertical);
      expect(vertical.position.pixels, greaterThan(0));
      expect(e.session(p).topLine, top);
    });

    testWidgets('a busy session keeps the notes', (tester) async {
      final e = Env()..chat = FakeChat('busy');
      await e.pump(tester, pane(listPath), tablet: true);
      await e.container.read(notesStoreProvider).add('pc', listPath, line: 3, quote: 'x', text: 'y');
      await tester.tap(find.text('Annotate'));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('editor-send-notes')));
      await settle(tester);
      await tester.tap(find.text('Wave 2 build').last);
      await settle(tester);
      expect(find.text(EditorTexts.notesBusy('Wave 2 build')), findsOneWidget);
      expect(e.container.read(notesStoreProvider).count('pc'), 1);
    });

    testWidgets('Save is enabled only when dirty and writes the file', (tester) async {
      final e = Env();
      await e.pump(tester, pane(listPath), tablet: true);
      final save = find.byKey(const ValueKey('editor-save'));
      await tester.tap(save);
      await settle(tester);
      expect(e.pc.count('fs_write_stamped'), 0);
      e.docs.setContent(listPath, 'new text');
      await settle(tester);
      await tester.tap(save);
      await settle(tester);
      expect(e.pc.files[listPath], 'new text');
    });

    testWidgets('closing a dirty tab asks: Don\'t save drops the edits', (tester) async {
      final e = Env();
      late WidgetRef wref;
      late BuildContext ctx;
      await e.pump(
        tester,
        Consumer(builder: (context, ref, _) {
          wref = ref;
          ctx = context;
          return pane(listPath);
        }),
        tablet: true,
      );
      e.docs.setContent(listPath, 'unsaved');
      await settle(tester);
      // ignore: use_build_context_synchronously
      final closing = confirmCloseEditorTab(ctx, wref, computer: 'pc', root: root, path: listPath);
      await settle(tester);
      expect(find.text(EditorTexts.dirtyTitle('list.ts')), findsOneWidget);
      await tester.tap(find.text(EditorTexts.dirtyDiscard));
      await settle(tester);
      expect(await closing, isTrue);
      expect(e.docs[listPath], isNull);
      expect(e.pc.files[listPath], listTs);
    });
  });
}

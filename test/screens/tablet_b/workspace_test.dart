// Interaction tests for the tablet folder workspace (T3 family): rail
// toggles, side panels, tabs, files, editor and toasts really work.
// Owner: tablet_b screen builder.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/features/meters/meters.dart' show LiveMetersPanel;
import 'package:playdown_mobile/screens/tablet_b/t3.dart';
import 'package:playdown_mobile/screens/tablet_b/t3b.dart';
import 'package:playdown_mobile/screens/tablet_b/t3c.dart';
import 'package:playdown_mobile/screens/tablet_b/t3e.dart';
import 'package:playdown_mobile/screens/tablet_b/t4.dart';
import 'package:playdown_mobile/screens/tablet_b/widgets/code_lines.dart';
import 'package:playdown_mobile/screens/tablet_b/widgets/glyphs.dart';
import 'package:playdown_mobile/screens/tablet_b/widgets/panes.dart';
import 'package:playdown_mobile/screens/tablet_b/widgets/side_panels.dart';
import 'package:playdown_mobile/screens/tablet_b/widgets/toast.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../../support/frames.dart';
import '../../support/golden.dart';

Future<void> _pump(WidgetTester t, Widget screen, {bool settle = true}) async {
  t.view.physicalSize = const Size(1160, 700);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(pdTestApp(screen, mediaQuery: FrameMetrics.tablet.mediaQuery().copyWith(size: const Size(1160, 700))));
  if (settle) await t.pumpAndSettle();
}

Finder _rail(String label) => find.descendant(of: find.byType(PdRail), matching: find.text(label));

void main() {
  testWidgets('Split toggles a second panel and back', (t) async {
    await _pump(t, const T3Screen());
    expect(find.byType(PdTabStrip), findsOneWidget);
    await t.tap(_rail('Split'));
    await t.pumpAndSettle();
    expect(find.byType(PdTabStrip), findsNWidgets(2));
    expect(find.byType(TerminalPane), findsOneWidget); // pnpm dev moved right
    await t.tap(_rail('Split'));
    await t.pumpAndSettle();
    expect(find.byType(PdTabStrip), findsOneWidget);
  });

  testWidgets('Hide bar hides the folder bar and reads Show bar', (t) async {
    await _pump(t, const T3Screen());
    expect(find.byType(PdFolderBar), findsOneWidget);
    await t.tap(_rail('Hide bar'));
    await t.pumpAndSettle();
    expect(find.byType(PdFolderBar), findsNothing);
    expect(_rail('Show bar'), findsOneWidget);
    await t.tap(_rail('Show bar'));
    await t.pumpAndSettle();
    expect(find.byType(PdFolderBar), findsOneWidget);
  });

  testWidgets('Side panel items select and deselect', (t) async {
    await _pump(t, const T3Screen());
    expect(find.byType(FilesPanel), findsOneWidget);
    await t.tap(_rail('Files'));
    await t.pumpAndSettle();
    expect(find.byType(FilesPanel), findsNothing);
    await t.tap(_rail('Meters'));
    await t.pumpAndSettle();
    expect(find.byType(LiveMetersPanel), findsOneWidget);
    await t.tap(_rail('Outline'));
    await t.pumpAndSettle();
    expect(find.byType(OutlinePanel), findsOneWidget);
    await t.tap(_rail('Search'));
    await t.pumpAndSettle();
    expect(find.byType(SearchPanel), findsOneWidget);
  });

  testWidgets('Tree opens a file tab; tabs select and close', (t) async {
    await _pump(t, const T3Screen());
    await t.tap(find.descendant(of: find.byType(FilesPanel), matching: find.text('README.md')));
    await t.pumpAndSettle();
    expect(find.byType(EditorPane), findsOneWidget);
    expect(find.text('web-app'), findsWidgets); // README preview heading
    final strip = find.byType(PdTabStrip);
    await t.tap(find.descendant(of: strip, matching: find.text('Wave 2 build')));
    await t.pumpAndSettle();
    expect(find.byType(ChatPane), findsOneWidget);
    final before = find.descendant(of: strip, matching: find.byType(PdWorkspaceTabView)).evaluate().length;
    // A session tab asks Keep running / Stop session first (T0).
    await t.tap(find.descendant(of: strip, matching: find.byType(PdCloseGlyph)).first);
    await t.pumpAndSettle();
    expect(find.text('Close "Wave 2 build"?'), findsOneWidget);
    await t.tap(find.text('Keep running'));
    await t.pumpAndSettle();
    expect(find.descendant(of: strip, matching: find.byType(PdWorkspaceTabView)).evaluate().length, before - 1);
  });

  testWidgets('Editor: Save clears the unsaved dot, Find toggles the bar', (t) async {
    await _pump(t, const T3bScreen());
    expect(find.byType(PdFindBar), findsOneWidget);
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    // ● is drawn as a 9px dot instead of ✕; after Save every tab has ✕.
    final strip = find.byType(PdTabStrip);
    expect(find.descendant(of: strip, matching: find.byType(PdCloseGlyph)), findsNWidgets(5));
    await t.tap(find.text('Find'));
    await t.pumpAndSettle();
    expect(find.byType(PdFindBar), findsNothing);
    expect(find.byType(WsSendBar), findsOneWidget);
    await t.tap(find.text('Clear'));
    await t.pumpAndSettle();
    expect(find.byType(WsSendBar), findsNothing);
  });

  testWidgets('Annotate: tapping a line adds a note; Send goes to the agent tab', (t) async {
    await _pump(t, const T3bScreen());
    expect(find.text('2 notes in 1 file'), findsOneWidget);
    await t.tap(find.text('// Members only: a private chat is never listed.'));
    await t.pumpAndSettle();
    expect(find.text('3 notes in 1 file'), findsOneWidget);
    expect(find.textContaining('Note · line 52', findRichText: true), findsOneWidget);
    await t.tap(find.text('Send to Wave 2 build ▾'));
    await t.pumpAndSettle();
    expect(find.byType(ChatPane), findsOneWidget);
    expect(find.byType(EditorPane), findsNothing);
  });

  testWidgets('Editor tools: Annotate off hides the send bar, Go to line and Changes toggle', (t) async {
    await _pump(t, const T3bScreen());
    await t.tap(find.text('Annotate'));
    await t.pumpAndSettle();
    expect(find.byType(WsSendBar), findsNothing);
    await t.tap(find.text('Go to line'));
    await t.pumpAndSettle();
    expect(find.byType(PdFindBar), findsNothing); // Go to line replaces Find
    expect(find.byType(TextField), findsOneWidget);
    await t.tap(find.text('Changes'));
    await t.pumpAndSettle();
    final changes = t.widget<WsToolButton>(find.widgetWithText(WsToolButton, 'Changes'));
    expect(changes.on, isTrue);
  });

  testWidgets('Edit / Preview switch the README between code and Markdown', (t) async {
    await _pump(t, const T3cScreen());
    expect(find.byType(MarkdownView), findsOneWidget);
    await t.tap(find.text('Edit'));
    await t.pumpAndSettle();
    expect(find.byType(MarkdownView), findsNothing);
    expect(find.byType(CodeLines), findsOneWidget);
    // The narrow right panel shows the tools as icons; Find and Go to line work.
    Finder tool(String label) => find.byWidgetPredicate((w) => w is WsToolButton && w.label == label);
    expect(t.widget<WsToolButton>(tool('Find')).compact, isTrue);
    await t.tap(tool('Find'));
    await t.pumpAndSettle();
    expect(find.byType(PdFindBar), findsOneWidget);
    await t.tap(tool('Go to line'));
    await t.pumpAndSettle();
    expect(find.byType(PdFindBar), findsNothing);
    await t.tap(find.text('Preview'));
    await t.pumpAndSettle();
    expect(find.byType(MarkdownView), findsOneWidget);
  });

  testWidgets('Split off in T3c moves the right tabs into one panel', (t) async {
    await _pump(t, const T3cScreen());
    expect(find.byType(PdTabStrip), findsNWidgets(2));
    await t.tap(_rail('Split'));
    await t.pumpAndSettle();
    expect(find.byType(PdTabStrip), findsOneWidget);
    final strip = find.byType(PdTabStrip);
    for (final label in ['Wave 2 build', 'README.md', 'list.ts', 'pnpm dev']) {
      expect(find.descendant(of: strip, matching: find.text(label)), findsOneWidget);
    }
  });

  testWidgets('"+" in the tab list opens New session / Open file', (t) async {
    await _pump(t, const T3Screen());
    final strip = find.byType(PdTabStrip);
    await t.tap(find.descendant(of: strip, matching: find.byIcon(PdIcons.plus)));
    await t.pumpAndSettle();
    expect(find.text('Open file'), findsOneWidget);
    await t.tap(find.text('New session'));
    await t.pumpAndSettle();
    expect(find.descendant(of: strip, matching: find.text('New session')), findsOneWidget);
  });

  testWidgets('T4 terminal keys: arrows are icons, Meters closes on a second tap', (t) async {
    await _pump(t, const T4Screen());
    expect(find.byType(WsKeyButton), findsNWidgets(6));
    expect(find.byIcon(PdIcons.up), findsWidgets);
    expect(find.byType(LiveMetersPanel), findsOneWidget);
    await t.tap(_rail('Meters'));
    await t.pumpAndSettle();
    expect(find.byType(LiveMetersPanel), findsNothing);
  });

  testWidgets('A file opened in a narrow split panel (side panel open) lays out', (t) async {
    await _pump(t, const T4Screen());
    await t.tap(_rail('Files'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(FilesPanel), matching: find.text('list.ts')));
    await t.pumpAndSettle();
    expect(find.byType(EditorPane), findsOneWidget);
    Finder tool(String label) => find.byWidgetPredicate((w) => w is WsToolButton && w.label == label);
    await t.tap(tool('Annotate'));
    await t.pumpAndSettle();
    await t.tap(tool('Find'));
    await t.pumpAndSettle();
    expect(find.byType(PdFindBar), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Toast ✕ closes the needs-you toast', (t) async {
    await _pump(t, const T3eScreen(liveToasts: false));
    final toast = find.ancestor(of: find.text('Release notes needs you'), matching: find.byType(WsToast));
    await t.tap(find.descendant(of: toast, matching: find.byType(PdCloseGlyph)));
    await t.pumpAndSettle();
    expect(find.text('Release notes needs you'), findsNothing);
    expect(find.text('api tests finished'), findsOneWidget);
  });

  group('navigation', () {
    Future<GoRouter> pumpRouted(WidgetTester t, Widget screen) async {
      t.view.physicalSize = const Size(1160, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      Widget page(String name) => Scaffold(body: Center(child: Text('page:$name')));
      final router = GoRouter(initialLocation: '/t/folder/web-app', routes: [
        GoRoute(path: '/t', builder: (_, _) => page('home'), routes: [
          GoRoute(path: 'folder/:fid', builder: (_, s) => s.pathParameters['fid'] == 'web-app' ? screen : page('folder:${s.pathParameters['fid']}')),
          GoRoute(path: 'computers', builder: (_, _) => page('computers')),
          GoRoute(path: 'settings', builder: (_, _) => page('settings')),
        ]),
      ]);
      addTearDown(router.dispose);
      await t.pumpWidget(AppScope(
        child: MaterialApp.router(
          theme: buildPdTheme(),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: FrameMetrics.tablet.mediaQuery().copyWith(size: const Size(1160, 700)),
            child: child!,
          ),
        ),
      ));
      await t.pumpAndSettle();
      return router;
    }

    for (final (label, target) in [('Sessions', 'home'), ('Computers', 'computers'), ('Settings', 'settings')]) {
      testWidgets('rail $label', (t) async {
        await pumpRouted(t, const T3Screen());
        await t.tap(_rail(label));
        await t.pumpAndSettle();
        expect(find.text('page:$target'), findsOneWidget);
      });
    }

    testWidgets('folder tab opens that folder', (t) async {
      await pumpRouted(t, const T3Screen());
      await t.tap(find.descendant(of: find.byType(PdFolderBar), matching: find.text('playdown')));
      await t.pumpAndSettle();
      expect(find.text('page:folder:playdown'), findsOneWidget);
    });

    testWidgets('tapping a toast opens its folder', (t) async {
      await pumpRouted(t, const T3eScreen(liveToasts: false));
      await t.tap(find.text('Release notes needs you'));
      await t.pumpAndSettle();
      expect(find.text('page:folder:playdown'), findsOneWidget);
    });
  });

  testWidgets('Toasts: finished closes itself after 4 s, needs-you stays', (t) async {
    await _pump(t, const T3eScreen(), settle: false);
    expect(find.text('api tests finished'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(find.text('api tests finished'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.text('api tests finished'), findsNothing);
    expect(find.text('Release notes needs you'), findsOneWidget);
  });
}

// W4-D search UI: phone page (P7 Search contents, P7c 🔍 names + contents),
// tablet rail panel (Find file / Search in files), quick open dialog.
// Acceptance (FILE-4): a word lists hits grouped per file; a tap opens at the
// line; quick open "lis" finds list.ts.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/features/search/search.dart';

import 'support.dart';

Widget _host(SearchSource src, Widget child, {Size size = const Size(360, 760)}) => AppScope(
  setups: [put<SearchSource>(src)],
  child: MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size, padding: const EdgeInsets.only(top: 30, bottom: 18)),
      child: Scaffold(body: child),
    ),
  ),
);

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('search-field')), text);
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 210));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('P7 Search: hits grouped per file, tap opens at the 1-based line', (tester) async {
    final src = MemorySearchSource(fakeProject());
    final opened = <SearchTarget>[];
    await tester.pumpWidget(_host(
      src,
      PhoneSearchPage(
        computerId: 'mac',
        root: fakeRoot,
        computerName: 'Office Mac',
        onOpen: opened.add,
      ),
    ));
    expect(find.text(SearchTexts.title), findsOneWidget);
    expect(find.text('Office Mac · proj'), findsOneWidget);
    expect(find.text(SearchTexts.searchInFiles), findsOneWidget);

    await _type(tester, 'build');
    expect(find.text(SearchTexts.searching), findsOneWidget);
    expect(src.calls.where((c) => c.startsWith('search:')), isEmpty, reason: 'debounced');
    await _settle(tester);
    expect(src.calls.where((c) => c.startsWith('search:')).toList(), ['search:build']);
    expect(find.text(SearchTexts.searching), findsNothing);

    // Groups: README.md (1), build.md (2, folder docs/notes), package.json (1)
    expect(find.byType(SearchGroupHeader), findsNWidgets(3));
    expect(find.text('build.md'), findsOneWidget);
    expect(find.text('docs/notes'), findsOneWidget);
    expect(find.byType(SearchHitRow), findsNWidgets(4));
    expect(find.text('2'), findsWidgets); // count of build.md and a line number
    // No name search in contents mode.
    expect(find.byType(QuickOpenRow), findsNothing);
    expect(src.calls.where((c) => c.startsWith('files:')), isEmpty);

    await tester.tap(find.byKey(ValueKey('hit:$fakeRoot/docs/notes/build.md:1')));
    expect(opened.single, const SearchTarget(path: '$fakeRoot/docs/notes/build.md', rel: 'docs/notes/build.md', line: 2));
    expect(opened.single.rel, 'docs/notes/build.md');

    // Enter opens the first hit.
    await tester.testTextInput.receiveAction(TextInputAction.search);
    expect(opened.last.path, '$fakeRoot/README.md');
    expect(opened.last.line, 3);
  });

  testWidgets('no results, error with Try again, clear', (tester) async {
    final src = MemorySearchSource(fakeProject());
    await tester.pumpWidget(_host(src, PhoneSearchPage(computerId: 'mac', root: fakeRoot, onOpen: (_) {})));
    await _type(tester, 'zzzz');
    await _settle(tester);
    expect(find.text(SearchTexts.noResults), findsOneWidget);

    src.failSearch = 'outside the folders open in Playdown';
    await _type(tester, 'build');
    await _settle(tester);
    expect(find.text(SearchTexts.searchFailed('outside the folders open in Playdown')), findsOneWidget);
    src.failSearch = null;
    await tester.tap(find.text(SearchTexts.tryAgain));
    await tester.pump();
    await tester.pump();
    expect(find.byType(SearchHitRow), findsNWidgets(4));

    await tester.tap(find.byKey(const ValueKey('search-clear')));
    await tester.pump();
    expect(find.byType(SearchHitRow), findsNothing);
    expect(find.byKey(const ValueKey('search-clear')), findsNothing);
  });

  testWidgets('500 cap note', (tester) async {
    final src = MemorySearchSource({'/r/a.txt': List.filled(700, 'hit').join('\n')});
    await tester.pumpWidget(_host(src, PhoneSearchPage(computerId: 'mac', root: '/r', onOpen: (_) {})));
    await _type(tester, 'hit');
    await _settle(tester);
    await tester.dragUntilVisible(
      find.text(SearchTexts.capped),
      find.byKey(const ValueKey('search-results')),
      const Offset(0, -2000),
    );
    expect(find.text(SearchTexts.capped), findsOneWidget);
  });

  testWidgets('P7c 🔍: Files and In files sections, Show all', (tester) async {
    final files = {
      for (var i = 0; i < 7; i++) '$fakeRoot/src/build$i.ts': 'x',
      '$fakeRoot/docs/notes/build.md': 'Build notes',
    };
    final src = MemorySearchSource(files);
    final opened = <SearchTarget>[];
    await tester.pumpWidget(_host(
      src,
      PhoneSearchPage(computerId: 'mac', root: fakeRoot, mode: SearchMode.all, onOpen: opened.add),
    ));
    expect(find.text(SearchTexts.searchNamesAndContents), findsOneWidget);
    // Empty query: no name list yet.
    expect(find.byType(QuickOpenRow), findsNothing);
    await _type(tester, 'build');
    await _settle(tester);
    expect(find.text(SearchTexts.sectionFiles), findsOneWidget);
    expect(find.text(SearchTexts.sectionInFiles), findsOneWidget);
    expect(find.byType(QuickOpenRow), findsNWidgets(5));
    await tester.tap(find.text(SearchTexts.showAll));
    await tester.pump();
    expect(find.byType(QuickOpenRow), findsNWidgets(8));
    expect(find.text(SearchTexts.showLess), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('name:$fakeRoot/docs/notes/build.md')));
    expect(opened.single, const SearchTarget(path: '$fakeRoot/docs/notes/build.md', rel: 'docs/notes/build.md'));
    expect(opened.single.line, isNull);
  });

  testWidgets('tablet panel: Find file "lis" → list.ts, switch keeps text, open at line', (tester) async {
    final src = MemorySearchSource(fakeProject());
    final opened = <SearchTarget>[];
    await tester.pumpWidget(_host(
      src,
      SizedBox(
        width: 230,
        child: LiveSearchPanel(
          computerId: 'mac',
          root: fakeRoot,
          initialMode: SearchPanelMode.files,
          onOpen: opened.add,
        ),
      ),
      size: const Size(1180, 720),
    ));
    await tester.pump();
    expect(find.text(SearchTexts.panelHeader), findsOneWidget);
    expect(find.text(SearchTexts.findFile), findsOneWidget);
    // Empty: the first files in tree order.
    expect(find.byType(QuickOpenRow), findsNWidgets(6));
    await _type(tester, 'lis');
    final first = tester.widget<QuickOpenRow>(find.byType(QuickOpenRow).first);
    expect(first.file.rel, 'src/list.ts');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    expect(opened.single.rel, 'src/list.ts');

    // Switch to Search in files: same text, searched.
    await tester.tap(find.text(SearchTexts.modeInFiles));
    await tester.pump();
    expect(find.text('lis'), findsOneWidget);
    await _type(tester, 'canread');
    await _settle(tester);
    expect(find.byType(SearchHitRow), findsOneWidget);
    await tester.tap(find.byType(SearchHitRow));
    expect(opened.last, const SearchTarget(path: '$fakeRoot/src/list.ts', rel: 'src/list.ts', line: 7));
  });

  testWidgets('file list: loading, error + Try again, truncated, refresh on change', (tester) async {
    final src = MemorySearchSource(fakeProject(), truncated: true)..failList = 'not connected to the computer';
    await tester.pumpWidget(_host(
      src,
      SizedBox(
        width: 230,
        child: LiveSearchPanel(computerId: 'mac', root: fakeRoot, initialMode: SearchPanelMode.files, onOpen: (_) {}),
      ),
      size: const Size(1180, 720),
    ));
    expect(find.text(SearchTexts.loadingFiles), findsOneWidget);
    await tester.pump();
    expect(find.text(SearchTexts.cantShowFolder('not connected to the computer')), findsOneWidget);
    src.failList = null;
    await tester.tap(find.text(SearchTexts.tryAgain));
    await tester.pump();
    await tester.pump();
    expect(find.byType(QuickOpenRow), findsNWidgets(6));
    expect(find.text(SearchTexts.truncated), findsOneWidget);
    expect(src.calls.where((c) => c.startsWith('files:')).length, 2);

    // A new file on the computer: re-read 150 ms after the change.
    src.contents['$fakeRoot/src/new.ts'] = '';
    src.changed();
    await tester.pump(const Duration(milliseconds: 100));
    expect(src.calls.where((c) => c.startsWith('files:')).length, 2);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(src.calls.where((c) => c.startsWith('files:')).length, 3);
    expect(find.byType(QuickOpenRow), findsNWidgets(7));
  });

  testWidgets('no files match', (tester) async {
    final src = MemorySearchSource(fakeProject());
    await tester.pumpWidget(_host(
      src,
      SizedBox(
        width: 230,
        child: LiveSearchPanel(computerId: 'mac', root: fakeRoot, initialMode: SearchPanelMode.files, onOpen: (_) {}),
      ),
      size: const Size(1180, 720),
    ));
    await tester.pump();
    await _type(tester, 'qqqq');
    expect(find.text(SearchTexts.noFilesMatch), findsOneWidget);
  });

  testWidgets('quick open dialog returns the chosen file', (tester) async {
    final src = MemorySearchSource(fakeProject());
    SearchTarget? got;
    var done = false;
    await tester.pumpWidget(_host(
      src,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            got = await showQuickOpen(context, computerId: 'mac', root: fakeRoot);
            done = true;
          },
          child: const Text('go'),
        ),
      ),
      size: const Size(1180, 720),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text(SearchTexts.openFile), findsOneWidget);
    expect(find.text(SearchTexts.searchByName), findsOneWidget);
    await _type(tester, 'lis');
    await tester.tap(find.byType(QuickOpenRow).first);
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(got?.rel, 'src/list.ts');
    expect(got?.line, isNull);
  });
}

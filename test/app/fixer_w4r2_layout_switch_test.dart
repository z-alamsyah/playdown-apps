// Wave 4 round 2 fixes for the phone -> tablet layout switch:
// - W4-DEV-12: the search page keeps its typed text in its location (`q`),
//   and the tablet Search panel opens with that text and its results.
// - W4-DEV-11: P8 maps to the tablet folder with that file as the active
//   tab (`?file=[&line=]`).

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/features/computers/data/cubits.dart';
import 'package:playdown_mobile/features/editor/editor.dart';
import 'package:playdown_mobile/features/files/ui/files_cubits.dart' show FilesRoutes;
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/search/search.dart';
import 'package:playdown_mobile/screens/tablet_b/t3.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../features/editor/fixtures.dart' show FakeEditorLink;
import '../screens/tablet_b/w2d_support.dart';

const _phone = Size(360, 760);

GoRouter _router(WidgetTester t) => GoRouter.of(t.element(find.byType(Navigator).first));

/// The location of the page on top (a pushed page's own location).
String _topLocation(WidgetTester t) {
  final current = _router(t).routerDelegate.currentConfiguration;
  return topLocationOf(current, current.uri).toString();
}

Future<void> _pumpPhone(WidgetTester t, String location, List<Setup> overrides) async {
  t.view.physicalSize = _phone;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(AppScope(
    setups: [put<ComputerStore>(JsonComputerStore.memory()), ...overrides],
    child: PlaydownApp(initialLocation: location),
  ));
  await t.pumpAndSettle();
}

Future<void> _toTablet(WidgetTester t) async {
  t.view.physicalSize = tabletSize;
  await t.pumpAndSettle();
  await t.pump(const Duration(milliseconds: 500)); // search debounce
  await t.pumpAndSettle();
}

/// Label of the active tab of the first tab strip.
String? _activeLabel(WidgetTester t) {
  for (final tab in t.widget<PdTabStrip>(find.byType(PdTabStrip).first).tabs) {
    if (tab.active) return tab.label;
  }
  return null;
}

void main() {
  test('P8 and the search page map to the folder with the file / the text', () {
    expect(
      phoneToTablet(Uri.parse(FilesRoutes.edit('office', officeRoot, 'src/api.ts'))),
      Routes.tFolderOf('office', officeRoot, file: 'src/api.ts'),
    );
    expect(
      phoneToTablet(Uri.parse('${FilesRoutes.edit('office', officeRoot, 'src/api.ts')}&line=12')),
      Routes.tFolderOf('office', officeRoot, file: 'src/api.ts', line: 12),
    );
    expect(
      Routes.tFolderOf('office', officeRoot, file: 'src/api.ts', line: 12),
      '/t/folder/office/${Uri.encodeComponent(officeRoot)}?file=src%2Fapi.ts&line=12',
    );
    expect(
      phoneToTablet(Uri.parse(SearchRoutes.page('office', officeRoot, query: 'can Read'))),
      Routes.tFolderOf('office', officeRoot, panel: Routes.tPanelSearch, query: 'can Read'),
    );
    expect(
      phoneToTablet(Uri.parse(SearchRoutes.page('office', officeRoot, mode: SearchMode.names, query: 'api'))),
      Routes.tFolderOf('office', officeRoot, panel: Routes.tPanelFindFile, query: 'api'),
    );
  });

  testWidgets('W4-DEV-12: the typed search text goes into the location and on to the tablet panel', (t) async {
    final source = MemorySearchSource({
      '$officeRoot/src/list.ts': 'export const canRead = 1;\n',
      '$officeRoot/src/other.ts': 'nothing here\n',
    });
    await _pumpPhone(t, Routes.computer('office'), [
      ...liveOverrides(twoComputers()),
      put<SearchSource>(source),
    ]);
    unawaited(_router(t).push(SearchRoutes.page('office', officeRoot)));
    await t.pumpAndSettle();
    final field = find.descendant(of: find.byType(PhoneSearchPage), matching: find.byType(TextField));
    await t.enterText(field, 'canRead');
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(_topLocation(t), SearchRoutes.page('office', officeRoot, query: 'canRead'));
    // Same page: the field kept its text (no new page, no reset).
    expect(t.widget<TextField>(field).controller!.text, 'canRead');

    await _toTablet(t);
    expect(_router(t).routerDelegate.currentConfiguration.uri.toString(),
        Routes.tFolderOf('office', officeRoot, panel: Routes.tPanelSearch, query: 'canRead'));
    final t3 = t.widget<T3Screen>(find.byType(T3Screen));
    expect(t3.query, 'canRead');
    final panelField = find.descendant(of: find.byType(LiveSearchPanel), matching: find.byType(TextField));
    expect(t.widget<TextField>(panelField).controller!.text, 'canRead');
    // Its results are shown (the hit's file).
    expect(find.descendant(of: find.byType(LiveSearchPanel), matching: find.textContaining('list.ts')), findsWidgets);
  });

  testWidgets('W4-DEV-11: P8 turns into the tablet folder with its file as the active tab', (t) async {
    const api = '$officeRoot/src/api.ts';
    const list = '$officeRoot/src/list.ts';
    final pc = FakeEditorLink()
      ..files[api] = 'export const api = 1;\n'
      ..files[list] = 'export const list = 1;\n';
    final prefs = MemoryPrefsStore();
    await _pumpPhone(t, Routes.computer('office'), [
      ...liveOverrides(twoComputers(), prefs: prefs),
      makeKeyed<EditorLink, String>((deps, c) => pc),
      stubWith<EditorSendTargetsCubit>((deps, f) => const []),
    ]);
    // Another file was open before (it must not stay the active tab).
    unawaited(_router(t).push(FilesRoutes.edit('office', officeRoot, 'src/list.ts')));
    await t.pumpAndSettle();
    _router(t).pop();
    await t.pumpAndSettle();
    unawaited(_router(t).push(FilesRoutes.edit('office', officeRoot, 'src/api.ts')));
    await t.pumpAndSettle();

    await _toTablet(t);
    expect(_router(t).routerDelegate.currentConfiguration.uri.toString(),
        Routes.tFolderOf('office', officeRoot, file: 'src/api.ts'));
    final t3 = t.widget<T3Screen>(find.byType(T3Screen));
    expect(t3.file, 'src/api.ts');
    expect(_activeLabel(t), 'api.ts');
    final editor = t.widget<LiveEditorPane>(find.byType(LiveEditorPane));
    expect(editor.path, api);
  });
}

// Wave 4 final re-test (device lane), W4-DEV-11 leftover: when the tablet
// folder already has a kept tab order (it was shown on the tablet before),
// the file P8 had open must stay next to its neighbour, not move to the end
// of the strip where it is out of sight.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/features/editor/editor.dart';
import 'package:playdown_mobile/features/files/ui/files_cubits.dart' show FilesRoutes;
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/sessions.dart';
import 'package:playdown_mobile/screens/tablet_b/workspace.dart' show fileOrderId, liveSessionTabId;
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../features/editor/fixtures.dart' show FakeEditorLink;
import '../screens/tablet_b/w2d_support.dart';

GoRouter _router(WidgetTester t) => GoRouter.of(t.element(find.byType(Navigator).first));

void main() {
  testWidgets('W4-DEV-11: with a kept tab order, the P8 file tab stays after its neighbour', (t) async {
    const api = '$officeRoot/src/api.ts';
    const list = '$officeRoot/src/list.ts';
    final pc = FakeEditorLink()
      ..files[api] = 'export const api = 1;\n'
      ..files[list] = 'export const list = 1;\n';
    final prefs = MemoryPrefsStore();
    t.view.physicalSize = const Size(360, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(AppScope(
      setups: [
        ...liveOverrides(twoComputers(), prefs: prefs),
        makeKeyed<EditorLink, String>((deps, c) => pc),
        stubWith<EditorSendTargetsCubit>((deps, f) => const []),
      ],
      child: PlaydownApp(initialLocation: Routes.computer('office')),
    ));
    await t.pumpAndSettle();
    // The folder was on the tablet before: its kept order has list.ts and
    // the sessions, not api.ts.
    await containerOf(t).read<SessionsLocal>().setTabOrder(FolderKey('office', officeRoot), [
      fileOrderId(list),
      for (final id in ['t1', 'c1', 't2']) liveSessionTabId(id),
    ]);
    unawaited(_router(t).push(FilesRoutes.edit('office', officeRoot, 'src/list.ts')));
    await t.pumpAndSettle();
    _router(t).pop();
    await t.pumpAndSettle();
    unawaited(_router(t).push(FilesRoutes.edit('office', officeRoot, 'src/api.ts')));
    await t.pumpAndSettle();

    t.view.physicalSize = tabletSize;
    await t.pumpAndSettle();

    final tabs = t.widget<PdTabStrip>(find.byType(PdTabStrip).first).tabs;
    final labels = [for (final x in tabs) x.label];
    final iList = labels.indexOf('list.ts'), iApi = labels.indexOf('api.ts');
    expect(iList, isNonNegative, reason: '$labels');
    expect(iApi, iList + 1, reason: 'api.ts must follow list.ts, not go to the end: $labels');
    expect(tabs[iApi].active, isTrue);
  });
}

// W4-DEV-3: a phone -> tablet layout switch maps the top-most page (the
// pushed P7c / P8 / search page), not the base location under it (P7).

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/app.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/features/computers/data/cubits.dart';
import 'package:playdown_mobile/features/search/search.dart';
import 'package:playdown_mobile/screens/tablet_b/t3.dart';

import '../screens/tablet_b/w2d_support.dart';

const _phone = Size(360, 760);

GoRouter _router(WidgetTester t) => GoRouter.of(t.element(find.byType(Navigator).first));

Future<void> _pumpPhone(WidgetTester t, String location, [List<Setup> overrides = const []]) async {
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
}

void main() {
  testWidgets('a pushed P7c (mock folder) turns into its tablet folder, not T5', (t) async {
    await _pumpPhone(t, Routes.computer('macbook'));
    unawaited(_router(t).push(Routes.files('web-app')));
    await t.pumpAndSettle();
    await _toTablet(t);
    expect(locationOf(t), Routes.tFolderOf('macbook', '~/work/web-app'));
    expect(find.byType(T3Screen), findsOneWidget);
  });

  testWidgets('a pushed search page turns into the folder with its Search panel', (t) async {
    final source = MemorySearchSource({'$officeRoot/src/list.ts': 'export const canRead = 1;\n'});
    await _pumpPhone(t, Routes.computer('office'), [
      ...liveOverrides(twoComputers()),
      put<SearchSource>(source),
    ]);
    unawaited(_router(t).push(SearchRoutes.page('office', officeRoot, mode: SearchMode.all)));
    await t.pumpAndSettle();
    await _toTablet(t);
    expect(locationOf(t), Routes.tFolderOf('office', officeRoot, panel: Routes.tPanelSearch));
    final t3 = t.widget<T3Screen>(find.byType(T3Screen));
    expect(t3.root, officeRoot);
    expect(t3.panel, Routes.tPanelSearch);
  });

  testWidgets('with nothing pushed the base location still maps (P7 -> T5)', (t) async {
    await _pumpPhone(t, Routes.computer('macbook'));
    await _toTablet(t);
    expect(locationOf(t), Routes.tComputers);
  });
}

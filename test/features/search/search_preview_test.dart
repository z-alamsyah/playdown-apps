// W4-D preview goldens (the design draws no search screen, D-3): the phone
// page in both modes, the tablet panel in both modes and the quick open
// dialog, inside the mockup device frames. Written to
// test/goldens/. Refresh with
//   flutter test --update-goldens test/features/search/search_preview_test.dart

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/features/search/search.dart';

import '../../support/frames.dart';
import '../../support/golden.dart' show pdTestApp, useGoldenDir;
import 'support.dart';

const _key = ValueKey('w4d-preview');

Future<void> _shot(
  WidgetTester tester,
  String name,
  Widget screen, {
  bool tablet = false,
  String? type,
  Future<void> Function(WidgetTester)? before,
}) async {
  final m = tablet ? FrameMetrics.tablet : FrameMetrics.phone;
  tester.view.physicalSize = m.size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  useGoldenDir();
  final src = MemorySearchSource(fakeProject());
  final app = pdTestApp(
    screen,
    mediaQuery: m.mediaQuery(),
    overrides: [put<SearchSource>(src)],
  );
  final shadows = debugDisableShadows;
  debugDisableShadows = false;
  try {
    await tester.pumpWidget(RepaintBoundary(
      key: _key,
      child: tablet ? TabletFrame(time: '14:05', child: app) : PhoneFrame(time: '14:05', child: app),
    ));
    await tester.pump();
    if (type != null) {
      await tester.enterText(find.byKey(const ValueKey('search-field')), type);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
    }
    if (before != null) await before(tester);
    await tester.pump(const Duration(milliseconds: 300));
    // No caret blink / focus glow differences between runs.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(find.byKey(_key), matchesGoldenFile('$name.png'));
  } finally {
    debugDisableShadows = shadows;
  }
}

void main() {
  testWidgets('phone P7 Search (contents)', (t) async {
    await _shot(
      t,
      'w4d_phone_contents',
      PhoneSearchPage(computerId: 'mac', root: fakeRoot, computerName: 'Office Mac', onOpen: (_) {}),
      type: 'build',
    );
  });

  testWidgets('phone P7c search (names + contents)', (t) async {
    await _shot(
      t,
      'w4d_phone_all',
      PhoneSearchPage(
        computerId: 'mac',
        root: fakeRoot,
        computerName: 'Office Mac',
        mode: SearchMode.all,
        onOpen: (_) {},
      ),
      type: 'list',
    );
  });

  Widget panel(SearchPanelMode mode) => Material(
    color: PdColors.bg,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 230,
          color: PdColors.low,
          child: Padding(
            padding: const EdgeInsets.only(top: 30),
            child: LiveSearchPanel(computerId: 'mac', root: fakeRoot, initialMode: mode, onOpen: (_) {}),
          ),
        ),
        const Expanded(child: SizedBox()),
      ],
    ),
  );

  testWidgets('tablet panel: Search in files', (t) async {
    await _shot(t, 'w4d_tablet_panel_contents', panel(SearchPanelMode.contents), tablet: true, type: 'build');
  });

  testWidgets('tablet panel: Find file', (t) async {
    await _shot(t, 'w4d_tablet_panel_files', panel(SearchPanelMode.files), tablet: true, type: 'lis');
  });

  testWidgets('tablet quick open dialog', (t) async {
    await _shot(
      t,
      'w4d_tablet_quick_open',
      Builder(
        builder: (context) => Material(
          color: PdColors.bg,
          child: Center(
            child: TextButton(
              onPressed: () => showQuickOpen(context, computerId: 'mac', root: fakeRoot),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      tablet: true,
      before: (t) async {
        await t.tap(find.text('open'));
        await t.pump(const Duration(milliseconds: 200));
        await t.pump();
      },
    );
  });
}

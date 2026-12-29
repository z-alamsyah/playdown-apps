// P8 live against the design: LiveP8Screen with the mock's file, tabs and
// outline (cubits overridden as the integrator's goldens will), Outline
// open. Writes test/goldens/W4C_P8.png.
// Update: flutter test --update-goldens test/features/editor/golden_test.dart
// Compare: python3 tool/compare.py test/goldens/W4C_P8.png design/reference/19-P8.png
// Owner: W4-C (editor).

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/features/editor/editor.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';

import '../../support/frames.dart';
import '../../support/rounding.dart';
import 'fixtures.dart' show FakeEditorLink, root;

const _boundary = ValueKey('w4c-golden');

/// The mock's list.ts as text (its tokens joined).
String get mockListTs => [for (final l in Mock.codeListTs) l.tokens.map((t) => t.text).join()].join('\n');

/// Every override a golden of the live editor needs (mock data in).
List<Setup> editorGoldenOverrides({required String path}) {
  final docs = EditorDocs.offline()..seed(path, mockListTs, root: root, head: mockListTs);
  final selected = Mock.outlineP8.indexWhere((s) => s.selected);
  return [
    put<PrefsStore>(MemoryPrefsStore()),
    makeKeyed<EditorLink, String>((deps, c) => FakeEditorLink()),
    makeKeyed<EditorDocs, String>((deps, c) => docs),
    stubWith<EditorSettingsCubit>((deps, _) => EditorSettings.mockup),
    makeKeyed<OpenFilesCubit, EditorFolder>(
      (deps, f) => _Open(deps, f, OpenFiles([for (final t in Mock.editorTabs) t == 'list.ts' ? path : '$root/$t'], path)),
    ),
    makeKeyed<EditorOutlineCubit, DocKey>(
      (deps, key) => _Outline(
        key,
        OutlineData([
          for (final s in Mock.outlineP8) OutlineEntry(s.name, s.line ?? 0, depth: s.depth),
        ], selected),
      ),
    ),
  ];
}

class _Open extends OpenFilesCubit {
  _Open(super.deps, super.folder, OpenFiles fixed) {
    emit(fixed);
  }
}

class _Outline extends AppCubit<OutlineData> implements EditorOutlineCubit {
  _Outline(this.key, super.fixed);

  @override
  final DocKey key;
}

void main() {
  testWidgets('W4C_P8 golden (live P8, Outline open)', (tester) async {
    const metrics = FrameMetrics.phone;
    tester.view.physicalSize = metrics.size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    goldenFileComparator = RoundingComparator(Uri.file('${Directory.current.path}/test/goldens/golden_test.dart'));
    const path = '$root/src/chats/list.ts';
    debugDisableShadows = false;
    try {
      await tester.pumpWidget(
        RepaintBoundary(
          key: _boundary,
          child: PhoneFrame(
            time: '14:05',
            statusScrim: 0,
            child: AppScope(
              setups: editorGoldenOverrides(path: path),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: buildPdTheme(),
                home: const LiveP8Screen(computerId: 'pc', root: root, path: path),
                builder: (context, child) => MediaQuery(data: metrics.mediaQuery(), child: child!),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('p8-outline')));
      await tester.pump(const Duration(milliseconds: 500));
      await expectLater(find.byKey(_boundary), matchesGoldenFile('W4C_P8.png'));
    } finally {
      debugDisableShadows = true;
    }
  });
}

// The design overrides (goldens / gallery): built from the mock fixtures,
// they give back the design's meta texts and P7c's exact pixels.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/features/files/ui/files_format.dart';
import 'package:playdown_mobile/features/files/ui/files_panel_live.dart';
import 'package:playdown_mobile/features/files/ui/memory_files_port.dart';
import 'package:playdown_mobile/features/files/ui/p7c_live.dart';

import 'support.dart';

void main() {
  test('every P7c row gives back the fixture meta and mark', () async {
    final port = designFilesPort();
    final dir = joinPath(designRoot, 'src/chats');
    final rows = (await port.list(dir)).entries;
    expect(rows.map((e) => e.name), Mock.filesInChats.map((e) => e.name));
    for (var i = 0; i < rows.length; i++) {
      expect(entryMeta(rows[i], designNow), Mock.filesInChats[i].meta, reason: rows[i].name);
      expect(markOf(port.git, rows[i]), Mock.filesInChats[i].git, reason: rows[i].name);
    }
    expect(port.git!.branch, Mock.webApp.branch);
  });

  testWidgets('P7cLiveScreen with filesDesignOverrides = the P7c golden', (tester) async {
    await expectPhoneGolden(
      tester,
      'P7c',
      P7cLiveScreen(computerId: designComputerId, root: designRoot, path: 'src/chats'),
      [...filesDesignOverrides(), ...filesOverridesNavOnly()],
      before: (t) async => t.tap(find.byKey(const ValueKey('p7c-fab'))),
    );
  });

  testWidgets('the panel draws the design tree', (tester) async {
    await setPhoneSize(tester, size: const Size(400, 700));
    await tester.pumpWidget(phoneApp(
      LiveFilesPanel(computerId: designComputerId, root: designRoot),
      filesDesignOverrides(),
      size: const Size(400, 700),
    ));
    await tester.pumpAndSettle();
    expect(find.text(Mock.treeHeader), findsOneWidget);
    for (final n in ['src', 'README.md', 'package.json']) {
      expect(find.text(n), findsOneWidget);
    }
  });
}

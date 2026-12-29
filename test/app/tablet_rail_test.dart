// The tablet's rail: the phone's order, Space's own items only on Space, and
// the way in and out of Space and the browser.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/features/browser/ui/browser_screen.dart';
import 'package:playdown_mobile/features/computers/ui/computer_view.dart';
import 'package:playdown_mobile/features/computers/ui/cubits.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../screens/tablet_b/w2d_support.dart';

List<String> _labels(WidgetTester t) => [for (final i in t.widgetList<PdRailItem>(find.byType(PdRailItem))) i.label];

Finder _item(String label) => find.widgetWithText(PdRailItem, label);

Future<void> _tap(WidgetTester t, String label) async {
  await t.tap(_item(label));
  await t.pumpAndSettle();
}

const _outside = ['Search', 'Sessions', 'Space', 'Desk', 'Browser', 'Computers', 'Settings'];
const _inSpace = [
  'Search', 'Sessions', 'Space', 'Desk', //
  'Files', 'Meters', 'Outline', 'Split', 'Hide bar',
  'Browser', 'Computers', 'Settings',
];

void main() {
  testWidgets('Sessions: no folder bar and none of Space\'s items; Space has both', (t) async {
    await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers()));
    expect(_labels(t), _outside);
    expect(find.byType(PdFolderBar), findsNothing);
    final low = {for (final l in ['Computers', 'Settings']) l: t.getTopLeft(_item(l)).dy};

    // The browser is the last of the upper items.
    expect(t.getTopLeft(_item('Browser')).dy, lessThan(t.getBottomLeft(_item('Desk')).dy + 12));

    await _tap(t, 'Space');
    expect(_labels(t), _inSpace);
    expect(t.getTopLeft(_item('Browser')).dy, lessThan(t.getBottomLeft(_item('Hide bar')).dy + 12));
    expect(find.byType(PdFolderBar), findsOneWidget);
    for (final e in low.entries) {
      expect(t.getTopLeft(_item(e.key)).dy, e.value, reason: '${e.key} stays where it was');
    }

    await _tap(t, 'Computers');
    expect(_labels(t), _outside);
    expect(find.byType(PdFolderBar), findsNothing);
  });

  testWidgets('Space opens the folder it showed last', (t) async {
    await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers()));
    await _tap(t, 'Space');
    await t.tap(find.descendant(of: find.byType(PdFolderBar), matching: find.text('tool')));
    await t.pumpAndSettle();
    final there = locationOf(t);
    await _tap(t, 'Sessions');
    expect(locationOf(t), Routes.tHome);
    await _tap(t, 'Space');
    expect(locationOf(t), there);
  });

  group('Browser away from Space', () {
    ComputerView computer(String id, String name) => ComputerView(
      id: id,
      name: name,
      computerName: name,
      phase: LinkPhase.online,
      viewOnly: false,
      statusLine: '',
      shortStatus: 'Wi-Fi',
      detailLine: '',
    );

    Future<void> pump(WidgetTester t, List<ComputerView> computers) => pumpTabletApp(t, Routes.tHome, [
      ...liveOverrides(twoComputers()),
      stub<ComputerViewsCubit>(computers),
    ]);

    testWidgets('several computers: asks which; closing the sheet opens nothing', (t) async {
      await pump(t, [computer('office', 'Office Mac'), computer('studio', 'Studio')]);
      await _tap(t, 'Browser');
      expect(find.text('Browser on which computer?'), findsOneWidget);
      await t.tapAt(const Offset(600, 20));
      await t.pumpAndSettle();
      expect(find.byType(BrowserScreen), findsNothing);
      expect(locationOf(t), Routes.tHome);

      await _tap(t, 'Browser');
      await t.tap(find.byKey(const ValueKey('quick-computer-studio')));
      await t.pumpAndSettle();
      expect(t.widget<BrowserScreen>(find.byType(BrowserScreen)).computerId, 'studio');
    });

    testWidgets('one computer: opens at once', (t) async {
      await pump(t, [computer('office', 'Office Mac')]);
      await _tap(t, 'Browser');
      expect(find.text('Browser on which computer?'), findsNothing);
      expect(t.widget<BrowserScreen>(find.byType(BrowserScreen)).computerId, 'office');
    });

    testWidgets('on Space: the folder\'s computer, not asked', (t) async {
      await pump(t, [computer('office', 'Office Mac'), computer('studio', 'Studio')]);
      await _tap(t, 'Space');
      await t.tap(find.descendant(of: find.byType(PdFolderBar), matching: find.text('tool')));
      await t.pumpAndSettle();
      await _tap(t, 'Browser');
      expect(t.widget<BrowserScreen>(find.byType(BrowserScreen)).computerId, 'studio');
    });
  });

  group('folder bar', () {
    List<String> folders(WidgetTester t) => [
      for (final f in t.widget<PdFolderBar>(find.byType(PdFolderBar)).tabs) f.folder,
    ];
    Finder inBar(String text) => find.descendant(of: find.byType(PdFolderBar), matching: find.text(text));

    Future<void> drag(WidgetTester t, Finder from, Offset by) async {
      final g = await t.startGesture(t.getCenter(from));
      await t.pump(const Duration(milliseconds: 600));
      for (var i = 0; i < 10; i++) {
        await g.moveBy(by / 10);
        await t.pump(const Duration(milliseconds: 40));
      }
      await t.pump(const Duration(milliseconds: 400));
      await g.up();
      await t.pumpAndSettle();
    }

    testWidgets('grouped by computer; a held folder moves in its group, a held name moves the group', (t) async {
      final prefs = MemoryPrefsStore();
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(), prefs: prefs));
      await _tap(t, 'Space');
      expect(folders(t), ['web', 'api', 'tool']);
      final groups = t.widget<PdFolderBar>(find.byType(PdFolderBar)).groups!;
      expect([for (final g in groups) (g.name, g.count)], [('Office Mac', 2), ('Studio', 1)]);

      final there = locationOf(t);
      await drag(t, inBar('web'), const Offset(120, 0));
      expect(folders(t), ['api', 'web', 'tool']);
      expect(locationOf(t), there, reason: 'a drag is not a tap');

      await drag(t, inBar('Studio'), const Offset(-400, 0));
      expect(folders(t), ['tool', 'api', 'web']);

      // Kept: the same order when the app opens again.
      await t.pumpWidget(const SizedBox());
      await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers(), prefs: prefs));
      await _tap(t, 'Space');
      expect(folders(t), ['tool', 'api', 'web']);
    });
  });

  testWidgets('a short screen scrolls Space\'s items instead of overflowing', (t) async {
    await pumpTabletApp(t, Routes.tHome, liveOverrides(twoComputers()));
    t.view.physicalSize = const Size(960, 604);
    await t.pumpAndSettle();
    await _tap(t, 'Space');
    expect(t.takeException(), isNull);
    await t.ensureVisible(_item('Hide bar'));
    await _tap(t, 'Hide bar');
    expect(find.byType(PdFolderBar), findsNothing);
  });
}

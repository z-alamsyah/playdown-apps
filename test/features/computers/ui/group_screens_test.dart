// The computers of a group inside the card of their Master (P6, P7, T5).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/data/computer_color.dart';
import 'package:playdown_mobile/features/computers/ui/computer_group.dart';
import 'package:playdown_mobile/screens/phone_c/p6.dart';
import 'package:playdown_mobile/screens/phone_c/p7.dart';
import 'package:playdown_mobile/screens/tablet_a/t5.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import 'support.dart';

/// Folder for pictures of what is tested (`PD_SHOTS`).
final _shots = Platform.environment['PD_SHOTS'];

Map<String, dynamic> _s(String id, [String status = 'idle']) => {'id': id, 'label': id, 'status': status, 'ws': 'w'};

SavedComputer _member(String id, String name, ComputerColor color, {String access = 'full', DateTime? last}) => SavedComputer(
  id: id,
  name: name,
  color: color,
  addrs: const [],
  access: access,
  added: DateTime(2026, 12, 25),
  lastOnline: last,
  node: id,
  via: 'mini',
);

void main() {
  late FakeStore store;
  late FakeLinks links;
  final root = GlobalKey();

  setUp(() {
    final t = DateTime.now();
    store = FakeStore([
      saved(id: 'mini', name: 'Mac mini').copyWith(color: ComputerColor.values[1]),
      _member('linux', 'Linux server', ComputerColor.values[2]),
      _member('pc', 'PC Kantor', ComputerColor.values[3], last: DateTime(t.year, t.month, t.day, 13, 10)),
      saved(id: 'mb').copyWith(color: ComputerColor.values[0]),
    ], {'mini': 't', 'mb': 't'});
    links = FakeLinks()
      ..set('mini', up(sessions: [_s('a'), _s('b')], workspaces: [ws('w', '/Users/me/work/site')]))
      ..set('linux', up(sessions: [_s('a'), _s('b'), _s('c', 'blocked')], workspaces: [ws('w', '/home/me/srv/api-gateway', sessions: 3, blocked: 1)]))
      ..set('pc', const LinkStatus(state: LinkState.down, error: 'not reachable'))
      ..set('mb', up(sessions: [_s('a')], workspaces: [ws('w', '/Users/me/work/app')]));
  });

  Future<void> show(WidgetTester tester, Widget screen, {Size size = const Size(360, 744)}) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        setups: liveOverrides(store, links),
        child: RepaintBoundary(
          key: root,
          child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildPdTheme(), home: screen),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (_shots == null) return;
    await tester.runAsync(() async {
      final image = await (root.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  Finder inGroup(String text) => find.descendant(of: find.byType(ComputerGroup), matching: find.text(text));

  testWidgets('phone: the Members are in the card of their Master', (tester) async {
    await show(tester, const P6Screen());
    for (final name in ['Mac mini', 'Linux server', 'PC Kantor', 'Full access', 'Offline since 13:10']) {
      expect(inGroup(name), findsOneWidget, reason: name);
    }
    expect(find.text('MacBook Kerja'), findsOneWidget);
    expect(inGroup('MacBook Kerja'), findsNothing);
    expect(find.text('3 sessions · 1 needs you · 1 project'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    await shot(tester, 'phone');
  });

  testWidgets('phone: the Master is off, the others wait for it', (tester) async {
    const down = LinkStatus(state: LinkState.down, error: 'could not connect');
    links
      ..set('mini', down)
      ..set('linux', down);
    await show(tester, const P6Screen());
    expect(inGroup('Waiting for Mac mini'), findsNWidgets(2));
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(links.retried, ['mini']);
    await shot(tester, 'phone-off');
  });

  testWidgets('phone: a Member is opened like any computer, but managed on its Master', (tester) async {
    await show(tester, const P7Screen(computerId: 'linux'));
    expect(find.text('via Mac mini · Full access'), findsOneWidget);
    expect(find.text('api-gateway'), findsOneWidget);
    expect(find.byTooltip('Browser'), findsNothing);
    await shot(tester, 'phone-member');
    await tester.tap(find.byTooltip('More'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Edit computer'), findsOneWidget);
    expect(find.text('Forget'), findsNothing);
    expect(find.textContaining('Keep connected'), findsNothing);
  });

  testWidgets('a Member that may only be looked at says so', (tester) async {
    links.set('linux', up(viewOnly: true));
    await show(tester, const P6Screen());
    expect(inGroup('View only'), findsOneWidget);
  });

  testWidgets('tablet: the one that is open is marked inside the card', (tester) async {
    await show(tester, const T5Screen(computerId: 'linux'), size: const Size(1100, 720));
    expect(inGroup('Linux server'), findsOneWidget);
    expect(find.text('via Mac mini · Full access'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Forget'), findsNothing);
    final card = tester.widget<PdCard>(find.ancestor(of: inGroup('Linux server'), matching: find.byType(PdCard)).first);
    expect(card.color, PdColors.sc);
    await shot(tester, 'tablet');
  });
}

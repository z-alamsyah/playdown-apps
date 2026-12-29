// Tablet Files panel live (FILE-1, FILE-2): the tree loads folder by folder,
// marks, files open as tabs, inline new file / rename (`.tree .inp`), the
// long-press menu, selection, live refresh and view-only hiding.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/features/files/ui/files_panel_live.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import 'support.dart';

const _chats = '$kRoot/src/chats';
const _tablet = Size(1160, 700);

class _Host {
  final opened = <String>[];
  final changes = <(String, String?)>[];
  int searches = 0;
  String? active;
}

Future<(FakeFilesPort, _Host)> _open(WidgetTester tester, {FakeFilesPort? port, _Host? host}) async {
  final p = port ?? p7cFixture();
  final h = host ?? _Host();
  await setPhoneSize(tester, size: _tablet);
  await tester.pumpWidget(phoneApp(
    StatefulBuilder(
      builder: (context, setState) => Row(
        children: [
          SizedBox(
            width: 230,
            child: LiveFilesPanel(
              computerId: kComputer,
              root: kRoot,
              activePath: h.active,
              onOpenFile: (path) => setState(() {
                h.opened.add(path);
                h.active = path;
              }),
              onSearch: () => h.searches++,
              onPathChanged: (from, to) => h.changes.add((from, to)),
            ),
          ),
          const Expanded(child: SizedBox()),
        ],
      ),
    ),
    filesOverrides(p),
    size: _tablet,
  ));
  await tester.pumpAndSettle();
  return (p, h);
}

Future<void> _openChats(WidgetTester tester) async {
  await tester.tap(find.text('src'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('chats'));
  await tester.pumpAndSettle();
}

PdTreeRow _row(WidgetTester tester, String label) =>
    tester.widget<PdTreeRow>(find.ancestor(of: find.text(label), matching: find.byType(PdTreeRow)));

void main() {
  setUp(clipboardLog.clear);

  testWidgets('header and top level; folders open on tap, one level at a time', (tester) async {
    final (port, _) = await _open(tester);
    expect(find.text('WEB-APP'), findsOneWidget);
    expect(find.text('src'), findsOneWidget);
    expect(find.text('README.md'), findsOneWidget);
    expect(find.text('chats'), findsNothing);
    await _openChats(tester);
    expect(find.text('db'), findsOneWidget);
    expect(find.text('list.ts'), findsOneWidget);
    expect(_row(tester, 'list.ts').depth, 2);
    expect(find.text('M'), findsNWidgets(2));
    expect(find.text('U'), findsOneWidget);
    expect(port.calls.where((c) => c.startsWith('list ')), ['list $kRoot', 'list $kRoot/src', 'list $_chats']);
    // Close src again: its rows go.
    await tester.tap(find.text('src'));
    await tester.pumpAndSettle();
    expect(find.text('list.ts'), findsNothing);
  });

  testWidgets('a file opens as a tab and its row is highlighted', (tester) async {
    final (_, host) = await _open(tester);
    await _openChats(tester);
    await tester.tap(find.text('api.ts'));
    await tester.pumpAndSettle();
    expect(host.opened, ['$_chats/api.ts']);
    expect(_row(tester, 'api.ts').selected, isTrue);
    expect(_row(tester, 'list.ts').selected, isFalse);
  });

  testWidgets('New file typed inline in the folder last tapped, then opened', (tester) async {
    final (port, host) = await _open(tester);
    await _openChats(tester);
    await tester.tap(find.byIcon(PdIcons.newfile));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('files-inline-new-$_chats')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('files-inline-field')), 'privacy.test.ts');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(port.calls, contains('create_file $_chats/privacy.test.ts'));
    expect(host.opened, ['$_chats/privacy.test.ts']);
    expect(find.text('privacy.test.ts'), findsOneWidget);
  });

  testWidgets('New folder at the top when nothing is selected; Escape cancels', (tester) async {
    final (port, _) = await _open(tester);
    await tester.tap(find.byIcon(PdIcons.newfolder));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('files-inline-new-$kRoot')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('files-inline-new-$kRoot')), findsNothing);
    expect(port.calls.where((c) => c.startsWith('create')), isEmpty);
    await tester.tap(find.byIcon(PdIcons.newfolder));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('files-inline-field')), 'docs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(port.calls, contains('create_dir $kRoot/docs'));
    expect(find.text('docs'), findsOneWidget);
  });

  testWidgets('long press menu → Rename inline; the open tab follows', (tester) async {
    final (port, host) = await _open(tester);
    await _openChats(tester);
    await tester.longPress(find.text('export.ts'));
    await tester.pumpAndSettle();
    for (final t in ['Copy path', 'Copy relative path', 'Rename', 'Move', 'New file', 'New folder', 'Upload from this device', 'Select', 'Delete']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('files-inline-rename-$_chats/export.ts')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('files-inline-field')), 'export2.ts');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(port.calls, contains('rename $_chats/export.ts -> $_chats/export2.ts'));
    expect(host.changes, [('$_chats/export.ts', '$_chats/export2.ts')]);
    expect(find.text('export2.ts'), findsOneWidget);
  });

  testWidgets('long press menu → Copy relative path', (tester) async {
    await _open(tester);
    await _openChats(tester);
    await tester.longPress(find.text('api.ts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy relative path'));
    await tester.pumpAndSettle();
    expect(clipboardLog, ['src/chats/api.ts']);
    expect(find.text('Relative path copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('long press menu → Delete; the tab closes', (tester) async {
    final (port, host) = await _open(tester);
    await _openChats(tester);
    await tester.longPress(find.text('api.ts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Move "api.ts" to Trash?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(port.trashed, ['$_chats/api.ts']);
    expect(host.changes, [('$_chats/api.ts', null)]);
    expect(find.text('api.ts'), findsNothing);
  });

  testWidgets('long press menu → Move to db with the picker', (tester) async {
    final (port, host) = await _open(tester);
    await _openChats(tester);
    await tester.longPress(find.text('list.ts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move'));
    await tester.pumpAndSettle();
    // Up to src, then into db.
    await tester.tap(find.descendant(of: find.byType(PdBreadcrumb), matching: find.text('src')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('move-$kRoot/src/db')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('files-move-here')));
    await tester.pumpAndSettle();
    expect(port.calls, contains('rename $_chats/list.ts -> $kRoot/src/db/list.ts'));
    expect(host.changes, [('$_chats/list.ts', '$kRoot/src/db/list.ts')]);
  });

  testWidgets('Select: several rows, one Delete', (tester) async {
    final (port, _) = await _open(tester);
    await _openChats(tester);
    await tester.longPress(find.text('api.ts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.text('list.ts'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    expect(_row(tester, 'list.ts').selected, isTrue);
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Move 2 items (api.ts, list.ts) to Trash?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(port.trashed, ['$_chats/api.ts', '$_chats/list.ts']);
    expect(find.text('2 selected'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('a file made on the computer shows in an open folder (fs_change)', (tester) async {
    final (port, _) = await _open(tester);
    await _openChats(tester);
    port.file('$_chats/zz.ts', size: 1);
    port.emitChange(['$_chats/zz.ts']);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('zz.ts'), findsOneWidget);
  });

  testWidgets('the search icon calls the host', (tester) async {
    final (_, host) = await _open(tester);
    await tester.tap(find.byIcon(PdIcons.search));
    expect(host.searches, 1);
  });

  testWidgets('view-only: no New file / New folder; the menu only copies and selects', (tester) async {
    await _open(tester, port: p7cFixture(viewOnly: true));
    expect(find.byIcon(PdIcons.newfile), findsNothing);
    expect(find.byIcon(PdIcons.newfolder), findsNothing);
    expect(find.byIcon(PdIcons.search), findsOneWidget);
    await tester.longPress(find.text('README.md'));
    await tester.pumpAndSettle();
    expect(find.text('Copy path'), findsOneWidget);
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    expect(find.text('Upload from this device'), findsNothing);
  });

  testWidgets('a listing error shows as text with Try again', (tester) async {
    final port = p7cFixture()..listError = const _Err();
    await _open(tester, port: port);
    expect(find.text('Playdown is not running.'), findsOneWidget);
    port.listError = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('src'), findsOneWidget);
  });
}

class _Err implements Exception {
  const _Err();

  @override
  String toString() => 'Playdown is not running';
}

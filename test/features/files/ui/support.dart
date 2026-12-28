// Test support for W4-B: an in-memory FilesPort (a fake of W4-A's data
// layer / the computer), the P7c mock project as a fake tree, and a phone /
// tablet harness. The golden helper compares with test/goldens/*.png but
// never writes them (those files belong to their screen owners).

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/models.dart' show GitMark;
import 'package:playdown_mobile/features/files/ui/files_port.dart';
import 'package:playdown_mobile/features/files/ui/files_providers.dart';
import 'package:playdown_mobile/features/files/ui/memory_files_port.dart';

import '../../../support/frames.dart';
import '../../../support/rounding.dart';

/// The in-memory computer of lib (call log, error injection, watches).
typedef FakeFilesPort = MemoryFilesPort;

// --------------------------------------------------------------- fixture

const kComputer = 'mac-1';
const kRoot = '/Users/me/web-app';

/// "Now" of the fixture: Saturday 26 Dec 2026, 14:05 — so "Mon" is
/// 21 Dec and "Dec 19" is a week ago (design P7c meta).
final kNow = DateTime(2026, 12, 26, 14, 5);

/// The P7c mock (`Mock.filesInChats`) as a computer: web-app/src/chats.
FakeFilesPort p7cFixture({bool viewOnly = false}) {
  final port = FakeFilesPort(
    viewOnly: viewOnly,
    git: const GitSnapshot(
      branch: 'feat/chats',
      marks: {
        '$kRoot/src/chats/api.ts': GitMark.modified,
        '$kRoot/src/chats/list.ts': GitMark.modified,
        '$kRoot/src/chats/privacy.ts': GitMark.untracked,
      },
    ),
  );
  port
    ..dir(kRoot)
    ..dir('$kRoot/src')
    ..file('$kRoot/README.md', size: 600, mtime: DateTime(2026, 12, 1, 9))
    ..file('$kRoot/package.json', size: 1200, mtime: DateTime(2026, 12, 1, 9))
    ..dir('$kRoot/src/chats')
    ..dir('$kRoot/src/db')
    ..dir('$kRoot/src/chats/components')
    ..dir('$kRoot/src/chats/__tests__');
  for (var i = 0; i < 6; i++) {
    port.file('$kRoot/src/chats/components/c$i.tsx', size: 100);
  }
  for (var i = 0; i < 3; i++) {
    port.file('$kRoot/src/chats/__tests__/t$i.test.ts', size: 100);
  }
  port
    ..file('$kRoot/src/chats/api.ts', size: 4199, mtime: DateTime(2026, 12, 26, 14, 1))
    ..file('$kRoot/src/chats/export.ts', size: 2355, mtime: DateTime(2026, 12, 21, 10, 30))
    ..file('$kRoot/src/chats/list.ts', size: 3891, mtime: DateTime(2026, 12, 26, 13, 58))
    ..file('$kRoot/src/chats/privacy.ts', size: 1229, mtime: DateTime(2026, 12, 26, 13, 40))
    ..file('$kRoot/src/chats/README.md', size: 922, mtime: DateTime(2026, 12, 19, 11));
  return port;
}

/// A [FilesNav] that records what was opened instead of routing.
class RecordingNav extends FilesNav {
  RecordingNav({super.search, this.inPlace = true});

  final bool inPlace;
  final folders = <String>[];
  final files = <String>[];

  @override
  bool openFolder(BuildContext context, FilesDir at) {
    folders.add(at.dir);
    return !inPlace;
  }

  @override
  void openFile(BuildContext context, FilesRoot project, String path) => files.add(path);
}

/// Copies recorded by the fake clipboard.
final clipboardLog = <String>[];

List<Override> filesOverrides(
  FakeFilesPort port, {
  FilesNav? nav,
  FilesPicker? picker,
  String computerName = 'MacBook Kerja',
}) => [
  filesPortProvider.overrideWith((ref, _) => port),
  filesComputerNameProvider.overrideWith((ref, _) => computerName),
  browserNowProvider.overrideWithValue(() => kNow),
  filesClipboardProvider.overrideWithValue((text) async => clipboardLog.add(text)),
  if (nav != null) filesNavProvider.overrideWithValue(nav),
  if (picker != null) filesPickerProvider.overrideWithValue(picker),
];

/// The phone app area (344x744, insets top 30 / bottom 18) without a frame.
Widget phoneApp(Widget home, List<Override> overrides, {Size size = const Size(344, 744)}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildPdTheme(),
    home: home,
    builder: (context, child) => MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: const EdgeInsets.only(top: 30, bottom: 18),
        viewPadding: const EdgeInsets.only(top: 30, bottom: 18),
        textScaler: TextScaler.noScaling,
        platformBrightness: Brightness.dark,
      ),
      child: child!,
    ),
  ),
);

Future<void> setPhoneSize(WidgetTester tester, {Size size = const Size(344, 744)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Compares with `test/goldens/<name>.png` and refuses to write it, even
/// under --update-goldens.
class ReadOnlyGoldenComparator extends RoundingComparator {
  ReadOnlyGoldenComparator() : super(Uri.file('${Directory.current.path}/test/goldens/golden_test.dart'));

  @override
  Future<void> update(Uri golden, Uint8List imageBytes) async {
    // Never touch another owner's golden: keep a copy for a look instead.
    final out = File('${Directory.current.path}/build/w4b-golden-out/${golden.pathSegments.last}');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(imageBytes);
  }
}

const _boundaryKey = ValueKey('w4b-golden-boundary');

/// Renders [widget] in the phone frame (clock 14:05, status scrim .35 =
/// P7c's registry row) and compares with test/goldens/[golden].png.
Future<void> expectPhoneGolden(
  WidgetTester tester,
  String golden,
  Widget widget,
  List<Override> overrides, {
  Future<void> Function(WidgetTester tester)? before,
}) async {
  const metrics = FrameMetrics.phone;
  tester.view.physicalSize = metrics.size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final previous = goldenFileComparator;
  goldenFileComparator = ReadOnlyGoldenComparator();
  addTearDown(() => goldenFileComparator = previous);
  final framed = PhoneFrame(
    time: '14:05',
    statusScrim: .35,
    child: ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildPdTheme(),
        home: widget,
        builder: (context, child) => MediaQuery(data: metrics.mediaQuery(), child: child!),
      ),
    ),
  );
  debugDisableShadows = false;
  try {
    await tester.pumpWidget(RepaintBoundary(key: _boundaryKey, child: framed));
    await tester.pump();
    await tester.pumpAndSettle();
    if (before != null) await before(tester);
    await tester.pumpAndSettle();
    await expectLater(find.byKey(_boundaryKey), matchesGoldenFile('$golden.png'));
  } finally {
    debugDisableShadows = true;
  }
}

/// A picked file of [size] bytes.
PickedFile picked(String name, int size) =>
    PickedFile(name: name, length: () async => size, read: () async => Uint8List(size));

/// Only the recording nav (for screens fed by [filesDesignOverrides]).
List<Override> filesOverridesNavOnly() => [filesNavProvider.overrideWithValue(RecordingNav())];

// Loads real fonts for golden tests (flutter_test otherwise draws boxes):
//   'Roboto'      ← test/fonts/Roboto-{Regular,Medium,SemiBold,Bold}.ttf
//   'RobotoMono'  ← test/fonts/RobotoMono-*.ttf (also registered as
//                   'monospace' and 'Menlo' so PdFonts.mono resolves)
//   'MaterialIcons' ← the Material Icons font bundled with Flutter
//   'Apple Color Emoji' ← /System/Library/Fonts (macOS only, not copied into
//                   the repo). flutter_test has no automatic font fallback, so
//                   PdFonts.sansFallback names it; without it (Linux CI) the
//                   chat-table emoji draw as boxes and those goldens differ.
//
// The fonts were instanced from the variable fonts in github.com/google/fonts
// (ofl/roboto, ofl/robotomono) at wght 400/500/600/700; licence in
// test/fonts/OFL-Roboto-RobotoMono.txt. They are test-only and not bundled in
// the app (the app uses the platform font).
//
// Owner: foundation.

import 'dart:io';

import 'package:flutter/services.dart';

bool _loaded = false;

Future<void> loadPdTestFonts() async {
  if (_loaded) return;
  _loaded = true;

  ByteData file(String path) {
    final bytes = File(path).readAsBytesSync();
    return ByteData.view(Uint8List.fromList(bytes).buffer);
  }

  const weights = ['Regular', 'Medium', 'SemiBold', 'Bold'];

  final roboto = FontLoader('Roboto');
  for (final w in weights) {
    roboto.addFont(Future.value(file('test/fonts/Roboto-$w.ttf')));
  }
  await roboto.load();

  for (final family in ['RobotoMono', 'monospace', 'Menlo']) {
    final mono = FontLoader(family);
    for (final w in weights) {
      mono.addFont(Future.value(file('test/fonts/RobotoMono-$w.ttf')));
    }
    await mono.load();
  }

  final emoji = File('/System/Library/Fonts/Apple Color Emoji.ttc');
  if (emoji.existsSync()) {
    final loader = FontLoader('Apple Color Emoji');
    loader.addFont(Future.value(file(emoji.path)));
    await loader.load();
  }

  final icons = FontLoader('MaterialIcons');
  icons.addFont(_materialIcons());
  await icons.load();
}

Future<ByteData> _materialIcons() async {
  // The test asset bundle contains the font when uses-material-design: true.
  try {
    return await rootBundle.load('fonts/MaterialIcons-Regular.otf');
  } catch (_) {
    final root = Platform.environment['FLUTTER_ROOT'] ?? '/opt/homebrew/share/flutter';
    final bytes = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf')
        .readAsBytesSync();
    return ByteData.view(Uint8List.fromList(bytes).buffer);
  }
}

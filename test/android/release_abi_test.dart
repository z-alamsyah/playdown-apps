// BR-D7: the D-11 release APK (`flutter build apk --release
// --target-platform android-arm64`, no --split-per-abi) must carry native
// libraries only for the ABIs Flutter built libflutter.so/libapp.so for.
//
// Without a split the Flutter Gradle plugin sets abiFilters to all three
// default ABIs (armeabi-v7a, arm64-v8a, x86_64) whatever --target-platform
// says, so plugin .so files (barhopper, dartjni, camera) were packed for
// armeabi-v7a and x86_64 with no libflutter next to them: such a device
// installs the APK and crashes at start. android/app/build.gradle.kts must
// narrow defaultConfig.ndk.abiFilters to the -Ptarget-platform ABIs, and leave
// Flutter's own handling alone for --split-per-abi / disable-abi-filtering.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _gradle = 'android/app/build.gradle.kts';

String _src() => File(_gradle).readAsStringSync();

/// The `mapOf("android-…" to "…")` platform → ABI map in build.gradle.kts.
Map<String, String> platformAbiMap(String src) {
  final block = RegExp(r'val flutterPlatformAbis\s*=\s*mapOf\(([^)]*)\)').firstMatch(src);
  if (block == null) return const {};
  return {
    for (final m in RegExp(r'"([^"]+)"\s+to\s+"([^"]+)"').allMatches(block.group(1)!)) m.group(1)!: m.group(2)!,
  };
}

/// The body of the top-level `defaultConfig { … }` block (brace-matched).
String defaultConfigBody(String src) {
  final start = src.indexOf('defaultConfig {');
  if (start < 0) return '';
  var depth = 0;
  for (var i = src.indexOf('{', start); i < src.length; i++) {
    if (src[i] == '{') depth++;
    if (src[i] == '}' && --depth == 0) return src.substring(start, i + 1);
  }
  return '';
}

void main() {
  test('every Flutter target platform maps to the ABI Flutter builds libflutter.so for', () {
    expect(platformAbiMap(_src()), {
      'android-arm': 'armeabi-v7a',
      'android-arm64': 'arm64-v8a',
      'android-x64': 'x86_64',
    });
  });

  test('the ABI list is read from -Ptarget-platform and skipped for split-per-abi / disable-abi-filtering', () {
    final src = _src();
    expect(src, contains('project.findProperty("target-platform")'));
    expect(src, contains('project.findProperty("split-per-abi")'));
    expect(src, contains('project.findProperty("disable-abi-filtering")'));
    final guard = RegExp(r'if \(platforms\.isNullOrBlank\(\) \|\| splitPerAbi \|\| noFiltering\)\s*\{\s*null\s*\}');
    expect(guard.hasMatch(src), isTrue, reason: 'no target platform, split per ABI or disabled filtering → Flutter default');
  });

  test('defaultConfig replaces the Flutter-plugin abiFilters with the target-platform ABIs', () {
    final body = defaultConfigBody(_src());
    expect(body, isNotEmpty);
    // Replace, not add: the plugin already put all three default ABIs there.
    final narrowed = RegExp(
      r'targetPlatformAbis\?\.let\s*\{\s*abis\s*->\s*ndk\s*\{\s*abiFilters\.clear\(\)\s*abiFilters\.addAll\(abis\)',
    );
    expect(narrowed.hasMatch(body), isTrue, reason: 'defaultConfig must clear + set ndk.abiFilters from target-platform');
  });

  test('no build type re-adds ABIs (a buildType abiFilters would widen the set again)', () {
    final src = _src();
    final buildTypes = src.substring(src.indexOf('buildTypes {'));
    expect(buildTypes, isNot(contains('abiFilters')));
  });
}

// REL-2 iOS minimum, project side:
//  - Info.plist has every usage text a feature needs (camera, local network,
//    microphone + speech, photos), the playdown:// pairing link, and NO
//    background mode (D-15: in-app alerts only);
//  - native_wip/W7-B/ios/Runner/Info.plist.additions.xml is a valid plist
//    with the release keys, and once merged the values match;
//  - the deployment target (after the W7-B pbxproj patch) covers every iOS
//    plugin's minimum (file_picker needs iOS 14; Runner said 13.0).
//
// Owner: W7-B.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _plist = 'ios/Runner/Info.plist';
const _additions = 'native_wip/W7-B/ios/Runner/Info.plist.additions.xml';
const _pbxproj = 'ios/Runner.xcodeproj/project.pbxproj';
const _pbxPatch = 'native_wip/W7-B/ios/Runner.xcodeproj/project.pbxproj.patch';

/// The string value of a top-level key; null when absent.
String? plistString(String xml, String key) =>
    RegExp('<key>${RegExp.escape(key)}</key>\\s*<string>([^<]*)</string>').firstMatch(xml)?.group(1);

/// 'true' / 'false' for a boolean key; null when absent.
String? plistBool(String xml, String key) =>
    RegExp('<key>${RegExp.escape(key)}</key>\\s*<(true|false)\\s*/>').firstMatch(xml)?.group(1);

bool hasKey(String xml, String key) => xml.contains('<key>$key</key>');

/// "14.0" → [14, 0]; compares versions.
int cmpVersion(String a, String b) {
  final x = a.split('.').map(int.parse).toList(), y = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Every iOS plugin's minimum iOS version, read from its Package.swift, or
/// its podspec when it has none (the app builds with Swift packages; path
/// from .flutter-plugins-dependencies).
Map<String, String> pluginMinimums() {
  final f = File('.flutter-plugins-dependencies');
  if (!f.existsSync()) return const {};
  final deps = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
  final out = <String, String>{};
  for (final p in (deps['plugins'] as Map<String, dynamic>)['ios'] as List) {
    final name = p['name'] as String, path = p['path'] as String;
    String? best;
    final dir = Directory(path);
    if (!dir.existsSync()) continue;
    final files = dir.listSync(recursive: true).whereType<File>().toList();
    final swift = files.any((e) => e.path.endsWith('/Package.swift') && !e.path.contains('/example/'));
    for (final e in files) {
      if (swift && e.path.endsWith('.podspec')) continue;
      if (e.path.contains('/example/') || e.path.contains('/.dart_tool/')) continue;
      final base = e.uri.pathSegments.last;
      if (base != 'Package.swift' && !base.endsWith('.podspec')) continue;
      final s = e.readAsStringSync();
      final found = [
        for (final m in RegExp(r'\.iOS\(\s*"([0-9.]+)"').allMatches(s)) m.group(1)!,
        for (final m in RegExp(r'\.iOS\(\s*\.v(\d+)(?:_(\d+))?').allMatches(s)) '${m.group(1)}.${m.group(2) ?? 0}',
        for (final m in RegExp(r"""(?:platform\s*=\s*:ios,|ios\.deployment_target\s*=)\s*['"]([0-9.]+)""").allMatches(s))
          m.group(1)!,
      ];
      for (final v in found) {
        if (best == null || cmpVersion(v, best) > 0) best = v;
      }
    }
    if (best != null) out[name] = best;
  }
  return out;
}

void main() {
  final plist = File(_plist).readAsStringSync();
  // After integration native_wip/ may be gone: the merged Info.plist then
  // stands for the additions.
  final additionsFile = File(_additions);
  final additions = additionsFile.existsSync() ? additionsFile.readAsStringSync() : plist;

  group('Info.plist (REL-2 usage texts)', () {
    const needed = {
      'NSCameraUsageDescription': 'pairing QR scan, camera photos',
      'NSLocalNetworkUsageDescription': 'links to computers on the Wi-Fi',
      'NSMicrophoneUsageDescription': 'voice input',
      'NSSpeechRecognitionUsageDescription': 'voice input',
      'NSPhotoLibraryUsageDescription': 'attach photos',
    };
    for (final e in needed.entries) {
      test('${e.key} (${e.value})', () {
        final v = plistString(plist, e.key);
        expect(v, isNotNull, reason: '${e.key} missing: iOS kills the app when the feature asks');
        expect(v!.trim().length, greaterThan(20), reason: 'App Review wants a sentence that says why');
      });
    }

    test('the playdown:// pairing link is registered (D-10)', () {
      expect(plist, matches(RegExp(r'<key>CFBundleURLSchemes</key>\s*<array>\s*<string>playdown</string>')));
    });

    test('no background mode (D-15: in-app alerts only)', () {
      expect(hasKey(plist, 'UIBackgroundModes'), isFalse);
      expect(hasKey(additions, 'UIBackgroundModes'), isFalse);
    });

    test('ATS is not switched off', () {
      expect(hasKey(plist, 'NSAllowsArbitraryLoads'), isFalse);
      expect(hasKey(additions, 'NSAllowsArbitraryLoads'), isFalse);
    });

    test('display name is Playdown', () {
      expect(plistString(plist, 'CFBundleDisplayName'), 'Playdown');
    });
  });

  group('Info.plist additions (W7-B → integrator)', () {
    test('the additions file is a valid plist', () async {
      if (!Platform.isMacOS) return markTestSkipped('plutil is macOS only');
      final r = await Process.run('plutil', ['-lint', additionsFile.existsSync() ? _additions : _plist]);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    });

    test('release keys: CFBundleName Playdown, ITSAppUsesNonExemptEncryption false', () {
      expect(plistString(additions, 'CFBundleName'), 'Playdown');
      // The export-compliance key is a declaration the user confirms before
      // the first TestFlight upload; until then Info.plist may leave it out.
      if (!additionsFile.existsSync() && !hasKey(additions, 'ITSAppUsesNonExemptEncryption')) {
        // ignore: avoid_print
        print('note: ITSAppUsesNonExemptEncryption waits for the user (export compliance)');
        return;
      }
      expect(plistBool(additions, 'ITSAppUsesNonExemptEncryption'), 'false');
    });

    test('once merged, Info.plist carries the same values', () {
      expect(plistString(plist, 'CFBundleName'), 'Playdown');
      if (!hasKey(plist, 'ITSAppUsesNonExemptEncryption')) {
        // ignore: avoid_print
        print('note: ITSAppUsesNonExemptEncryption not set yet (user confirms export compliance)');
        return;
      }
      expect(plistBool(plist, 'ITSAppUsesNonExemptEncryption'), 'false');
    });
  });

  test('privacy manifest: in the app, with a reason for every API the Swift code uses', () {
    final swift = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    final manifest = File('ios/Runner/PrivacyInfo.xcprivacy').readAsStringSync();
    expect(File(_pbxproj).readAsStringSync(), contains('PrivacyInfo.xcprivacy in Resources */,'));
    // App Store Connect asks for these (ITMS-91053).
    const apis = {
      'DiskSpace': 'volumeAvailableCapacity|attributesOfFileSystem|statfs',
      'FileTimestamp': 'contentModificationDate|creationDate|attributesOfItem',
      'UserDefaults': 'UserDefaults',
      'SystemBootTime': 'systemUptime|mach_absolute_time',
      'ActiveKeyboards': 'activeInputModes',
    };
    for (final e in apis.entries) {
      expect(manifest.contains('NSPrivacyAccessedAPICategory${e.key}<'), RegExp(e.value).hasMatch(swift), reason: e.key);
    }
  });

  group('deployment target', () {
    final pbx = File(_pbxproj).readAsStringSync();
    final current = {for (final m in RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+);').allMatches(pbx)) m.group(1)!};
    final patchFile = File(_pbxPatch);
    final patch = patchFile.existsSync()
        ? patchFile.readAsStringSync()
        : [for (final v in current) '+\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = $v;'].join('\n');
    final patched = {
      for (final m in RegExp(r'^\+\s*IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+);', multiLine: true).allMatches(patch))
        m.group(1)!,
    };

    test('one target on all three build configurations', () {
      expect(patched, hasLength(1));
      expect(RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = ', multiLine: true).allMatches(pbx), hasLength(3));
      if (patchFile.existsSync()) {
        expect(RegExp(r'^\+\s*IPHONEOS_DEPLOYMENT_TARGET', multiLine: true).allMatches(patch), hasLength(3));
      }
    });

    test('covers every iOS plugin minimum (after the W7-B patch)', () {
      final mins = pluginMinimums();
      expect(mins, isNotEmpty, reason: 'run flutter pub get first');
      final need = mins.values.reduce((a, b) => cmpVersion(a, b) >= 0 ? a : b);
      final applied = current.length == 1 && cmpVersion(current.single, patched.single) >= 0;
      final effective = applied ? current.single : patched.single;
      // ignore: avoid_print
      print('plugin minimums: $mins; project: $current; patch: $patched; applied: $applied');
      expect(cmpVersion(effective, need), greaterThanOrEqualTo(0),
          reason: 'IPHONEOS_DEPLOYMENT_TARGET $effective < $need needed by ${mins.entries.where((e) => e.value == need).map((e) => e.key)}');
    });
  });
}

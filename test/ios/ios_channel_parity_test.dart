// REL-2 parity: every platform-channel method the Dart app calls, and every
// method the Android side answers, has an explicit iOS answer in
// ios/Runner/AppDelegate.swift (real work, or a fixed "not on iOS" answer in
// `PdIosPolicy.fixedAnswers`). A method iOS does not know would reach Dart
// as a MissingPluginException; this test catches it at integration time.
//
// Reads the sources, so it follows whatever lands in lib/ and android/:
//   Dart     lib/**/*.dart              MethodChannel('pd/…') + invoke*Method('m')
//   Kotlin   android/app/src/main/kotlin/**, native_wip/*/android/**
//                                       `when (call.method) { "m" -> … }`
//   Swift    ios/Runner/AppDelegate.swift once it has PdIosPolicy (after
//            integration), else native_wip/W7-B/ios/Runner/AppDelegate.swift
//
// Adding a method on Android → add one line to `PdIosPolicy.fixedAnswers`
// (or a `case` in `handle` + `implemented`) in the Swift file.
//
// Owner: W7-B.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/sources.dart';

void main() {
  final swift = SwiftChannels.read(swiftAppDelegate());
  final dart = DartChannels.scan(Directory('lib'));
  final kotlin = KotlinChannels.scan([
    Directory('android/app/src/main/kotlin'),
    for (final d in nativeWipAndroidDirs()) d,
  ]);

  test('the Swift file is the W7-B one (PdIosPolicy) and parses', () {
    expect(swift.channels, containsAll(['pd/platform', 'pd/alerts', 'pd/migration']));
    expect(swift.handled['pd/platform'], containsAll(['seal', 'unseal', 'deviceName', 'platformName']));
  });

  test('Swift: `implemented` matches the cases of each handler (no silent method)', () {
    for (final ch in swift.channels) {
      expect((swift.handleCases[ch] ?? const <String>[]).toSet(), swift.implemented[ch] ?? const <String>{}, reason: ch);
    }
  });

  test('Swift: no method is both implemented and fixed', () {
    for (final ch in swift.channels) {
      final both = (swift.implemented[ch] ?? const <String>{}).intersection(swift.fixed[ch]?.keys.toSet() ?? const {});
      expect(both, isEmpty, reason: '$ch: $both');
    }
  });

  test('every Dart channel call has an iOS answer', () {
    expect(dart.calls, isNotEmpty);
    final missing = <String>[];
    for (final c in dart.calls) {
      if (!swift.channels.contains(c.channel)) {
        // A channel iOS does not register: allowed only for EventChannels
        // listened to on Android only, never for method calls.
        missing.add('${c.channel} ${c.method} (${c.file}): channel not registered on iOS');
        continue;
      }
      if (!swift.handled[c.channel]!.contains(c.method)) missing.add('${c.channel} ${c.method} (${c.file})');
    }
    expect(missing, isEmpty, reason: 'add these to PdIosPolicy in AppDelegate.swift:\n${missing.join('\n')}');
  });

  test('every Dart EventChannel is registered on iOS or listened to on Android only', () {
    final bad = [
      for (final e in dart.eventChannels)
        if (!swift.channels.contains(e.channel) && !e.androidGuarded) '${e.channel} (${e.file})',
    ];
    expect(bad, isEmpty);
  });

  test('every Android method has an iOS answer (Kotlin ⊆ Swift)', () {
    expect(kotlin.methods['pd/platform'], isNotEmpty, reason: 'PdPlatformChannel.kt not found');
    final missing = <String>[];
    kotlin.methods.forEach((ch, methods) {
      for (final m in methods) {
        if (!(swift.handled[ch]?.contains(m) ?? false)) missing.add('$ch $m (${kotlin.files[ch]?.join(', ')})');
      }
    });
    expect(missing, isEmpty, reason: 'add these to PdIosPolicy in AppDelegate.swift:\n${missing.join('\n')}');
  });

  test('the Dart wrappers of Android-only methods survive a missing method', () {
    // iOS answers them, but an older iOS build or a renamed method must not
    // crash the app: every file that calls pd/* methods catches
    // MissingPluginException.
    final unguarded = {for (final c in dart.calls) if (!c.guarded) c.file};
    expect(unguarded, isEmpty);
  });

  group('fixed iOS answers follow D-15 / REL-2', () {
    test('battery: unrestricted, nothing to open', () {
      expect(swift.fixed['pd/platform']!['batteryUnrestricted'], 'true');
      expect(swift.fixed['pd/platform']!['openBatterySettings'], 'false');
    });
    test('system notifications: never posted, nothing to cancel, show or open', () {
      final a = swift.fixed['pd/alerts']!;
      expect(a['postAlert'], '"unavailable"');
      expect(a['cancelAlert'], 'null');
      expect(a['cancelAllAlerts'], 'null');
      expect(a['activeAlerts'], '[]');
      expect(a['canPostAlerts'], 'false');
      expect(a['takeOpen'], 'null');
      expect(a['serviceRunning'], 'false');
    });
    test('migration: nothing to read, nothing dropped', () {
      expect(swift.fixed['pd/migration'], {'read': 'null', 'drop': '[]'});
    });
    test('service is answered from its `on` argument (as asked = !on)', () {
      expect(swift.implemented['pd/alerts'], contains('service'));
      expect(swift.source, contains('PdIosPolicy.serviceAnswer(on: args?["on"] as? Bool ?? false)'));
    });
    test('no background mode, no system notification is posted', () {
      expect(swift.source, isNot(contains('UNNotificationRequest')));
      expect(swift.source, isNot(contains('.add(UNNotification')));
      expect(swift.source, contains('beginBackgroundTask'));
      expect(swift.source, contains('endBackgroundTask'));
    });
  });

  test('report: what the scan saw', () {
    // Printed for the unit report / integrator; never fails.
    // ignore: avoid_print
    print('swift: ${swift.path}\n'
        'dart calls: ${dart.calls.map((c) => '${c.channel}:${c.method}').toSet().toList()..sort()}\n'
        'kotlin: ${kotlin.methods.map((k, v) => MapEntry(k, v.toList()..sort()))}\n'
        'swift handled: ${swift.handled.map((k, v) => MapEntry(k, v.toList()..sort()))}');
  });
}

// W6D-3: Android auto-grouped an alert with the "Watching" notification
// (`ranker_group`), and a tap on the collapsed bundle opened the app on its
// last screen instead of the session. Android only auto-groups notifications
// that carry no group, so: alerts in their own group with a silent summary
// whose tap opens a session, and the "Watching" notification in another group.
//
// The Kotlin side has no JVM test harness in this repo, so this checks the
// contract in the sources (it runs with the package root as the directory).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// PD_KOTLIN_DIR points it at another tree (e.g. a lane snapshot).
final _dir =
    Platform.environment['PD_KOTLIN_DIR'] ?? 'android/app/src/main/kotlin/com/zico/playdown/mobile';

String _src(String file) => File('$_dir/$file').readAsStringSync();

/// The body of `fun <name>(` in [src], up to the next member `fun` of the
/// object/class (4-space indent; local and companion funs do not end it).
String _fun(String src, String name) {
  final start = src.indexOf(RegExp('fun $name\\('));
  expect(start, isNot(-1), reason: 'fun $name not found');
  final next = src.indexOf(RegExp(r'\n    (private |override )?fun '), start + 1);
  return src.substring(start, next == -1 ? src.length : next);
}

/// The string value of `const val <name> = "..."` in [src].
String? _const(String src, String name) =>
    RegExp('const val $name = "([^"]+)"').firstMatch(src)?.group(1);

void main() {
  final alerts = _src('PdAlerts.kt');
  final service = _src('PdConnectionService.kt');

  test('alerts and the Watching notification have two different explicit groups', () {
    final alertsGroup = _const(alerts, 'GROUP_ALERTS');
    final watchingGroup = _const(alerts, 'GROUP_WATCHING');
    expect(alertsGroup, isNotNull);
    expect(watchingGroup, isNotNull);
    expect(alertsGroup, isNot(watchingGroup));
  });

  test('every alert is posted in the alerts group', () {
    final post = _fun(alerts, 'post');
    expect(post, contains('.setGroup(GROUP_ALERTS)'));
    expect(post, contains('nm.notify(key, idOf(key)'));
    // The summary follows every post (the new alert is passed along).
    expect(post, contains('syncSummary('));
  });

  test('the alerts group has a silent summary whose tap opens a session', () {
    final sync = _fun(alerts, 'syncSummary');
    expect(sync, contains('.setGroup(GROUP_ALERTS)'));
    expect(sync, contains('.setGroupSummary(true)'));
    expect(sync, contains('GROUP_ALERT_CHILDREN'));
    // Opens the newest alert's own tap intent (MainActivity ACTION_OPEN), not
    // the launcher.
    expect(sync, contains('setContentIntent(newest.tap)'));
    // Removed when no alert is left.
    expect(sync, contains('nm.cancel(SUMMARY_TAG, SUMMARY_ID)'));
  });

  test('cancel and cancelAll keep the summary in step', () {
    expect(_fun(alerts, 'cancel'), contains('syncSummary(ctx, removed = setOf(key))'));
    expect(_fun(alerts, 'cancelAll'), contains('nm.cancel(SUMMARY_TAG, SUMMARY_ID)'));
  });

  test('the summary is not reported as an alert', () {
    // active() reads only notifications carrying the kind extra; the summary has none.
    final sync = _fun(alerts, 'syncSummary');
    expect(sync, isNot(contains('EXTRA_KIND')));
  });

  test('the Watching notification is in its own group', () {
    expect(_fun(service, 'note'), contains('.setGroup(PdAlerts.GROUP_WATCHING)'));
  });

  test('opening or swiping an alert updates the summary', () {
    expect(_src('MainActivity.kt'), contains('PdAlerts.cancel(applicationContext, i.getStringExtra(PdAlerts.EXTRA_KEY)'));
    final receiver = _src('PdActionReceiver.kt');
    expect(receiver, contains('PdAlerts.ACTION_DISMISSED'));
    expect(receiver, contains('PdAlerts.syncSummary('));
    expect(_fun(alerts, 'post'), contains('.setDeleteIntent(dismissed)'));
  });

  // W6V-1: the summary read "1 need you · 1 finished" (shade and lock screen).
  test('the mixed summary says "1 needs you", "2 need you"', () {
    final text = _fun(alerts, 'summaryText');
    expect(text, contains('if (needsYou == 1) "needs" else "need"'));
    expect(text, isNot(contains(r'"$needsYou need you · ')));
  });
}

// Notification permission state for P0 (ask once at first open, PAIR-1) and
// P9 (ask again, or open the settings when the system no longer asks).
// Owner: W1-B.

import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'device_name.dart' show appSupportDirProvider;
import 'platform.dart';

/// Whether this platform posts system notifications at all. False on iOS
/// (D-15, REL-2): alerts there are in-app banners only until the APNs relay
/// (phase 6), so the app never shows the system permission dialog on first
/// open (it would promise something the app does not do) and the settings
/// treat notifications as available (the Needs you / Finished switches drive
/// the banners). Tests override it.
final systemNotificationsProvider = Provider<bool>((ref) => defaultTargetPlatform != TargetPlatform.iOS);

/// Whether notifications can show now. `refresh()` after coming back from the
/// settings page (on app resume).
final notifyPermissionProvider = AsyncNotifierProvider<NotifyPermission, bool>(NotifyPermission.new);

class NotifyPermission extends AsyncNotifier<bool> {
  /// The last answer of [ask] in this run; null before any ask.
  NotifyAsk? lastAnswer;

  PdPlatform get _platform => ref.read(pdPlatformProvider);

  Future<File> _flag() async =>
      File(p.join((await ref.read(appSupportDirProvider.future)).path, 'notify_first_ask'));

  @override
  Future<bool> build() => _platform.canNotify();

  /// Re-reads the permission (after the settings page, on resume).
  Future<bool> refresh() async {
    final v = await _platform.canNotify();
    state = AsyncData(v);
    return v;
  }

  /// Shows the system dialog (P9 "ask again"). On [NotifyAsk.permanentlyDenied]
  /// the caller offers [openSettings] instead.
  Future<NotifyAsk> ask() async {
    final r = await _platform.requestNotify();
    lastAnswer = r;
    await _markAsked();
    await refresh();
    return r;
  }

  /// The first-open ask on P0: asks once per install, before pairing. Null
  /// when it was asked before or notifications are already on. A refusal does
  /// not block anything.
  /// A second call in the same run (also while the first is in flight)
  /// answers null.
  Future<NotifyAsk?> askOnceAtFirstOpen() {
    final first = _firstAsk;
    if (first != null) return first.then((_) => null);
    return _firstAsk = _askOnce();
  }

  Future<NotifyAsk?>? _firstAsk;

  Future<NotifyAsk?> _askOnce() async {
    if (!ref.read(systemNotificationsProvider)) return null;
    final f = await _flag();
    if (await f.exists()) return null;
    if (await _platform.canNotify()) {
      await _markAsked();
      state = const AsyncData(true);
      return null;
    }
    return ask();
  }

  Future<void> openSettings() => _platform.openNotificationSettings();

  Future<void> _markAsked() async {
    try {
      final f = await _flag();
      await f.parent.create(recursive: true);
      if (!await f.exists()) await f.writeAsString('1', flush: true);
    } on FileSystemException {
      // asked again next start; harmless
    }
  }
}

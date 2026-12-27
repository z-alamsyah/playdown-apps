// What the alert decision (NOTIF-1) hands on: one alert per session that
// started waiting for you or finished its work, the alerts to take back
// (the session stopped waiting), and what a system notification shows
// (NOTIF-3, posted by the Android side, W6-B).
//
// Owner: W6-A (alerts + banners).

import 'package:flutter/foundation.dart';

import '../../../data/models.dart' show InAppNotification, SessionKind, SessionStatus;
import '../../sessions/data/models.dart' show SessionKey;

/// TR/alerts.rs `Kind`.
enum AlertKind {
  /// Any status → `blocked`.
  needsYou,

  /// `working` → `done`.
  finished;

  /// Wire name in [AlertPost.toArgs] (`needsYou` | `finished`).
  String get wire => name;
}

/// One alert (TR/alerts.rs `Alert`) for the session [session] of computer
/// [computer].
@immutable
class Alert {
  const Alert({
    required this.kind,
    required this.computer,
    required this.session,
    required this.name,
    required this.chat,
    this.ws = 'main',
    this.project = '',
    this.root = '',
    this.row = const {},
    this.again = false,
  });

  /// The session was waiting already, for another request: the alert that is
  /// out for it is replaced, and heard again.
  final bool again;

  final AlertKind kind;
  final String computer;

  /// The desktop's row id.
  final String session;

  /// What the user calls it: `custom` || `title` || `label` (|| id).
  final String name;

  /// A Claude chat (`kind == "claude-ui"`); else a terminal.
  final bool chat;

  /// The Playdown window; "main" when the row has none (TR/alerts.rs).
  final String ws;

  /// The folder's name from `workspaces` ('' when the window is not listed).
  final String project;

  /// The folder's absolute path from `workspaces` ('' when unknown).
  final String root;

  /// The session row as sent (its `pv` is the S-D1 request preview).
  final Map<String, Object?> row;

  SessionKey get key => SessionKey(computer, session);

  /// `"{computer}/{session}"`: the notification key (same key = replace).
  String get notificationKey => alertKeyOf(computer, session);

  SessionKind get sessionKind => chat ? SessionKind.agent : SessionKind.terminal;

  @override
  bool operator ==(Object other) =>
      other is Alert &&
      other.kind == kind &&
      other.computer == computer &&
      other.session == session &&
      other.name == name &&
      other.chat == chat &&
      other.ws == ws &&
      other.project == project &&
      other.root == root;

  @override
  int get hashCode => Object.hash(kind, computer, session, name, chat, ws, project, root);

  @override
  String toString() => 'Alert(${kind.name}, $computer/$session, $name, $project)';
}

/// TR/monitor.rs `notification_key`.
String alertKeyOf(String computer, String session) => '$computer/$session';

/// What one `sessions` list changed.
@immutable
class AlertBatch {
  const AlertBatch({this.alerts = const [], this.withdrawn = const []});

  static const empty = AlertBatch();

  /// New alerts, in the list's order.
  final List<Alert> alerts;

  /// Row ids whose "needs you" alert is over (they left `blocked`, or are
  /// gone).
  final List<String> withdrawn;

  bool get isEmpty => alerts.isEmpty && withdrawn.isEmpty;
}

/// Which alerts the user wants (TR/alerts.rs `Prefs`, minus the background
/// switch, which is W6-C's).
@immutable
class AlertPrefs {
  const AlertPrefs({
    this.needsYou = true,
    this.finished = true,
    this.projectMuted = _never,
    this.sessionMuted = _never,
  });

  static bool _never(String _) => false;

  /// Settings ▸ Needs you.
  final bool needsYou;

  /// Settings ▸ Finished.
  final bool finished;

  /// The project (folder root) is muted. Never asked for an empty root.
  final bool Function(String root) projectMuted;

  /// The session (row id) is muted on this phone (P5 Mute).
  final bool Function(String rowId) sessionMuted;

  bool wants(AlertKind k) => switch (k) {
    AlertKind.needsYou => needsYou,
    AlertKind.finished => finished,
  };
}

/// One saved computer as the alerts need it.
@immutable
class AlertComputer {
  const AlertComputer({required this.id, required this.name});

  final String id;

  /// Display name (alias or the computer's own name).
  final String name;

  @override
  bool operator ==(Object other) => other is AlertComputer && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// One in-app banner (phone P1b) / toast (tablet T3e).
@immutable
class InAppAlert {
  const InAppAlert({
    required this.alert,
    required this.computerName,
    required this.at,
    this.preview,
    this.expiresAt,
  });

  final Alert alert;
  final String computerName;

  /// When it arrived.
  final DateTime at;

  /// Needs you: the request preview (`Allow Bash: \`pnpm test\`?`); null
  /// while unknown.
  final String? preview;

  /// Finished: when it closes by itself (4 s after [at]); null = stays.
  final DateTime? expiresAt;

  String get key => alert.notificationKey;
  SessionKey get session => alert.key;
  AlertKind get kind => alert.kind;

  /// "Project module revamp needs you" / "api tests finished".
  String get title => alert.kind == AlertKind.needsYou ? '${alert.name} needs you' : '${alert.name} finished';

  /// "MacBook Kerja · web-app" (the computer alone when the folder is
  /// unknown).
  String get where => alert.project.isEmpty ? computerName : '$computerName · ${alert.project}';

  /// Remaining time 0..1 at [now] (green line); null when it stays.
  double? remainingAt(DateTime now) {
    final end = expiresAt;
    if (end == null) return null;
    final total = end.difference(at).inMicroseconds;
    if (total <= 0) return 0;
    return (end.difference(now).inMicroseconds / total).clamp(0.0, 1.0);
  }

  /// The chrome model ([timerProgress] = remaining time 0..1).
  InAppNotification toNotification({double? timerProgress}) => InAppNotification(
    title: title,
    where: where,
    status: alert.kind == AlertKind.needsYou ? SessionStatus.needsYou : SessionStatus.finished,
    kind: alert.sessionKind,
    preview: alert.kind == AlertKind.needsYou ? preview : null,
    timerProgress: alert.kind == AlertKind.finished ? (timerProgress ?? 1) : null,
  );

  InAppAlert withPreview(String? p) =>
      InAppAlert(alert: alert, computerName: computerName, at: at, preview: p, expiresAt: expiresAt);

  @override
  String toString() => 'InAppAlert($key, ${alert.kind.name})';
}

/// What a system notification shows (TR/platform.rs `Post`), composed by
/// [composePost]. The Android side (W6-B) posts it; same [key] = replace.
@immutable
class AlertPost {
  const AlertPost({
    required this.key,
    required this.kind,
    required this.title,
    required this.text,
    required this.publicTitle,
    required this.publicText,
    required this.lockVisible,
    required this.computer,
    required this.ws,
    required this.session,
    this.root = '',
    this.req = '',
    this.again = false,
  });

  /// Heard again although a notification with this [key] is out.
  final bool again;

  /// `"{computer}/{session}"`.
  final String key;
  final AlertKind kind;
  final String title;
  final String text;

  /// What the lock screen shows when the details are private.
  final String publicTitle;
  final String publicText;

  /// Settings ▸ Details on the lock screen.
  final bool lockVisible;
  final String computer;
  final String ws;
  final String session;

  /// The folder (tablet open: folder tab + active session); '' when unknown.
  final String root;

  /// The request an Allow / Deny button answers; '' = no buttons.
  final String req;

  /// The `postAlert` channel arguments.
  Map<String, Object?> toArgs() => {
    'key': key,
    'kind': kind.wire,
    'title': title,
    'text': text,
    'publicTitle': publicTitle,
    'publicText': publicText,
    'lockVisible': lockVisible,
    'computer': computer,
    'ws': ws,
    'session': session,
    'root': root,
    'req': req,
    if (again) 'again': true,
  };

  @override
  bool operator ==(Object other) =>
      other is AlertPost && mapEquals(other.toArgs(), toArgs());

  @override
  int get hashCode => Object.hashAll(toArgs().values);

  @override
  String toString() => 'AlertPost($key, $title, $text, req=$req)';
}

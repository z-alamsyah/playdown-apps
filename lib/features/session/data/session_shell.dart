// The session screen shell (SESS-7): what P4's header, the P4a switcher and
// the P5 menu need to know about one session and about every open session
// across the paired computers. Pure data and functions, no Flutter.
//
// Protocol (PD/BRIDGE_PROTOCOL.md): `sessions [{id, label, title?, custom?,
// status idle|working|blocked|done, kind?:"claude-ui", ws}]` and `workspaces
// [{ws, root, name, ...}]`, both resent on every change.
//   display name = custom || title || label
//   blocked → Needs you, working → Working, idle / done → Idle
//
// Owner: W2-C (session screen).

import 'package:flutter/foundation.dart';

import '../../../data/link/link.dart' show Workspace;
import '../../../data/models.dart' show Dot, SessionStatus;
import '../../sessions/data/models.dart' show SessionKey;

// One session key type for the whole app: the sessions data's (W2-A).
export '../../sessions/data/models.dart' show SessionKey;

/// A chat (Claude chat UI, `kind:"claude-ui"`) or a terminal (PTY).
enum ShellKind { chat, terminal }

/// One open session as the session screen shows it.
@immutable
class ShellSession {
  const ShellSession({
    required this.computer,
    required this.id,
    required this.name,
    required this.kind,
    required this.status,
    this.ws = '',
    this.folder,
    this.root,
    this.computerName,
    this.agent = claude,
  });

  static const claude = 'Claude';

  final String computer;
  final String id;

  /// custom || title || label (|| id).
  final String name;
  final ShellKind kind;
  final SessionStatus status;

  /// The Playdown window that owns it (`main`, `win-1`, …).
  final String ws;

  /// The folder's name and absolute path, from `workspaces` (null when the
  /// window is not listed).
  final String? folder;
  final String? root;

  /// What the phone calls the computer (alias || name); null when unknown.
  final String? computerName;

  /// Who a chat is with. Its computer says it in `label`; for a terminal that is
  /// something else, and this stays [claude].
  final String agent;

  SessionKey get key => SessionKey(computer, id);
  bool get isChat => kind == ShellKind.chat;

  /// The small label after the title: chats are "UI" (mockup P4).
  String? get badge => isChat ? 'UI' : null;

  @override
  bool operator ==(Object other) =>
      other is ShellSession &&
      other.computer == computer &&
      other.id == id &&
      other.name == name &&
      other.kind == kind &&
      other.status == status &&
      other.ws == ws &&
      other.folder == folder &&
      other.root == root &&
      other.computerName == computerName &&
      other.agent == agent;

  @override
  int get hashCode => Object.hash(computer, id, name, kind, status, ws, folder, root, computerName, agent);

  @override
  String toString() => 'ShellSession($computer/$id "$name" $kind $status)';
}

String _str(Map<String, Object?> r, String k) => r[k] is String ? r[k] as String : '';

/// custom || title || label || id.
String sessionDisplayName(Map<String, Object?> row) =>
    [_str(row, 'custom'), _str(row, 'title'), _str(row, 'label'), _str(row, 'id')].firstWhere(
      (s) => s.trim().isNotEmpty,
      orElse: () => '',
    );

/// blocked → needs you; working → working; idle, done and anything else → idle.
SessionStatus sessionStatusOf(String status) => switch (status) {
  'blocked' => SessionStatus.needsYou,
  'working' => SessionStatus.working,
  _ => SessionStatus.idle,
};

/// The status dot (yellow = needs you, blue = working, grey = idle).
Dot sessionDot(SessionStatus s) => switch (s) {
  SessionStatus.needsYou => Dot.ask,
  SessionStatus.working => Dot.run,
  SessionStatus.finished => Dot.ok,
  SessionStatus.idle => Dot.off,
};

/// A `sessions` row of [computer] as a [ShellSession]; null when the row has
/// no id. [workspaces] gives the folder name and root of its `ws`.
ShellSession? shellSessionFromRow(
  Map<String, Object?> row, {
  required String computer,
  String? computerName,
  List<Workspace> workspaces = const [],
}) {
  final id = _str(row, 'id');
  if (id.isEmpty) return null;
  final ws = _str(row, 'ws');
  Workspace? w;
  for (final x in workspaces) {
    if (x.ws == ws) {
      w = x;
      break;
    }
  }
  return ShellSession(
    computer: computer,
    id: id,
    name: sessionDisplayName(row),
    kind: _str(row, 'kind') == 'claude-ui' ? ShellKind.chat : ShellKind.terminal,
    status: sessionStatusOf(_str(row, 'status')),
    ws: ws,
    folder: w == null || w.name.isEmpty ? null : w.name,
    root: w == null || w.root.isEmpty ? null : w.root,
    computerName: computerName,
    agent: agentOfChat(_str(row, 'kind') == 'claude-ui', _str(row, 'label')),
  );
}

/// The name of the agent in a chat's row; without one it is Claude.
String agentOfChat(bool chat, String label) => chat && label.trim().isNotEmpty ? label.trim() : ShellSession.claude;

/// Every row of one computer's `sessions` list, in the computer's order.
List<ShellSession> shellSessionsOf(
  List<Map<String, Object?>> rows, {
  required String computer,
  String? computerName,
  List<Workspace> workspaces = const [],
}) => [
  for (final r in rows)
    ?shellSessionFromRow(r, computer: computer, computerName: computerName, workspaces: workspaces),
];

/// "MacBook Kerja · web-app" under the title; " · offline" when the link is
/// down, " · Playdown is closed" when Playdown is not running there (the
/// session list may be stale then).
String sessionWhereLine(ShellSession? s, {String? computerName, bool offline = false, bool playdownClosed = false}) => [
  ?(s?.computerName ?? computerName),
  ?s?.folder,
  if (offline) 'offline' else if (playdownClosed) 'Playdown is closed',
].join(' · ');

// --------------------------------------------------------------- switcher

/// One chip of the P4a switcher.
@immutable
class SwitcherChip {
  const SwitcherChip({required this.key, required this.label, required this.dot, required this.selected});

  final SessionKey key;

  /// The name, plus `" · <computer>"` for a session of another computer.
  final String label;
  final Dot dot;
  final bool selected;

  @override
  bool operator ==(Object other) =>
      other is SwitcherChip && other.key == key && other.label == label && other.dot == dot && other.selected == selected;

  @override
  int get hashCode => Object.hash(key, label, dot, selected);
}

/// The P4a chips for [current] over [all] open sessions (every computer, in
/// order), and the sessions a swipe goes to.
@immutable
class SessionSwitcher {
  const SessionSwitcher({required this.chips, this.previous, this.next});

  final List<SwitcherChip> chips;

  /// Swipe right (finger to the right) → [previous]; swipe left → [next].
  /// Null at either end (the list does not wrap).
  final SessionKey? previous;
  final SessionKey? next;

  int get count => chips.length;

  @override
  bool operator ==(Object other) =>
      other is SessionSwitcher && listEquals(other.chips, chips) && other.previous == previous && other.next == next;

  @override
  int get hashCode => Object.hash(Object.hashAll(chips), previous, next);
}

/// Builds the switcher. A session of another computer than [current]'s gets
/// `" · <computer name>"` after its name (mockup P4a: "Release notes · Mac
/// mini"). When [current] is not in [all] (just closed, or its computer is
/// offline) there is nothing selected and a swipe has no neighbour.
SessionSwitcher buildSwitcher(List<ShellSession> all, SessionKey current) {
  final chips = <SwitcherChip>[];
  var at = -1;
  for (final s in all) {
    final selected = s.key == current;
    if (selected) at = chips.length;
    final other = s.computer != current.computer && (s.computerName?.isNotEmpty ?? false);
    chips.add(
      SwitcherChip(
        key: s.key,
        label: other ? '${s.name} · ${s.computerName}' : s.name,
        dot: sessionDot(s.status),
        selected: selected,
      ),
    );
  }
  return SessionSwitcher(
    chips: List.unmodifiable(chips),
    previous: at > 0 ? chips[at - 1].key : null,
    next: at >= 0 && at < chips.length - 1 ? chips[at + 1].key : null,
  );
}

// ------------------------------------------------------------- lifecycle

/// What the session screen shows for a session it is asked to show.
enum ShellPresence {
  /// Listed by its computer.
  listed,

  /// Not listed, and the computer is not reachable: show what the phone has.
  offline,

  /// Not listed while the computer is up, not seen yet: wait a moment (the
  /// list may still be on its way after the hello).
  waiting,

  /// It was listed and is gone (closed on the computer): leave the screen
  /// (the Tauri app ends the view, Dock.svelte).
  closed,

  /// Never listed while the computer is up, after the wait: "no longer open".
  missing,
}

/// [listed]: the computer lists the session now. [online]: its link is up.
/// [seen]: it was listed while this screen was open. [waited]: the grace
/// time after going online has passed.
ShellPresence shellPresence({required bool listed, required bool online, required bool seen, required bool waited}) {
  if (listed) return ShellPresence.listed;
  if (!online) return ShellPresence.offline;
  if (seen) return ShellPresence.closed;
  return waited ? ShellPresence.missing : ShellPresence.waiting;
}

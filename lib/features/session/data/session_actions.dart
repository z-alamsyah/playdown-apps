// What the P5 session menu asks the computer to do (SESS-7):
//   Rename  {op:"rename", id, name}   ≤ 80 chars after cleaning; "" = the
//           automatic name. Confirmed by the next `sessions` row (`custom`).
//   Stop    chat: {op:"ui_interrupt", id}
//           terminal: Ctrl-C as {op:"input", id, data:"Aw=="} (no terminal
//           interrupt op yet, S-D5 is optional)
//   Close   {op:"close", id}: kills the PTY or the chat.
// None of them has a reply; a view-only device's writes are dropped by the
// companion, so the screen hides them (PAIR-5).
//
// [ShellActions] is a port: the default sends over the app's LinkHub (names
// cleaned by the sessions data's `cleanSessionName`); tests use a fake. The
// sessions data (W2-A) has the same ops on its index (`SessionActions`); the
// integrator may point this port at it.
//
// Owner: W2-C (session screen).

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/link/link.dart' show PdLink;
import '../../../data/providers.dart' show linkProvider;
import '../../sessions/data/format.dart' show cleanSessionName;
import 'session_shell.dart';

abstract class ShellActions {
  /// Asks the computer to name the session [name] (cleaned first; empty =
  /// the automatic name). False when nothing was sent (offline, refused name).
  bool rename(SessionKey key, String name);

  /// Stops what the session is doing: interrupts Claude in a chat, sends
  /// Ctrl-C to a terminal.
  bool stop(SessionKey key, ShellKind kind);

  /// Ends the session on the computer (the process is killed).
  bool close(SessionKey key);
}

/// Sends one op (a JSON line) to [computer]; false when the link is not up.
typedef SessionOpSender = bool Function(String computer, Map<String, Object?> op);

/// [ShellActions] over each computer's link ([PdLink.send]).
class LinkShellActions implements ShellActions {
  LinkShellActions(this.send);

  final SessionOpSender send;

  /// Ctrl-C (ETX) for a terminal's `input`.
  static final ctrlC = base64.encode(const [3]);

  @override
  bool rename(SessionKey key, String name) {
    if (name.length > 1024) return false; // the desktop refuses it (tab_name)
    return send(key.computer, {'op': 'rename', 'id': key.id, 'name': cleanSessionName(name)});
  }

  @override
  bool stop(SessionKey key, ShellKind kind) => send(key.computer, switch (kind) {
    ShellKind.chat => {'op': 'ui_interrupt', 'id': key.id},
    ShellKind.terminal => {'op': 'input', 'id': key.id, 'data': ctrlC},
  });

  @override
  bool close(SessionKey key) => send(key.computer, {'op': 'close', 'id': key.id});
}

final shellActionsProvider = Provider<ShellActions>(
  (ref) => LinkShellActions((c, op) => ref.read(linkProvider(c)).send(op)),
);

// What the sessions data needs from one computer's link, so the index, the
// actions, the history and the pending peek can be tested without sockets.
// [PdSessionLink] adapts the app's PdLink.
//
// Owner: W2-A (sessions data).

import '../../../data/link/link.dart';
import '../../../data/sync/models.dart' show Json;

abstract interface class SessionLink {
  LinkStatus get status;
  Stream<LinkStatus> get statusChanges;

  /// Sends one op; false when not connected.
  bool send(Json obj);

  /// Calls [fn] for every event named [ev] (`hello`, `playdown`,
  /// `workspaces`, `ui`, `ui_history`, `open`, `close`, …); returns the
  /// unsubscriber.
  void Function() on(String ev, void Function(Json ev) fn);

  /// The `rpc` op; throws [LinkError] with the computer's message.
  Future<Object?> rpc(String cmd, Json args, {Duration timeout});
}

/// [SessionLink] over a [PdLink]. Equal when it wraps the same link (a
/// forgotten and re-added computer gets a new one).
class PdSessionLink implements SessionLink {
  PdSessionLink(this.link);

  final PdLink link;

  @override
  LinkStatus get status => link.status;

  @override
  Stream<LinkStatus> get statusChanges => link.statusChanges;

  @override
  bool send(Json obj) => link.send(obj);

  @override
  void Function() on(String ev, void Function(Json ev) fn) => link.on(ev, fn);

  @override
  Future<Object?> rpc(String cmd, Json args, {Duration timeout = const Duration(seconds: 30)}) =>
      link.rpc<Object?>(cmd, args, timeout);

  @override
  bool operator ==(Object other) => other is PdSessionLink && identical(other.link, link);

  @override
  int get hashCode => identityHashCode(link);
}

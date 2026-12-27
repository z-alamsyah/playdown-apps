// What the files data needs from one computer's link, so the repo, the doc
// store and the folder views can be tested without sockets. [PdFilesLink]
// adapts the app's PdLink.
//
// Owner: W4-A (files data).

import '../../../data/link/link.dart';
import '../../../data/sync/models.dart' show Json;

abstract interface class FilesLink {
  LinkStatus get status;
  Stream<LinkStatus> get statusChanges;

  /// Calls [fn] for every event named [ev] (`fs_change`, `open`, `close`,
  /// `playdown`); returns the unsubscriber.
  void Function() on(String ev, void Function(Json ev) fn);

  /// The `rpc` op; throws [LinkError] with the computer's message.
  Future<Object?> rpc(String cmd, Json args, {Duration timeout});
}

/// [FilesLink] over a [PdLink]. Equal when it wraps the same link (a
/// forgotten and re-added computer gets a new one).
class PdFilesLink implements FilesLink {
  PdFilesLink(this.link);

  final PdLink link;

  @override
  LinkStatus get status => link.status;

  @override
  Stream<LinkStatus> get statusChanges => link.statusChanges;

  @override
  void Function() on(String ev, void Function(Json ev) fn) => link.on(ev, fn);

  @override
  Future<Object?> rpc(String cmd, Json args, {Duration timeout = const Duration(seconds: 30)}) =>
      link.rpc<Object?>(cmd, args, timeout);

  @override
  bool operator ==(Object other) => other is PdFilesLink && identical(other.link, link);

  @override
  int get hashCode => identityHashCode(link);
}

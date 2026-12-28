// What the editor needs from a computer's link: `rpc` calls (file read,
// write, git HEAD, picture, stat), the live / view-only state, and its
// events (`fs_change` to reload a clean file, `hello` after a reconnect).
// A port, so tests run against a fake computer; [PdEditorLink] adapts the
// real PdLink.
//
// Owner: W4-C (editor).

import '../../../app/di/di.dart';
import '../../../data/link/link.dart' show PdLink, LinkError;
import '../../../data/link/link.dart';
import '../../../data/sync/models.dart' show Json;

abstract class EditorLink {
  /// Connected now.
  bool get online;

  /// This device may only look (writes are refused by the computer).
  bool get viewOnly;

  /// Runs an allowlisted Playdown command (`rpc` op). Throws with the
  /// computer's error text (e.g. `not available remotely: stat`).
  Future<Object?> rpc(String cmd, Json args, {Duration timeout = const Duration(seconds: 30)});

  /// Every event named [ev] (`fs_change`, `hello`, `close`); returns the
  /// function that stops listening.
  void Function() on(String ev, void Function(Json ev) fn);
}

/// The real link of one computer.
class PdEditorLink implements EditorLink {
  PdEditorLink(this.link);

  final PdLink link;

  @override
  bool get online => link.online;

  @override
  bool get viewOnly => link.viewOnly;

  @override
  Future<Object?> rpc(String cmd, Json args, {Duration timeout = const Duration(seconds: 30)}) =>
      link.rpc<Object?>(cmd, args, timeout);

  @override
  void Function() on(String ev, void Function(Json ev) fn) => link.on(ev, fn);
}

/// Nothing can be changed on computer [id] now: this device may only look, or
/// the computer is not connected.
class EditorReadOnlyCubit extends AppCubit<bool> {
  EditorReadOnlyCubit(Deps deps, this.id) : super(_now(deps.read<EditorLink>(id))) {
    final link = deps.read<EditorLink>(id);
    for (final ev in const ['open', 'hello', 'close']) {
      onClose(link.on(ev, (_) => emit(_now(link))));
    }
  }

  static bool _now(EditorLink link) => link.viewOnly || !link.online;

  final String id;
}

/// The text of an rpc failure as the computer (or the link) gave it.
String rpcErrorText(Object e) {
  if (e is LinkError) return e.message;
  final s = e.toString();
  return s.startsWith('Exception: ') ? s.substring(11) : s;
}

void registerEditorDataEditorLink(Deps deps) {
  deps.keyed<EditorReadOnlyCubit, String>(EditorReadOnlyCubit.new);
  // The editor's link to one computer (by computer id). Tests override it
  // with a fake computer.
  deps.keyed<EditorLink, String>((deps, computer) => PdEditorLink(deps.read<PdLink>(computer)));
}

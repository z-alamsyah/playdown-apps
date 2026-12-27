// Feature providers of the session screen (P4, P4a, P5; SESS-7).
//
// Live data comes from the paired computers (W1-D's [savedListProvider]) and
// each computer's link status ([computerLinkStatusProvider]: `sessions`,
// `workspaces`, online, view-only). The screens read only the providers
// below; widget tests override them (or the computers' ports) with fakes.
// The mock session screen (goldens, gallery) does not read them.
//
// Owner: W2-C (session screen).

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/link/link.dart' show LinkStatus;
import '../../../data/mock/fixtures.dart' show Mock;
import '../../computers/ui/providers.dart'
    show computerLinkStatusProvider, computerViewOnlyProvider, computersLiveProvider, savedListProvider;
import '../../sessions/data/providers.dart' show sessionsOfComputerProvider;
import 'session_shell.dart';

/// What the session screen needs to know about a computer.
class ShellComputer {
  const ShellComputer({
    required this.id,
    this.name,
    this.online = false,
    this.viewOnly = false,
    this.saved = false,
    this.playdownClosed = false,
  });

  final String id;

  /// alias || name; null when the phone does not know the computer (a
  /// `/dev` link).
  final String? name;
  final bool online;

  /// The device may only look: write items are hidden (PAIR-5).
  final bool viewOnly;

  /// A paired computer the phone keeps.
  final bool saved;

  /// Connected, but Playdown is not running there (S-C4): its last session
  /// list is stale.
  final bool playdownClosed;

  /// The computer's session list can be trusted now.
  bool get live => online && !playdownClosed;

  @override
  bool operator ==(Object other) =>
      other is ShellComputer &&
      other.id == id &&
      other.name == name &&
      other.online == online &&
      other.viewOnly == viewOnly &&
      other.saved == saved &&
      other.playdownClosed == playdownClosed;

  @override
  int get hashCode => Object.hash(id, name, online, viewOnly, saved, playdownClosed);
}

/// Playdown is closed on a connected computer (S-C4: `hello.playdown` and
/// `{"ev":"playdown","up"}`). The sessions index (W2-A) follows these from
/// the first hello, so it is read from there; the companion does not resend
/// an empty list when Playdown goes, so the link's last list is stale then.
final playdownClosedProvider = Provider.family<bool, String>(
  (ref, id) => ref.watch(sessionsOfComputerProvider(id).select((c) => c?.playdownClosed ?? false)),
);

/// One computer as the session screen sees it.
final shellComputerProvider = Provider.family<ShellComputer, String>((ref, id) {
  String? name;
  var saved = false;
  for (final c in ref.watch(savedListProvider)) {
    if (c.id == id) {
      name = c.displayName;
      saved = true;
      break;
    }
  }
  final st = ref.watch(computerLinkStatusProvider(id).select((s) => (s.online, s.viewOnly)));
  // The stored access holds until the computer's hello (W1-D), then the hello.
  final viewOnly = st.$2 || (saved && ref.watch(computerViewOnlyProvider(id)));
  return ShellComputer(
    id: id,
    name: name,
    online: st.$1,
    viewOnly: viewOnly,
    saved: saved,
    playdownClosed: st.$1 && ref.watch(playdownClosedProvider(id)),
  );
});

List<ShellSession> _sessionsIn(LinkStatus s, String computer, String? name) =>
    shellSessionsOf(s.sessions, computer: computer, computerName: name, workspaces: s.workspaces);

/// Every session one computer lists now (its last list while offline).
final computerShellSessionsProvider = Provider.family<List<ShellSession>, String>((ref, id) {
  final name = ref.watch(shellComputerProvider(id).select((c) => c.name));
  final st = ref.watch(computerLinkStatusProvider(id).select((s) => (s.sessions, s.workspaces)));
  if (st.$1.isEmpty) {
    // Offline since the app started: the last ones this device saw.
    final kept = ref.watch(sessionsOfComputerProvider(id))?.sessions ?? const [];
    return [
      for (final s in kept)
        if (s.cached)
          ShellSession(
            computer: id,
            id: s.id,
            name: s.name,
            kind: s.chat ? ShellKind.chat : ShellKind.terminal,
            status: s.status,
            ws: s.ws,
            folder: s.folderName.isEmpty ? null : s.folderName,
            root: s.root,
            computerName: name,
          ),
    ];
  }
  return shellSessionsOf(st.$1, computer: id, computerName: name, workspaces: st.$2);
});

/// The session [key] as its computer lists it; null when not listed.
final shellSessionProvider = Provider.family<ShellSession?, SessionKey>((ref, key) {
  for (final s in ref.watch(computerShellSessionsProvider(key.computer))) {
    if (s.id == key.id) return s;
  }
  return null;
});

/// Every open session on the paired computers that are online (with
/// Playdown running), computer by computer (in the saved order), each in its
/// computer's order.
final openSessionsProvider = Provider<List<ShellSession>>((ref) {
  final out = <ShellSession>[];
  for (final c in ref.watch(savedListProvider)) {
    final st = ref.watch(computerLinkStatusProvider(c.id));
    if (!st.online || ref.watch(playdownClosedProvider(c.id))) continue;
    out.addAll(_sessionsIn(st, c.id, c.displayName));
  }
  return List.unmodifiable(out);
});

/// The P4a chips and the swipe neighbours for the session on screen. Its own
/// computer's sessions are included even while that computer is offline or
/// not saved (a `/dev` link), so the current chip is there when it was
/// listed last; not while Playdown is closed there (nothing is open then).
final sessionSwitcherProvider = Provider.family<SessionSwitcher, SessionKey>((ref, key) {
  var all = ref.watch(openSessionsProvider);
  if (!all.any((s) => s.computer == key.computer) && !ref.watch(shellComputerProvider(key.computer)).playdownClosed) {
    all = [...all, ...ref.watch(computerShellSessionsProvider(key.computer))];
  }
  return buildSwitcher(all, key);
});

/// Whether P4 for a session of [computer] shows the live screen: the app
/// runs on live data, and the computer is a paired one or at least not one
/// of the mock computers (a stale link to a forgotten computer shows the live
/// screen's offline / "no longer open" state, never mock data). Otherwise
/// (goldens, the gallery, mock ids in device shots) P4 shows the mock
/// transcript.
final sessionLiveProvider = Provider.family<bool, String>((ref, computer) {
  if (!ref.watch(computersLiveProvider)) return false;
  if (ref.watch(savedListProvider).any((c) => c.id == computer)) return true;
  return !Mock.computers.any((c) => c.id == computer);
});

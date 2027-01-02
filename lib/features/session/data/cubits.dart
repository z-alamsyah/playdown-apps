// Feature cubits of the session screen (P4, P4a, P5; SESS-7).
//
// Live data comes from the paired computers (W1-D's [SavedListCubit]) and
// each computer's link status ([ComputerLinkStatusCubit]: `sessions`,
// `workspaces`, online, view-only). The screens read only the cubits
// below; widget tests override them (or the computers' ports) with fakes.
// The mock session screen (goldens, gallery) does not read them.
//
// Owner: W2-C (session screen).

import '../../../app/di/di.dart';
import '../../../data/link/link.dart' show LinkStatus;
import '../../../data/sync/chat_sync.dart' show ChatRef;
import '../../../data/mock/fixtures.dart' show Mock;
import '../../computers/ui/cubits.dart';
import '../../sessions/data/cubits.dart';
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
class PlaydownClosedCubit extends ComputedCubit<bool> {
  PlaydownClosedCubit(Deps deps, String id) : super(deps, (deps) => deps.select((SessionsOfComputerCubit c) => c.state?.playdownClosed ?? false, id));
}

/// One computer as the session screen sees it.
class ShellComputerCubit extends ComputedCubit<ShellComputer> {
  ShellComputerCubit(Deps deps, String id)
    : super(deps, (deps) {
        String? name;
        var saved = false;
        for (final c in deps.watch<SavedListCubit>().state) {
          if (c.id == id) {
            name = c.displayName;
            saved = true;
            break;
          }
        }
        final st = deps.select((ComputerLinkStatusCubit c) => (c.state.online, c.state.viewOnly), id);
        // The stored access holds until the computer's hello (W1-D), then the hello.
        final viewOnly = st.$2 || (saved && deps.watch<ComputerViewOnlyCubit>(id).state);
        return ShellComputer(
          id: id,
          name: name,
          online: st.$1,
          viewOnly: viewOnly,
          saved: saved,
          playdownClosed: st.$1 && deps.watch<PlaydownClosedCubit>(id).state,
        );
      });
}

List<ShellSession> _sessionsIn(LinkStatus s, String computer, String? name) =>
    shellSessionsOf(s.sessions, computer: computer, computerName: name, workspaces: s.workspaces);

/// Every session one computer lists now (its last list while offline).
class ComputerShellSessionsCubit extends ComputedCubit<List<ShellSession>> {
  ComputerShellSessionsCubit(Deps deps, String id)
    : super(deps, (deps) {
        final name = deps.select((ShellComputerCubit c) => c.state.name, id);
        final st = deps.select((ComputerLinkStatusCubit c) => (c.state.sessions, c.state.workspaces), id);
        if (st.$1.isEmpty) {
          // Offline since the app started: the last ones this device saw.
          final kept = deps.watch<SessionsOfComputerCubit>(id).state?.sessions ?? const [];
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
                  agent: agentOfChat(s.chat, s.label),
                ),
          ];
        }
        return shellSessionsOf(st.$1, computer: id, computerName: name, workspaces: st.$2);
      });
}

/// The session [key] as its computer lists it; null when not listed.
class ShellSessionCubit extends ComputedCubit<ShellSession?> {
  ShellSessionCubit(Deps deps, SessionKey key)
    : super(deps, (deps) {
        for (final s in deps.watch<ComputerShellSessionsCubit>(key.computer).state) {
          if (s.id == key.id) return s;
        }
        return null;
      });
}

/// Who [chat] is with, for the texts of the chat: 'Claude', 'OpenCode'.
class ChatAgentCubit extends ComputedCubit<String> {
  ChatAgentCubit(Deps deps, ChatRef chat)
    : this.by(
        deps,
        (deps) =>
            deps.watch<ShellSessionCubit>(SessionKey(chat.computer, chat.rowId)).state?.agent ?? ShellSession.claude,
      );

  /// For an app with another list of sessions (Playdown for the Mac).
  ChatAgentCubit.by(super.deps, super.compute);
}

/// Every open session on the paired computers that are online (with
/// Playdown running), computer by computer (in the saved order), each in its
/// computer's order.
class OpenSessionsCubit extends ComputedCubit<List<ShellSession>> {
  OpenSessionsCubit(Deps deps)
    : super(deps, (deps) {
        final out = <ShellSession>[];
        for (final c in deps.watch<SavedListCubit>().state) {
          final st = deps.watch<ComputerLinkStatusCubit>(c.id).state;
          if (!st.online || deps.watch<PlaydownClosedCubit>(c.id).state) continue;
          out.addAll(_sessionsIn(st, c.id, c.displayName));
        }
        return List.unmodifiable(out);
      });
}

/// The P4a chips and the swipe neighbours for the session on screen. Its own
/// computer's sessions are included even while that computer is offline or
/// not saved (a `/dev` link), so the current chip is there when it was
/// listed last; not while Playdown is closed there (nothing is open then).
class SessionSwitcherCubit extends ComputedCubit<SessionSwitcher> {
  SessionSwitcherCubit(Deps deps, SessionKey key)
    : super(deps, (deps) {
        var all = deps.watch<OpenSessionsCubit>().state;
        if (!all.any((s) => s.computer == key.computer) && !deps.watch<ShellComputerCubit>(key.computer).state.playdownClosed) {
          all = [...all, ...deps.watch<ComputerShellSessionsCubit>(key.computer).state];
        }
        return buildSwitcher(all, key);
      });
}

/// Whether P4 for a session of [computer] shows the live screen: the app
/// runs on live data, and the computer is a paired one or at least not one
/// of the mock computers (a stale link to a forgotten computer shows the live
/// screen's offline / "no longer open" state, never mock data). Otherwise
/// (goldens, the gallery, mock ids in device shots) P4 shows the mock
/// transcript.
class SessionLiveCubit extends ComputedCubit<bool> {
  SessionLiveCubit(Deps deps, String computer)
    : super(deps, (deps) {
        if (!deps.read<ComputersLive>().it) return false;
        if (deps.watch<SavedListCubit>().state.any((c) => c.id == computer)) return true;
        return !Mock.computers.any((c) => c.id == computer);
      });
}

void registerSessionData(Deps deps) {
  deps.keyed<PlaydownClosedCubit, String>(PlaydownClosedCubit.new);
  deps.keyed<ShellComputerCubit, String>(ShellComputerCubit.new);
  deps.keyed<ComputerShellSessionsCubit, String>(ComputerShellSessionsCubit.new);
  deps.keyed<ShellSessionCubit, SessionKey>(ShellSessionCubit.new);
  deps.keyed<ChatAgentCubit, ChatRef>(ChatAgentCubit.new);
  deps.lazy<OpenSessionsCubit>(OpenSessionsCubit.new);
  deps.keyed<SessionSwitcherCubit, SessionKey>(SessionSwitcherCubit.new);
  deps.keyed<SessionLiveCubit, String>(SessionLiveCubit.new);
}

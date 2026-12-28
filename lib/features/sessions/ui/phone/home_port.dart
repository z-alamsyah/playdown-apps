// The seam between the phone home screens (P1, P2, P3, P3b, P3c) and the
// live sessions data (W2-A `SessionsIndex` + actions, wired by the
// integrator). The screens read only these cubits:
//
//   PhoneHomeComputersCubit      List<HomeComputer>  paired computers + link state
//   PhoneHomeFoldersCubit        List<HomeFolder>    open windows, then closed
//                                                    folders seen / typed before,
//                                                    cached for offline computers
//   PhoneHomeSessionsCubit       List<HomeSession>   every computer's `sessions`
//   PhoneSessionsPort            PhoneSessionsPort   actions (allow, deny, new
//                                                    chat / terminal, resume,
//                                                    history, open folder, list_dir)
//
// Every default is the live adapter over the sessions index (home_live.dart),
// which serves the mock fixtures while the sessions data is not live
// (goldens, the gallery, widget tests of other groups). Derived cubits (needs-you count, filter, last "Where") are
// computed here and are not overridden.
//
// Owner: W2-B (phone home + new session).

import '../../../../app/di/di.dart';
import '../../../../data/models.dart' show SessionStatus;
import '../../../prefs/prefs_store.dart';
import 'home_live.dart';
import 'home_mock.dart';
import 'home_models.dart';

/// What the home screens can ask of the computers. Live: an adapter over the
/// sessions index (W2-A). Mock: [MockPhoneSessions].
abstract class PhoneSessionsPort {
  /// True for live data. Decides the filter's first state (the mockup's
  /// "MacBook Kerja + web-app" in mock mode, nothing picked when live).
  bool get live;

  /// `{op:"ui_allow", id, req}`. No reply: the next `sessions` row leaving
  /// `blocked` is the answer; a stale `req` is ignored by the computer.
  Future<void> allow(String computerId, String sessionId, String req);

  /// `{op:"ui_deny", id, req}`.
  Future<void> deny(String computerId, String sessionId, String req);

  /// `{op:"ui_open", ws}` (D-4: Agent = the chat UI), then waits up to 8 s
  /// for a new session id in that `ws`. Null when none showed up.
  Future<String?> newChat(String computerId, String ws);

  /// `{op:"open", ws, agent:false}`, then waits up to 8 s like [newChat].
  Future<String?> newTerminal(String computerId, String ws);

  /// `{op:"ui_open", ws, resume:<historyId>}`, then waits up to 8 s for the
  /// new id. (A row that is still open — `rid` — is opened by the screen
  /// without calling this.)
  Future<String?> resume(String computerId, String ws, String historyId);

  /// `{op:"ui_history", ws}` for an open folder (S-D3: `cwd` for a closed one,
  /// `find` for content search, `before` for paging past 60). Matches the
  /// answer's `cwd` to the folder root. Throws [HistoryTimeout] after 10 s
  /// without an answer, [SessionsActionError] when it cannot ask.
  Future<HistoryPage> history(HomeFolder folder, {String? find, DateTime? before});

  /// The computer searches transcripts (`ui_history find`, S-D3).
  bool canSearchHistory(String computerId);

  /// rpc `workspace_open {path}`, then waits (15 s) until the computer lists
  /// the window. Returns its `ws`. Throws [SessionsActionError] with the
  /// person-readable text ("There is no folder X on Y.", …).
  Future<String> openFolder(String computerId, String root);

  /// rpc `list_dir {path}` (S-D6a): the folders inside [path]. Null when the
  /// computer cannot list (older desktop): the screen falls back to a typed
  /// path. Throws [SessionsActionError] for other errors.
  Future<List<DirEntry>?> listDir(String computerId, String path);

  /// The computer user's home folder (`hello.home`, S-C7), null when unknown.
  String? home(String computerId);

  /// Remembers a folder a session was started in (recent list, `pd-recent`).
  void rememberFolder(String computerId, String root);
}

// ------------------------------------------------------------- data cubits

// Each default is the live adapter (home_live.dart), which serves the design
// fixtures while the sessions data is not live (goldens, gallery, tests).

/// The paired computers (mock: the fixtures).
class PhoneHomeComputersCubit extends ComputedCubit<List<HomeComputer>> {
  PhoneHomeComputersCubit(Deps deps) : super(deps, liveHomeComputers);
}

/// Every computer's folders: open windows first, then closed folders seen or
/// typed before ([HomeFolder.recent]); an offline computer keeps its last list.
class PhoneHomeFoldersCubit extends ComputedCubit<List<HomeFolder>> {
  PhoneHomeFoldersCubit(Deps deps) : super(deps, liveHomeFolders);
}

/// Every computer's sessions.
class PhoneHomeSessionsCubit extends ComputedCubit<List<HomeSession>> {
  PhoneHomeSessionsCubit(Deps deps) : super(deps, liveHomeSessions);
}

// ---------------------------------------------------------- derived cubits

/// One computer by id, null when unknown.
class PhoneHomeComputerCubit extends ComputedCubit<HomeComputer?> {
  PhoneHomeComputerCubit(Deps deps, String id)
    : super(deps, (deps) {
        for (final c in deps.watch<PhoneHomeComputersCubit>().state) {
          if (c.id == id) return c;
        }
        return null;
      });
}

/// Sessions waiting for an answer on every computer (nav badge on Sessions).
class PhoneNeedsYouCountCubit extends ComputedCubit<int> {
  PhoneNeedsYouCountCubit(Deps deps) : super(deps, (deps) => deps.watch<PhoneHomeSessionsCubit>().state.where((s) => s.status == SessionStatus.needsYou).length);
}

/// True when some computer lets this device start sessions (FAB shown):
/// view-only computers hide every write control (PAIR-5).
class PhoneCanWriteCubit extends ComputedCubit<bool> {
  PhoneCanWriteCubit(Deps deps) : super(deps, (deps) => deps.watch<PhoneHomeComputersCubit>().state.any((c) => !c.viewOnly));
}

/// The folder of the last session started from the New session sheet.
final lastWhereKey = PrefKey<FolderRef?>.custom('sessions.phone.lastWhere', null, FolderRef.fromJson);

/// The folder New session opens with: the last one used when it is still
/// known, else the first open folder of a computer that can start sessions,
/// else any open folder, else any folder; null when there is none.
class DefaultWhereCubit extends ComputedCubit<FolderRef?> {
  DefaultWhereCubit(Deps deps)
    : super(deps, (deps) {
        final folders = deps.watch<PhoneHomeFoldersCubit>().state;
        final computers = deps.watch<PhoneHomeComputersCubit>().state;
        final last = deps.watchPref(lastWhereKey);
        return pickDefaultWhere(folders, computers, last);
      });
}

/// See [DefaultWhereCubit].
FolderRef? pickDefaultWhere(List<HomeFolder> folders, List<HomeComputer> computers, FolderRef? last) {
  final known = {for (final c in computers) c.id: c};
  if (last != null && known.containsKey(last.computerId)) {
    if (folders.any((f) => f.ref == last) || known[last.computerId]!.canStart) return last;
  }
  for (final c in computers) {
    if (!c.canStart) continue;
    for (final f in folders) {
      if (f.computerId == c.id && f.open) return f.ref;
    }
  }
  for (final f in folders) {
    if (f.open && known.containsKey(f.computerId)) return f.ref;
  }
  for (final f in folders) {
    if (known.containsKey(f.computerId)) return f.ref;
  }
  return null;
}

/// The folder [ref] from [folders], or a closed folder made from its root
/// (a typed path, or a folder no longer listed).
HomeFolder folderFor(List<HomeFolder> folders, FolderRef ref, {String? home}) {
  for (final f in folders) {
    if (f.ref == ref) return f;
  }
  return HomeFolder(
    computerId: ref.computerId,
    root: ref.root,
    name: folderNameOf(ref.root),
    displayPath: shortHomePath(ref.root, home: home),
    recent: true,
  );
}

void registerSessionsHomePort(Deps deps) {
  deps.lazy<PhoneHomeComputersCubit>(PhoneHomeComputersCubit.new);
  deps.lazy<PhoneHomeFoldersCubit>(PhoneHomeFoldersCubit.new);
  deps.lazy<PhoneHomeSessionsCubit>(PhoneHomeSessionsCubit.new);
  // Actions on the computers.
  deps.lazy<PhoneSessionsPort>((deps) => livePhoneSessionsPort(deps));
  deps.keyed<PhoneHomeComputerCubit, String>(PhoneHomeComputerCubit.new);
  deps.lazy<PhoneNeedsYouCountCubit>(PhoneNeedsYouCountCubit.new);
  deps.lazy<PhoneCanWriteCubit>(PhoneCanWriteCubit.new);
  deps.lazy<DefaultWhereCubit>(DefaultWhereCubit.new);
}

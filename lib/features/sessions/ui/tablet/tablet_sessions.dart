// What the tablet screens (T1 Home, T2 New session, T3 workspace frame and
// the folder bar) read about sessions and folders, on top of the sessions
// data (W2-A, lib/features/sessions/data): LiveSession / LiveFolder keyed by
// computer + id / computer + root, live from every paired computer or the
// design fixtures while the computers are not wired (goldens, gallery).
//
// Only tablet-specific choices live here: which folders the folder bar
// shows, where a tap goes, the tab look of a session.
//
// Owner: W2-D (tablet home + workspace frame).

import '../../../../app/di/di.dart';
import '../../../../app/router.dart';
import '../../../../data/mock/fixtures.dart';
import '../../../../data/models.dart';
import '../../../../data/sync/chat_sync.dart' show ChatRef;
import '../../../prefs/prefs_store.dart';
import '../../data/sessions.dart';
import 'folder_order.dart';

// ============================================================== helpers

/// The mock folder id of a folder bar tab drawn in the design (folder name
/// + computer name); null when no fixture matches.
String? mockFolderIdOfTab(FolderTab tab) {
  for (final f in Mock.folders) {
    if (f.name != tab.folder) continue;
    for (final c in Mock.computers) {
      if (c.id == f.computerId && c.name == tab.computer) return f.id;
    }
  }
  return null;
}

/// T3 on the mock folder [mockId] (the old one-id form the router redirects),
/// with [session]'s tab active.
String mockFolderLocation(String mockId, {String? session}) {
  final base = Routes.tFolder(mockId);
  return session == null ? base : '$base?session=${Uri.encodeQueryComponent(session)}';
}

extension TabletFolderNav on LiveFolder {
  /// T3 on this folder, with [session]'s tab active.
  String location({String? session}) {
    final id = mockId;
    if (id != null) return mockFolderLocation(id, session: session);
    return Routes.tFolderOf(computer, root, session: session);
  }

  /// The folder bar tab (the yellow count only when someone waits).
  FolderTab tab({bool active = false, String? sub}) =>
      FolderTab(
        name,
        computerName,
        count: blocked > 0 ? blocked : null,
        active: active,
        sub: sub ?? (cached ? 'offline' : '$sessions session${sessions == 1 ? '' : 's'}'),
        id: root,
      );

  /// Open on the computer now (a window), not a cached copy.
  bool get live => open && !cached && ws != null;
}

extension TabletSessionNav on LiveSession {
  /// T3 on this session's folder with its tab active; the computers page
  /// when its folder is not known.
  String get location {
    final mock = mockFolderId;
    if (mock != null) return mockFolderLocation(mock, session: id);
    final r = root;
    if (r == null || r.isEmpty) return Routes.tComputers;
    return Routes.tFolderOf(computer, r, session: id);
  }

  /// Agent icon for chats and agent terminals (S-D1 `agent`).
  bool get agentIcon => chat || agent;

  /// Status dot of the tab icon.
  Dot get dot => switch (status) {
    SessionStatus.needsYou => Dot.ask,
    SessionStatus.working => Dot.run,
    SessionStatus.finished => Dot.ok,
    SessionStatus.idle => Dot.off,
  };

  /// The chat behind an agent tab.
  ChatRef? get chatRef => chat ? ChatRef(computer, id) : null;
}

// ============================================================ cubits

/// The folders on the folder bar: every folder open on a connected computer,
/// plus the last folders of a computer that is away, computer by computer, in
/// the order they were dragged to
/// (mock: the design's three tabs).
class TabletFolderBarCubit extends ComputedCubit<List<LiveFolder>> {
  TabletFolderBarCubit(Deps deps)
    : super(deps, (deps) {
        final folders = deps.watch<SessionFoldersCubit>().state;
        final order = deps.watchPref(folderOrderPref);
        if (!deps.read<SessionsLive>().it) {
          return arrangeFolders([
            for (final t in Mock.folderTabs)
              for (final f in folders)
                if (f.mockId != null && f.mockId == mockFolderIdOfTab(t)) f,
          ], order);
        }
        // A computer that cannot be reached keeps its last folders on the bar
        // (from the phone's copy), so they are there even when it was already
        // offline when the app opened; Playdown closed (link up) drops them.
        bool away(String cid) {
          final c = deps.watch<SessionsOfComputerCubit>(cid).state;
          return c != null && !c.online && !c.removed;
        }

        return arrangeFolders([for (final f in folders) if (f.live || (f.cached && away(f.computer))) f], order);
      });
}

/// The folders a new session can start in on computer [cid]: its open
/// windows (T2 Folder column).
class TabletOpenFoldersCubit extends ComputedCubit<List<LiveFolder>> {
  TabletOpenFoldersCubit(Deps deps, String cid)
    : super(deps, (deps) {
        final c = deps.watch<SessionsOfComputerCubit>(cid).state;
        if (c == null) return const [];
        return [for (final f in c.folders) if (f.open && !f.cached && f.ws != null) f];
      });
}

void registerSessionsTabletSessions(Deps deps) {
  deps.lazy<TabletFolderBarCubit>(TabletFolderBarCubit.new);
  deps.keyed<TabletOpenFoldersCubit, String>(TabletOpenFoldersCubit.new);
}

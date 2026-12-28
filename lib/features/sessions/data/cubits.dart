// The cubits of the sessions data. Screens read these; nothing else.
//
// Live or mock: while the app is not wired to the saved computers
// (`ComputerStoreSeam` is null: goldens, the gallery, other units'
// widget tests) every cubit returns the design's fixtures (mock.dart), so
// goldens stay as they are without any override. main.dart's existing seam
// override turns the live index on. Tests can also put in:
//
//   make<SessionsSnapshotCubit>((deps) => SessionsSnapshotCubit(deps, snapshot)),
//   make<SessionFilterCubit>((deps) => SessionFilterCubit(deps, filter)),
//   stubWith<SessionHistoryCubit>((deps, q) async => page),
//   stubWith<PendingPeekCubit>((deps, key) async => request),
//   put(SessionsLive(true)),   // live paths with fakes
//   put(SessionLinkOf((cid) => fakeLink)),
//
// Owner: W2-A (sessions data).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../app/di/di.dart';
import '../../../data/cubits.dart';
import '../../../data/mock/fixtures.dart';
import '../../../data/offline/offline_store.dart';
import '../../computers/data/computer.dart' show SavedComputer;
import '../../computers/ui/wiring.dart';
import '../../offline_copy/data/offline_copies.dart';
import '../../prefs/prefs_store.dart';
import 'actions.dart';
import 'filter.dart';
import 'format.dart';
import 'history.dart';
import 'index.dart';
import 'link_port.dart';
import 'local_store.dart';
import 'mock.dart';
import 'models.dart';
import 'peek.dart';

// ------------------------------------------------------------------ plumbing

/// True when the sessions come from the paired computers; false = fixtures.
class SessionsLive extends Held<bool> {
  const SessionsLive(super.it);
}

/// One computer's link as the sessions data uses it.
class SessionLinkOf extends Held<SessionLink Function(String computer)> {
  const SessionLinkOf(super.it);
}

// ------------------------------------------------------------------ snapshot

/// Every computer's sessions and folders, live (fixtures in mock mode).
class SessionsSnapshotCubit extends AppCubit<SessionsSnapshot> {
  /// [fixed]: a test's snapshot instead of the index.
  SessionsSnapshotCubit(Deps deps, [SessionsSnapshot? fixed])
    : this._(fixed != null || !deps.read<SessionsLive>().it ? null : deps.read<SessionsIndex>(), fixed);

  SessionsSnapshotCubit._(SessionsIndex? index, SessionsSnapshot? fixed)
    : super(fixed ?? index?.current ?? mockSessionsSnapshot()) {
    if (index != null) follow(index.snapshots, emit);
  }

  /// Replaces the snapshot (tests).
  void set(SessionsSnapshot s) => emit(s);
}

/// Every live session, computer by computer.
class LiveSessionsCubit extends ComputedCubit<List<LiveSession>> {
  LiveSessionsCubit(Deps deps) : super(deps, (deps) => deps.watch<SessionsSnapshotCubit>().state.sessions);
}

/// One session; null when it is not listed (closed, offline, unknown).
class LiveSessionCubit extends ComputedCubit<LiveSession?> {
  LiveSessionCubit(Deps deps, SessionKey key) : super(deps, (deps) => deps.watch<SessionsSnapshotCubit>().state.session(key));
}

/// One computer's sessions and folders; null when it is not paired.
class SessionsOfComputerCubit extends ComputedCubit<ComputerSessions?> {
  SessionsOfComputerCubit(Deps deps, String cid) : super(deps, (deps) => deps.watch<SessionsSnapshotCubit>().state.computer(cid));
}

/// Every folder of every computer (live or cached).
class SessionFoldersCubit extends ComputedCubit<List<LiveFolder>> {
  SessionFoldersCubit(Deps deps) : super(deps, (deps) => deps.watch<SessionsSnapshotCubit>().state.folders);
}

/// One folder; null when unknown.
class LiveFolderCubit extends ComputedCubit<LiveFolder?> {
  LiveFolderCubit(Deps deps, FolderKey key) : super(deps, (deps) => deps.watch<SessionsSnapshotCubit>().state.folder(key));
}

/// The sessions of one folder (the tablet tab list, the folder bar).
class FolderSessionsCubit extends ComputedCubit<List<LiveSession>> {
  FolderSessionsCubit(Deps deps, FolderKey key) : super(deps, (deps) => deps.watch<SessionsSnapshotCubit>().state.sessionsIn(key));
}

/// Needs-you count across every computer (P1 nav badge, T1 rail Home badge).
class NeedsYouCountCubit extends ComputedCubit<int> {
  NeedsYouCountCubit(Deps deps) : super(deps, (deps) => deps.watch<SessionsSnapshotCubit>().state.needsYou);
}

/// The folder of a session, for the phone → tablet route mapping
/// (`buildRouter(sessionRoot: …)`).
class SessionRootOf extends Held<String? Function(String cid, String sid)> {
  const SessionRootOf(super.it);
}

// --------------------------------------------------------------- filter

/// The P1 search + P2 filter (persisted, except the search text).
class SessionFilterCubit extends AppCubit<SessionFilter> {
  /// [initial]: a test's filter instead of the stored one.
  SessionFilterCubit(this.deps, [SessionFilter? initial])
    : super(initial ?? SessionFilter.fromJson(deps.read<PrefsStore>().get(SessionPrefs.filter)));

  final Deps deps;

  void _apply(SessionFilter f) {
    if (f == state) return;
    final persist = f.copyWith(query: '') != state.copyWith(query: '');
    emit(f);
    if (persist) unawaited(deps.read<PrefsStore>().set(SessionPrefs.filter, f.toJson()).catchError((Object _) {}));
  }

  /// P2 "Show N sessions": takes the sheet's edited copy (the search stays).
  void replace(SessionFilter f) => _apply(f.copyWith(query: state.query));

  void setQuery(String q) => _apply(state.copyWith(query: q));
  void toggleStatus(SessionStatus s) => _apply(state.toggleStatus(s));
  void toggleComputer(String cid) => _apply(state.toggleComputer(cid));
  void toggleFolder(FolderKey f) => _apply(state.toggleFolder(f));
  void removeChip(FilterChipItem c) => _apply(state.removeChip(c));
  void reset() => _apply(state.reset());
}

/// P1's sections after the filter and the search.
class FilteredSessionsCubit extends ComputedCubit<SessionSections> {
  FilteredSessionsCubit(Deps deps)
    : super(deps, (deps) {
        final f = deps.watch<SessionFilterCubit>().state;
        return SessionSections.of(f.apply(deps.watch<LiveSessionsCubit>().state));
      });
}

/// P1's removable chips.
class FilterChipsCubit extends ComputedCubit<List<FilterChipItem>> {
  FilterChipsCubit(Deps deps) : super(deps, (deps) => deps.watch<SessionFilterCubit>().state.chips(deps.watch<SessionsSnapshotCubit>().state));
}

/// The design's P1 filter (MacBook Kerja + web-app), for P1 goldens.
final mockP1Filter = SessionFilter(
  computers: {Mock.macbook.id},
  folders: {FolderKey(Mock.macbook.id, Mock.webApp.path)},
);

// --------------------------------------------------------------- folders

/// The folders a new session can go to on one computer (P3b, T2).
@immutable
class FolderChoices {
  const FolderChoices({this.open = const [], this.recent = const []});

  /// Open windows (live).
  final List<LiveFolder> open;

  /// Used from here or seen open before, not open now (newest first).
  final List<LiveFolder> recent;
}

class FolderChoicesCubit extends ComputedCubit<FolderChoices> {
  FolderChoicesCubit(Deps deps, String cid)
    : super(deps, (deps) {
        final c = deps.watch<SessionsOfComputerCubit>(cid).state;
        if (c == null) return const FolderChoices();
        if (!deps.read<SessionsLive>().it) {
          return FolderChoices(open: [for (final f in c.folders) if (f.open) f], recent: [for (final f in c.folders) if (!f.open) f]);
        }
        deps.watchPref(SessionPrefs.recent);
        deps.watchPref(SessionPrefs.seen);
        final local = deps.read<SessionsLocal>();
        final open = [for (final f in c.folders) if (!f.cached && f.open) f];
        final taken = {for (final f in open) normalizeRoot(f.root)};
        final cachedByRoot = {for (final f in c.folders) normalizeRoot(f.root): f};
        final recent = <LiveFolder>[];
        void add(String root, String? name) {
          final k = normalizeRoot(root);
          if (root.isEmpty || !taken.add(k)) return;
          final known = cachedByRoot[k];
          recent.add(
            LiveFolder(
              key: FolderKey(cid, root),
              name: (name != null && name.isNotEmpty) ? name : (known?.name ?? folderNameOf(root)),
              path: homeRewrite(root, home: c.home),
              computerName: c.name,
              open: false,
              branch: known?.branch,
              cached: true,
            ),
          );
        }

        for (final r in local.recentFolders(cid)) {
          add(r, null);
        }
        for (final s in local.seenFolders(cid)) {
          add(s.root, s.name);
        }
        for (final f in c.folders) {
          add(f.root, f.name);
        }
        return FolderChoices(open: open, recent: recent);
      });
}

/// Folders used from this phone on a computer (absolute roots, newest first).
class RecentFoldersCubit extends ComputedCubit<List<String>> {
  RecentFoldersCubit(Deps deps, String cid)
    : super(deps, (deps) {
        if (!deps.read<SessionsLive>().it) {
          return [for (final f in Mock.folders) if (f.computerId == cid && f.recent) f.path];
        }
        deps.watchPref(SessionPrefs.recent);
        return deps.read<SessionsLocal>().recentFolders(cid);
      });
}

/// Folders seen open on a computer (newest first).
class SeenFoldersCubit extends ComputedCubit<List<SeenFolder>> {
  SeenFoldersCubit(Deps deps, String cid)
    : super(deps, (deps) {
        deps.watchPref(SessionPrefs.seen);
        return deps.read<SessionsLocal>().seenFolders(cid);
      });
}

// ------------------------------------------------------------ tabs, mutes

/// Sessions whose tablet tab was closed with "Keep running".
class HiddenTabsCubit extends ComputedCubit<Set<SessionKey>> {
  HiddenTabsCubit(Deps deps)
    : super(deps, (deps) {
        deps.watchPref(SessionPrefs.hiddenTabs);
        return deps.read<SessionsLocal>().hiddenTabs();
      });
}

/// The kept tab order of one folder (see [applyTabOrder]).
class TabOrderCubit extends ComputedCubit<List<String>> {
  TabOrderCubit(Deps deps, FolderKey f)
    : super(deps, (deps) {
        deps.watchPref(SessionPrefs.tabOrder);
        return deps.read<SessionsLocal>().tabOrder(f);
      });
}

/// Muted session ids of one computer ([muteIdOf]).
class SessionMutesCubit extends ComputedCubit<Set<String>> {
  SessionMutesCubit(Deps deps, String cid)
    : super(deps, (deps) {
        deps.watchPref(SessionPrefs.mutes);
        return deps.read<SessionsLocal>().mutes(cid);
      });
}

// ---------------------------------------------------------------- actions

// ---------------------------------------------------------------- history

/// Which folder's past sessions: by window [ws] (open folder), else by
/// [root] (S-D3 `cwd`, full access only). [root] also tells this phone's
/// answer from another's.
@immutable
class HistoryQuery {
  const HistoryQuery({required this.computer, this.ws, this.root, this.find});

  final String computer;
  final String? ws;
  final String? root;

  /// Content search (S-D3 `find`); ignored by older desktops (filter
  /// [HistoryPage] with [HistoryEntry.matches] then).
  final String? find;

  @override
  bool operator ==(Object other) =>
      other is HistoryQuery && other.computer == computer && other.ws == ws && other.root == root && other.find == find;

  @override
  int get hashCode => Object.hash(computer, ws, root, find);
}

/// The past sessions of one folder; fails with [HistoryError] (10 s
/// timeout, offline, view-only by path). Not retried by itself: refresh
/// with [reload].
class SessionHistoryCubit extends LoadCubit<HistoryPage> {
  SessionHistoryCubit(Deps deps, HistoryQuery q)
    : super(deps, (deps) {
        if (!deps.read<SessionsLive>().it) return Future.value(mockHistoryPage());
        final link = deps.read<SessionLinkOf>().it(q.computer);
        return fetchHistory(link, ws: q.ws, cwd: q.ws == null ? q.root : null, root: q.root, find: q.find);
      });
}

// ------------------------------------------------------------- pending peek

/// What a Needs-you session waits for (preview text, and whether the card's
/// Allow / Deny can answer it: [PendingRequest.simple]). Null when it waits
/// for nothing readable.
class PendingPeekCubit extends LoadCubit<PendingRequest?> {
  PendingPeekCubit(Deps deps, SessionKey key)
    : super(deps, (deps) async {
        // Again only when the status or the row's request changes.
        deps.select((LiveSessionCubit c) => (c.state?.rawStatus, c.state?.since, c.state?.pending?.req), key);
        final s = deps.read<LiveSessionCubit>(key).state;
        if (s == null) return null;
        if (!deps.read<SessionsLive>().it) return s.pending;
        final peeker = deps.read<PendingPeeker>();
        if (s.status != SessionStatus.needsYou) {
          peeker.forget(key);
          return null;
        }
        return peeker.peek(s);
      });
}

/// The P1 card shows Allow / Deny: a simple request on a full-access computer
/// (TR/monitor.rs). Otherwise a tap opens the chat.
class CanQuickAnswerCubit extends ComputedCubit<bool> {
  CanQuickAnswerCubit(Deps deps, SessionKey key)
    : super(deps, (deps) {
        final c = deps.watch<SessionsOfComputerCubit>(key.computer).state;
        if (c == null || c.viewOnly) return false;
        final s = deps.watch<LiveSessionCubit>(key).state;
        if (s == null || !s.chat || s.status != SessionStatus.needsYou) return false;
        final p = deps.watch<PendingPeekCubit>(key).state.value ?? s.pending;
        return p?.simple ?? false;
      });
}

void registerSessionsData(Deps deps) {
  deps.lazy<SessionsLive>((deps) => SessionsLive(deps.read<ComputerStoreSeam>().it != null));
  // The phone's own sessions preferences.
  deps.lazy<SessionsLocal>((deps) => SessionsLocal(deps.read<PrefsStore>()));
  deps.lazy<SessionLinkOf>((deps) {
    final hub = deps.read<LinkHub>();
    return SessionLinkOf((c) => PdSessionLink(hub.link(c)));
  });
  // The live index over every saved computer's link. main.dart may read it
  // once at start, so no `hello` is missed (home folder, Playdown state).
  deps.lazy<SessionsIndex>((deps) {
    final local = deps.read<SessionsLocal>();
    final index = SessionsIndex(linkOf: deps.read<SessionLinkOf>().it, local: local);
    final store = deps.read<ComputerStoreSeam>().it;
    if (store != null) {
      var known = <String>{};
      void feed(List<SavedComputer> list) {
        final ids = {for (final c in list) c.id};
        for (final gone in known.difference(ids)) {
          unawaited(local.forgetComputer(gone).catchError((Object _) {}));
          unawaited(deps.read<OfflineStore>().forget(gone));
          unawaited(deps.read<OpenFilesStore>().it.forget(gone));
          unawaited(deps.read<OfflineCopiesCubit>().forget(gone));
          unawaited(deps.read<AppChatStore>().it.then((s) => s.forgetComputer(gone)).catchError((Object _) {}));
        }
        known = ids;
        index.setComputers([for (final c in list) IndexComputer(id: c.id, name: c.displayName, viewOnly: c.viewOnly)]);
      }
  
      feed(store.all);
      final sub = store.changes().listen(feed);
      deps.onClose(sub.cancel);
    }
    deps.onClose(index.dispose);
    return index;
  });
  deps.lazy<SessionsSnapshotCubit>(SessionsSnapshotCubit.new);
  deps.lazy<LiveSessionsCubit>(LiveSessionsCubit.new);
  deps.keyed<LiveSessionCubit, SessionKey>(LiveSessionCubit.new);
  deps.keyed<SessionsOfComputerCubit, String>(SessionsOfComputerCubit.new);
  deps.lazy<SessionFoldersCubit>(SessionFoldersCubit.new);
  deps.keyed<LiveFolderCubit, FolderKey>(LiveFolderCubit.new);
  deps.keyed<FolderSessionsCubit, FolderKey>(FolderSessionsCubit.new);
  deps.lazy<NeedsYouCountCubit>(NeedsYouCountCubit.new);
  deps.lazy<SessionRootOf>((deps) => SessionRootOf((cid, sid) => deps.read<SessionsSnapshotCubit>().state.session(SessionKey(cid, sid))?.root));
  deps.lazy<SessionFilterCubit>(SessionFilterCubit.new);
  deps.lazy<FilteredSessionsCubit>(FilteredSessionsCubit.new);
  deps.lazy<FilterChipsCubit>(FilterChipsCubit.new);
  deps.keyed<FolderChoicesCubit, String>(FolderChoicesCubit.new);
  deps.keyed<RecentFoldersCubit, String>(RecentFoldersCubit.new);
  deps.keyed<SeenFoldersCubit, String>(SeenFoldersCubit.new);
  deps.lazy<HiddenTabsCubit>(HiddenTabsCubit.new);
  deps.keyed<TabOrderCubit, FolderKey>(TabOrderCubit.new);
  deps.keyed<SessionMutesCubit, String>(SessionMutesCubit.new);
  // New chat / terminal, resume, rename, close, stop, allow, deny.
  deps.lazy<SessionActions>((deps) {
    final index = deps.read<SessionsSnapshotCubit>();
    return SessionActions(
      linkOf: deps.read<SessionLinkOf>().it,
      snapshot: () => index.state,
      snapshots: index.stream,
      local: deps.read<SessionsLocal>(),
    );
  });
  deps.keyed<SessionHistoryCubit, HistoryQuery>(SessionHistoryCubit.new, temporary: true);
  deps.lazy<PendingPeeker>((deps) {
    ChatRef chatOf(SessionKey k) => ChatRef(k.computer, k.id);
    return PendingPeeker(
      linkOf: deps.read<SessionLinkOf>().it,
      // A chat kept by the hub (on screen, or lingering after its screen
      // closed) is never attached / detached by a peek.
      isOpen: (k) => deps.read<ChatSyncHub>().holds(chatOf(k)),
      openPending: (k) {
        final sync = deps.read<ChatSyncHub>().held(chatOf(k));
        if (sync == null) return null;
        return List<Json>.of(sync.view.pending);
      },
      haveOf: (k) async {
        final store = await deps.read<AppChatStore>().it;
        final chat = await store.findChat(k.computer, k.id);
        if (chat == null) return const [];
        return [for (final t in await store.newest(chat.chat)) <Object>[t.ix, t.h]];
      },
    );
  });
  deps.keyed<PendingPeekCubit, SessionKey>(PendingPeekCubit.new, temporary: true);
  deps.keyed<CanQuickAnswerCubit, SessionKey>(CanQuickAnswerCubit.new);
}

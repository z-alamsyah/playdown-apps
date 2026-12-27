// Riverpod access to the sessions data. Screens read these; nothing else.
//
// Live or mock: while the app is not wired to the saved computers
// (`computerStoreSeamProvider` is null: goldens, the gallery, other units'
// widget tests) every provider returns the design's fixtures (mock.dart), so
// goldens stay as they are without any override. main.dart's existing seam
// override turns the live index on. Tests can also override:
//
//   sessionsSnapshotProvider.overrideWith(() => SessionsSnapshotNotifier(snapshot)),
//   sessionFilterProvider.overrideWith(() => SessionFilterNotifier(filter)),
//   sessionHistoryProvider.overrideWith((ref, q) async => page),
//   pendingPeekProvider.overrideWith((ref, key) async => request),
//   sessionsLiveProvider.overrideWithValue(true),   // live paths with fakes
//   sessionLinkOfProvider.overrideWithValue((cid) => fakeLink),
//
// Owner: W2-A (sessions data).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/mock/fixtures.dart';
import '../../../data/offline/offline_store.dart' show offlineStoreProvider, openFilesStoreProvider;
import '../../../data/providers.dart' show ChatRef, chatStoreProvider, chatSyncHubProvider, linkHubProvider;
import '../../../data/sync/models.dart' show Json;
import '../../computers/data/computer.dart' show SavedComputer;
import '../../computers/ui/wiring.dart' show computerStoreSeamProvider;
import '../../offline_copy/data/offline_copies.dart' show offlineCopiesProvider;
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
final sessionsLiveProvider = Provider<bool>((ref) => ref.watch(computerStoreSeamProvider) != null);

/// The phone's own sessions preferences.
final sessionsLocalProvider = Provider<SessionsLocal>((ref) => SessionsLocal(ref.watch(prefsStoreProvider)));

/// One computer's link as the sessions data uses it.
final sessionLinkOfProvider = Provider<SessionLink Function(String computer)>((ref) {
  final hub = ref.watch(linkHubProvider);
  return (c) => PdSessionLink(hub.link(c));
});

/// The live index over every saved computer's link. main.dart may read it
/// once at start, so no `hello` is missed (home folder, Playdown state).
final sessionsIndexProvider = Provider<SessionsIndex>((ref) {
  final local = ref.watch(sessionsLocalProvider);
  final index = SessionsIndex(linkOf: ref.watch(sessionLinkOfProvider), local: local);
  final store = ref.watch(computerStoreSeamProvider);
  if (store != null) {
    var known = <String>{};
    void feed(List<SavedComputer> list) {
      final ids = {for (final c in list) c.id};
      for (final gone in known.difference(ids)) {
        unawaited(local.forgetComputer(gone).catchError((Object _) {}));
        unawaited(ref.read(offlineStoreProvider).forget(gone));
        unawaited(ref.read(openFilesStoreProvider).forget(gone));
        unawaited(ref.read(offlineCopiesProvider.notifier).forget(gone));
        unawaited(ref.read(chatStoreProvider).then((s) => s.forgetComputer(gone)).catchError((Object _) {}));
      }
      known = ids;
      index.setComputers([for (final c in list) IndexComputer(id: c.id, name: c.displayName, viewOnly: c.viewOnly)]);
    }

    feed(store.all);
    final sub = store.changes().listen(feed);
    ref.onDispose(sub.cancel);
  }
  ref.onDispose(index.dispose);
  return index;
});

// ------------------------------------------------------------------ snapshot

/// Every computer's sessions and folders, live (fixtures in mock mode).
final sessionsSnapshotProvider = NotifierProvider<SessionsSnapshotNotifier, SessionsSnapshot>(SessionsSnapshotNotifier.new);

class SessionsSnapshotNotifier extends Notifier<SessionsSnapshot> {
  /// [fixed]: a test's snapshot instead of the index.
  SessionsSnapshotNotifier([this.fixed]);

  final SessionsSnapshot? fixed;

  @override
  SessionsSnapshot build() {
    if (fixed != null) return fixed!;
    if (!ref.watch(sessionsLiveProvider)) return mockSessionsSnapshot();
    final index = ref.watch(sessionsIndexProvider);
    final sub = index.snapshots.listen((s) => state = s);
    ref.onDispose(sub.cancel);
    return index.current;
  }

  /// Replaces the snapshot (tests).
  void set(SessionsSnapshot s) => state = s;

  @override
  bool updateShouldNotify(SessionsSnapshot previous, SessionsSnapshot next) => !identical(previous, next);
}

/// Every live session, computer by computer.
final liveSessionsProvider = Provider<List<LiveSession>>((ref) => ref.watch(sessionsSnapshotProvider).sessions);

/// One session; null when it is not listed (closed, offline, unknown).
final liveSessionProvider = Provider.family<LiveSession?, SessionKey>(
  (ref, key) => ref.watch(sessionsSnapshotProvider).session(key),
);

/// One computer's sessions and folders; null when it is not paired.
final sessionsOfComputerProvider = Provider.family<ComputerSessions?, String>(
  (ref, cid) => ref.watch(sessionsSnapshotProvider).computer(cid),
);

/// Every folder of every computer (live or cached).
final sessionFoldersProvider = Provider<List<LiveFolder>>((ref) => ref.watch(sessionsSnapshotProvider).folders);

/// One folder; null when unknown.
final liveFolderProvider = Provider.family<LiveFolder?, FolderKey>((ref, key) => ref.watch(sessionsSnapshotProvider).folder(key));

/// The sessions of one folder (the tablet tab list, the folder bar).
final folderSessionsProvider = Provider.family<List<LiveSession>, FolderKey>(
  (ref, key) => ref.watch(sessionsSnapshotProvider).sessionsIn(key),
);

/// Needs-you count across every computer (P1 nav badge, T1 rail Home badge).
final needsYouCountProvider = Provider<int>((ref) => ref.watch(sessionsSnapshotProvider).needsYou);

/// The folder of a session, for the phone → tablet route mapping
/// (`buildRouter(sessionRoot: …)`).
final sessionRootLookupProvider = Provider<String? Function(String cid, String sid)>(
  (ref) =>
      (cid, sid) => ref.read(sessionsSnapshotProvider).session(SessionKey(cid, sid))?.root,
);

// --------------------------------------------------------------- filter

/// The P1 search + P2 filter (persisted, except the search text).
final sessionFilterProvider = NotifierProvider<SessionFilterNotifier, SessionFilter>(SessionFilterNotifier.new);

class SessionFilterNotifier extends Notifier<SessionFilter> {
  /// [initial]: a test's filter instead of the stored one.
  SessionFilterNotifier([this.initial]);

  final SessionFilter? initial;

  @override
  SessionFilter build() => initial ?? SessionFilter.fromJson(ref.read(prefsStoreProvider).get(SessionPrefs.filter));

  void _apply(SessionFilter f) {
    if (f == state) return;
    final persist = f.copyWith(query: '') != state.copyWith(query: '');
    state = f;
    if (persist) unawaited(ref.read(prefsStoreProvider).set(SessionPrefs.filter, f.toJson()).catchError((Object _) {}));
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
final filteredSessionsProvider = Provider<SessionSections>((ref) {
  final f = ref.watch(sessionFilterProvider);
  return SessionSections.of(f.apply(ref.watch(liveSessionsProvider)));
});

/// P1's removable chips.
final filterChipsProvider = Provider<List<FilterChipItem>>(
  (ref) => ref.watch(sessionFilterProvider).chips(ref.watch(sessionsSnapshotProvider)),
);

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

final folderChoicesProvider = Provider.family<FolderChoices, String>((ref, cid) {
  final c = ref.watch(sessionsOfComputerProvider(cid));
  if (c == null) return const FolderChoices();
  if (!ref.watch(sessionsLiveProvider)) {
    return FolderChoices(open: [for (final f in c.folders) if (f.open) f], recent: [for (final f in c.folders) if (!f.open) f]);
  }
  ref.watchPref(SessionPrefs.recent);
  ref.watchPref(SessionPrefs.seen);
  final local = ref.watch(sessionsLocalProvider);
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

/// Folders used from this phone on a computer (absolute roots, newest first).
final recentFoldersProvider = Provider.family<List<String>, String>((ref, cid) {
  if (!ref.watch(sessionsLiveProvider)) {
    return [for (final f in Mock.folders) if (f.computerId == cid && f.recent) f.path];
  }
  ref.watchPref(SessionPrefs.recent);
  return ref.watch(sessionsLocalProvider).recentFolders(cid);
});

/// Folders seen open on a computer (newest first).
final seenFoldersProvider = Provider.family<List<SeenFolder>, String>((ref, cid) {
  ref.watchPref(SessionPrefs.seen);
  return ref.watch(sessionsLocalProvider).seenFolders(cid);
});

// ------------------------------------------------------------ tabs, mutes

/// Sessions whose tablet tab was closed with "Keep running".
final hiddenTabsProvider = Provider<Set<SessionKey>>((ref) {
  ref.watchPref(SessionPrefs.hiddenTabs);
  return ref.watch(sessionsLocalProvider).hiddenTabs();
});

/// The kept tab order of one folder (see [applyTabOrder]).
final tabOrderProvider = Provider.family<List<String>, FolderKey>((ref, f) {
  ref.watchPref(SessionPrefs.tabOrder);
  return ref.watch(sessionsLocalProvider).tabOrder(f);
});

/// Muted session ids of one computer ([muteIdOf]).
final sessionMutesProvider = Provider.family<Set<String>, String>((ref, cid) {
  ref.watchPref(SessionPrefs.mutes);
  return ref.watch(sessionsLocalProvider).mutes(cid);
});

// ---------------------------------------------------------------- actions

/// New chat / terminal, resume, rename, close, stop, allow, deny.
final sessionActionsProvider = Provider<SessionActions>((ref) {
  final ctl = StreamController<SessionsSnapshot>.broadcast(sync: true);
  ref.listen(sessionsSnapshotProvider, (_, next) => ctl.add(next));
  ref.onDispose(ctl.close);
  return SessionActions(
    linkOf: ref.watch(sessionLinkOfProvider),
    snapshot: () => ref.read(sessionsSnapshotProvider),
    snapshots: ctl.stream,
    local: ref.watch(sessionsLocalProvider),
  );
});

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
/// with `ref.invalidate`.
final sessionHistoryProvider = FutureProvider.autoDispose.family<HistoryPage, HistoryQuery>((ref, q) {
  if (!ref.watch(sessionsLiveProvider)) return Future.value(mockHistoryPage());
  final link = ref.watch(sessionLinkOfProvider)(q.computer);
  return fetchHistory(link, ws: q.ws, cwd: q.ws == null ? q.root : null, root: q.root, find: q.find);
}, retry: (_, _) => null);

// ------------------------------------------------------------- pending peek

final pendingPeekerProvider = Provider<PendingPeeker>((ref) {
  ChatRef chatOf(SessionKey k) => ChatRef(k.computer, k.id);
  return PendingPeeker(
    linkOf: ref.watch(sessionLinkOfProvider),
    // A chat kept by the hub (on screen, or lingering after its screen
    // closed) is never attached / detached by a peek.
    isOpen: (k) => ref.read(chatSyncHubProvider).holds(chatOf(k)),
    openPending: (k) {
      final sync = ref.read(chatSyncHubProvider).held(chatOf(k));
      if (sync == null) return null;
      return List<Json>.of(sync.view.pending);
    },
    haveOf: (k) async {
      final store = await ref.read(chatStoreProvider);
      final chat = await store.findChat(k.computer, k.id);
      if (chat == null) return const [];
      return [for (final t in await store.newest(chat.chat)) <Object>[t.ix, t.h]];
    },
  );
});

/// What a Needs-you session waits for (preview text, and whether the card's
/// Allow / Deny can answer it: [PendingRequest.simple]). Null when it waits
/// for nothing readable.
final pendingPeekProvider = FutureProvider.autoDispose.family<PendingRequest?, SessionKey>((ref, key) async {
  // Again only when the status or the row's request changes.
  ref.watch(liveSessionProvider(key).select((s) => (s?.rawStatus, s?.since, s?.pending?.req)));
  final s = ref.read(liveSessionProvider(key));
  if (s == null) return null;
  if (!ref.watch(sessionsLiveProvider)) return s.pending;
  final peeker = ref.watch(pendingPeekerProvider);
  if (s.status != SessionStatus.needsYou) {
    peeker.forget(key);
    return null;
  }
  return peeker.peek(s);
}, retry: (_, _) => null);

/// The P1 card shows Allow / Deny: a simple request on a full-access computer
/// (TR/monitor.rs). Otherwise a tap opens the chat.
final canQuickAnswerProvider = Provider.family<bool, SessionKey>((ref, key) {
  final c = ref.watch(sessionsOfComputerProvider(key.computer));
  if (c == null || c.viewOnly) return false;
  final s = ref.watch(liveSessionProvider(key));
  if (s == null || !s.chat || s.status != SessionStatus.needsYou) return false;
  final p = ref.watch(pendingPeekProvider(key)).value ?? s.pending;
  return p?.simple ?? false;
});

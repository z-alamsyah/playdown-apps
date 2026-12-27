// Feature providers for the computer screens (P6, P7, T5) and actions on a
// paired computer. Screens read these; golden tests override
// [computerViewsProvider], [computerProjectsProvider] and
// [computerSessionsProvider] with mock data (see mock_overrides.dart).
//
// Owner: W1-D (pairing + computers UI).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/link/link.dart';
import '../../../data/mock/providers.dart' as mock;
import '../../../data/models.dart';
import '../data/computer.dart';
import '../data/computer_color.dart';
import '../../editor/data/notes.dart' as editor_notes;
import '../../sessions/data/providers.dart' show sessionsLocalProvider, sessionsOfComputerProvider;
import 'computer_view.dart';
import 'wiring.dart';

/// True when the screens show live data (the store seam is wired).
final computersLiveProvider = Provider<bool>((ref) => ref.watch(computerStoreSeamProvider) != null);

/// The saved computers, live from the store (empty when not wired).
final savedListProvider = NotifierProvider<SavedListNotifier, List<SavedComputer>>(SavedListNotifier.new);

class SavedListNotifier extends Notifier<List<SavedComputer>> {
  @override
  List<SavedComputer> build() {
    final store = ref.watch(computerStoreSeamProvider);
    if (store == null) return const [];
    final sub = store.changes().listen((l) => state = l);
    ref.onDispose(sub.cancel);
    return store.all;
  }
}

/// One computer's link status, live.
final computerLinkStatusProvider = NotifierProvider.family<ComputerLinkStatus, LinkStatus, String>(
  ComputerLinkStatus.new,
);

class ComputerLinkStatus extends Notifier<LinkStatus> {
  ComputerLinkStatus(this.id);

  final String id;

  @override
  LinkStatus build() {
    final links = ref.watch(computerLinksProvider);
    final sub = links.changes(id).listen((s) => state = s);
    ref.onDispose(sub.cancel);
    return links.status(id);
  }
}

/// Every paired computer as the cards show it (P6, T5 list).
final computerViewsProvider = Provider<List<ComputerView>>((ref) {
  if (!ref.watch(computersLiveProvider)) {
    return [
      for (final (i, c) in ref.watch(mock.computersProvider).indexed)
        ComputerView.fromMock(c, color: ComputerColor.values[i % ComputerColor.values.length]),
    ];
  }
  return [
    for (final c in ref.watch(savedListProvider)) ComputerView.live(c, ref.watch(computerLinkStatusProvider(c.id))),
  ];
});

/// One computer by id; null when unknown (forgotten).
final computerViewProvider = Provider.family<ComputerView?, String>((ref, id) {
  for (final c in ref.watch(computerViewsProvider)) {
    if (c.id == id) return c;
  }
  return null;
});

/// A computer that cannot be reached, and when it was last heard.
@immutable
class OfflineComputer {
  const OfflineComputer(this.name, this.last);

  final String name;
  final DateTime? last;

  /// "Studio is offline." with what is [shown] from [at] (else [last]).
  String line({String shown = 'Last seen', DateTime? at, DateTime? now}) {
    final t = at ?? last;
    return '$name is offline.${t == null ? '' : ' $shown ${formatSince(t, now ?? DateTime.now())}.'}';
  }

  @override
  bool operator ==(Object other) => other is OfflineComputer && other.name == name && other.last == last;

  @override
  int get hashCode => Object.hash(name, last);
}

/// Computer [id] while it is offline: what is on screen is what this device
/// kept. Null while connected, on its way, or not saved.
final offlineComputerProvider = Provider.family<OfflineComputer?, String>((ref, id) {
  for (final c in ref.watch(savedListProvider)) {
    if (c.id != id) continue;
    final s = ref.watch(computerLinkStatusProvider(id).select((s) => (s.offline, s.lastOnline)));
    return s.$1 ? OfflineComputer(c.displayName, s.$2 ?? c.lastOnline) : null;
  }
  return null;
});

/// Computer [id] is being reached right now (a first time, or again).
final arrivingComputerProvider = Provider.family<bool, String>(
  (ref, id) =>
      ref.watch(computersLiveProvider) &&
      ref.watch(computerLinkStatusProvider(id).select((s) => s.state == LinkState.connecting)),
);

/// This device may only look at computer [id]: every write control is hidden
/// (New session, Allow / Deny, Open another folder, Save, kill, …).
final computerViewOnlyProvider = Provider.family<bool, String>(
  (ref, id) => ref.watch(computerViewProvider(id))?.viewOnly ?? false,
);

/// Ids of the computers that removed this device (Removed dialog).
final removedComputersProvider = Provider<Set<String>>(
  (ref) => {
    for (final c in ref.watch(computerViewsProvider))
      if (c.removed) c.id,
  },
);

/// The projects of computer [id]: the open Playdown windows, then the folders
/// seen open before (or opened from here) that are closed now.
final computerProjectsProvider = NotifierProvider.family<ComputerProjects, List<ProjectView>, String>(
  ComputerProjects.new,
);

class ComputerProjects extends Notifier<List<ProjectView>> {
  ComputerProjects(this.id);

  final String id;

  /// Roots seen open in this run (root → name), newest first, at most 12.
  final Map<String, String> _seen = {};

  static const _maxSeen = 12;

  @override
  List<ProjectView> build() {
    if (!ref.watch(computersLiveProvider)) {
      return [
        for (final f in ref.watch(mock.foldersProvider))
          if (f.computerId == id) ProjectView.fromMock(f),
      ];
    }
    final ws = ref.watch(computerLinkStatusProvider(id).select((s) => s.workspaces));
    // S-C7: this run's hello, else the home kept from an earlier one.
    final home = ref.watch(computerLinkStatusProvider(id).select((s) => s.hello?['home']));
    _home = home is String && home.isNotEmpty ? home : ref.read(sessionsLocalProvider).home(id);
    if (!_seeded) {
      // The folders kept on the phone from earlier runs, so an offline
      // computer still lists them ("You can see its folders").
      _seeded = true;
      for (final r in ref.read(sessionsLocalProvider).cachedWorkspaces(id).reversed) {
        final root = r['root'];
        if (root is String && root.isNotEmpty) _remember(root, r['name'] is String ? r['name'] as String : '');
      }
    }
    for (final w in ws) {
      if (w.root.isNotEmpty) _remember(w.root, w.name);
    }
    return _list(ws);
  }

  bool _seeded = false;
  String? _home;

  /// A folder opened from here (kept in the recent list once it closes).
  void remember(String root, {String? name}) {
    _remember(root, name ?? folderName(root));
    state = _list(ref.read(computerLinkStatusProvider(id)).workspaces);
  }

  void _remember(String root, String name) {
    _seen.remove(root);
    final rest = Map.of(_seen);
    _seen
      ..clear()
      ..[root] = name
      ..addAll(rest);
    while (_seen.length > _maxSeen) {
      _seen.remove(_seen.keys.last);
    }
  }

  List<ProjectView> _list(List<Workspace> ws) {
    final open = {for (final w in ws) w.root};
    return [
      for (final w in ws) ProjectView.fromWorkspace(w, home: _home),
      for (final e in _seen.entries)
        if (!open.contains(e.key)) ProjectView.recentRoot(e.key, name: e.value, home: _home),
    ];
  }
}

/// The sessions of computer [id] (P7 / T5 Sessions tab).
final computerSessionsProvider = Provider.family<List<Session>, String>((ref, id) {
  if (!ref.watch(computersLiveProvider)) {
    return [
      for (final s in ref.watch(mock.sessionsProvider))
        if (s.computerId == id) s,
    ];
  }
  final rows = ref.watch(computerLinkStatusProvider(id).select((s) => s.sessions));
  if (rows.isEmpty) {
    // Offline since the app started: the last ones this device saw.
    final kept = ref.watch(sessionsOfComputerProvider(id))?.sessions ?? const [];
    return [for (final s in kept) if (s.cached) s.toSession()];
  }
  return [for (final r in rows) sessionFromRow(r, id)];
});

/// A `sessions` row as a list item: display name = custom || title || label;
/// blocked → Needs you, working → Working, idle / done → Idle.
Session sessionFromRow(Map<String, Object?> r, String computer) {
  String str(String k) => r[k] is String ? r[k] as String : '';
  final name = [str('custom'), str('title'), str('label')].firstWhere((s) => s.isNotEmpty, orElse: () => str('id'));
  final ui = str('kind') == 'claude-ui';
  return Session(
    id: str('id'),
    title: name,
    kind: ui ? SessionKind.agent : SessionKind.terminal,
    status: switch (str('status')) {
      'blocked' => SessionStatus.needsYou,
      'working' => SessionStatus.working,
      _ => SessionStatus.idle,
    },
    computerId: computer,
    folderId: str('ws'),
    badge: ui ? 'UI' : null,
  );
}

// ---------------------------------------------------------------- actions

/// A folder could not be opened on the computer; [text] is for a person.
class OpenFolderError implements Exception {
  const OpenFolderError(this.text);

  final String text;

  @override
  String toString() => text;
}

/// What the computer screens can do. Without the store (mock data) every
/// action is a no-op.
class ComputerActions {
  ComputerActions(this._ref);

  final Ref _ref;

  ComputerStore? get _store => _ref.read(computerStoreSeamProvider);

  /// Name and colour on this device; a blank name goes back to the
  /// computer's own.
  Future<void> edit(String id, {required String alias, required ComputerColor color}) async =>
      _store?.update(id, alias: alias.trim(), color: color);

  Future<void> setKeepConnected(String id, bool on) async => _store?.update(id, keepConnected: on);

  /// Retry now (offline cards).
  void retry(String id) {
    if (_store == null) return;
    _ref.read(computerLinksProvider).retry(id);
  }

  /// D-6: remove this device on the computer when it supports it (S-C1),
  /// then forget it here. True when the computer removed it too.
  Future<bool> forget(String id) async {
    final store = _store;
    if (store == null) return false;
    // The computer closes this device's link once it has removed it (`bye`),
    // and the link may then see a 401 before the store forgets it: that is
    // this Forget, not a removal to report, so no "Removed from …" dialog.
    _ref.read(removedShownProvider.notifier).claim(id);
    SavedComputer? saved;
    for (final c in store.all) {
      if (c.id == id) saved = c;
    }
    var remote = false;
    if (saved != null) {
      final token = await store.token(id);
      if (token != null) {
        try {
          remote = await _ref.read(unpairProvider)(saved, token);
        } catch (_) {
          remote = false;
        }
      }
    }
    await store.forget(id);
    _ref.read(computerLinksProvider).remove(id);
    // The editor's notes on that computer's files go with it (wave 4).
    unawaited(_ref.read(editor_notes.notesStoreProvider).clearAll(id).catchError((Object _) {}));
    return remote;
  }

  /// `workspace_open {path}`, then waits (15 s) until the computer lists the
  /// new window. Returns its `ws`; throws [OpenFolderError].
  Future<String> openFolder(String id, String root, {Duration wait = const Duration(seconds: 15)}) async {
    final name = _ref.read(computerViewProvider(id))?.name ?? 'the computer';
    if (_store == null) throw const OpenFolderError('Not connected to the computer.');
    final links = _ref.read(computerLinksProvider);
    String ws;
    try {
      final r = await links.rpc(id, 'workspace_open', {'path': root});
      ws = r is Map && r['ws'] is String ? r['ws'] as String : '';
    } on LinkError catch (e) {
      final m = e.message;
      throw OpenFolderError(m == 'no such folder' ? ComputerTexts.noSuchFolder(root, name) : m);
    }
    _ref.read(computerProjectsProvider(id).notifier).remember(root);
    bool listed(LinkStatus s) => s.workspaces.any((w) => w.ws == ws && w.root.isNotEmpty);
    if (ws.isEmpty || listed(links.status(id))) return ws;
    try {
      await links.changes(id).firstWhere(listed).timeout(wait);
    } on TimeoutException {
      throw const OpenFolderError(ComputerTexts.openTimeout);
    } on StateError {
      throw const OpenFolderError(ComputerTexts.openTimeout);
    }
    return ws;
  }
}

final computerActionsProvider = Provider<ComputerActions>(ComputerActions.new);

/// Removed computers whose dialog was already shown in this run.
final removedShownProvider = NotifierProvider<RemovedShown, Set<String>>(RemovedShown.new);

class RemovedShown extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  /// Marks [id] shown; false when it already was.
  bool claim(String id) {
    if (state.contains(id)) return false;
    state = {...state, id};
    return true;
  }
}

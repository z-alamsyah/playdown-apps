// The cubits of the computer screens (P6, P7, T5) and actions on a
// paired computer. Screens read these; golden tests stub
// [ComputerViewsCubit], [ComputerProjectsCubit] and
// [ComputerSessionsCubit] with mock data (see mock_overrides.dart).
//
// Owner: W1-D (pairing + computers UI).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../app/di/di.dart';
import '../../../data/link/link.dart';
import '../../../data/mock/cubits.dart' as mock;
import '../../../data/mock/cubits.dart';
import '../../../data/models.dart';
import '../../editor/data/notes.dart';
import '../../sessions/data/cubits.dart';
import '../../sessions/data/local_store.dart';
import '../data/computer.dart';
import '../data/computer_color.dart';
import 'computer_view.dart';
import 'wiring.dart';

/// True when the screens show live data (the store seam is wired).
class ComputersLive extends Held<bool> {
  const ComputersLive(super.it);
}

/// The saved computers, live from the store (empty when not wired).
class SavedListCubit extends AppCubit<List<SavedComputer>> {
  SavedListCubit(Deps deps) : this._(deps.read<ComputerStoreSeam>().it);

  SavedListCubit._(ComputerStore? store) : super(store?.all ?? const []) {
    if (store != null) follow(store.changes(), emit);
  }
}

/// One computer's link status, live.
class ComputerLinkStatusCubit extends AppCubit<LinkStatus> {
  ComputerLinkStatusCubit(Deps deps, this.id) : super(deps.read<ComputerLinks>().status(id)) {
    follow(deps.read<ComputerLinks>().changes(id), emit);
  }

  final String id;
}

/// Every paired computer as the cards show it (P6, T5 list).
class ComputerViewsCubit extends ComputedCubit<List<ComputerView>> {
  ComputerViewsCubit(Deps deps)
    : super(deps, (deps) {
        if (!deps.read<ComputersLive>().it) {
          return [
            for (final (i, c) in deps.read<MockComputers>().it.indexed)
              ComputerView.fromMock(c, color: ComputerColor.values[i % ComputerColor.values.length]),
          ];
        }
        final saved = deps.watch<SavedListCubit>().state;
        final masters = <String, ComputerView>{};
        ComputerView view(SavedComputer c, [ComputerView? master]) =>
            ComputerView.live(c, deps.watch<ComputerLinkStatusCubit>(c.id).state, master: master);
        for (final c in saved) {
          if (c.via == null) masters[c.id] = view(c);
        }
        return [for (final c in saved) masters[c.id] ?? view(c, masters[c.via])];
      });
}

/// One computer by id; null when unknown (forgotten).
class ComputerViewCubit extends ComputedCubit<ComputerView?> {
  ComputerViewCubit(Deps deps, String id)
    : super(deps, (deps) {
        for (final c in deps.watch<ComputerViewsCubit>().state) {
          if (c.id == id) return c;
        }
        return null;
      });
}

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
class OfflineComputerCubit extends ComputedCubit<OfflineComputer?> {
  OfflineComputerCubit(Deps deps, String id)
    : super(deps, (deps) {
        for (final c in deps.watch<SavedListCubit>().state) {
          if (c.id != id) continue;
          final s = deps.select((ComputerLinkStatusCubit c) => (c.state.offline, c.state.lastOnline), id);
          return s.$1 ? OfflineComputer(c.displayName, s.$2 ?? c.lastOnline) : null;
        }
        return null;
      });
}

/// Computer [id] is being reached right now (a first time, or again).
class ArrivingComputerCubit extends ComputedCubit<bool> {
  ArrivingComputerCubit(Deps deps, String id) : super(deps, (deps) =>
      deps.read<ComputersLive>().it &&
      deps.select((ComputerLinkStatusCubit c) => c.state.state == LinkState.connecting, id));
}

/// This device may only look at computer [id]: every write control is hidden
/// (New session, Allow / Deny, Open another folder, Save, kill, …).
class ComputerViewOnlyCubit extends ComputedCubit<bool> {
  ComputerViewOnlyCubit(Deps deps, String id) : super(deps, (deps) => deps.watch<ComputerViewCubit>(id).state?.viewOnly ?? false);
}

/// Ids of the computers that removed this device (Removed dialog).
class RemovedComputersCubit extends ComputedCubit<Set<String>> {
  RemovedComputersCubit(Deps deps) : super(deps, (deps) => {
    for (final c in deps.watch<ComputerViewsCubit>().state)
      if (c.removed) c.id,
  });
}

/// The projects of computer [id]: the open Playdown windows, then the folders
/// seen open before (or opened from here) that are closed now.
class ComputerProjectsCubit extends AppCubit<List<ProjectView>> {
  ComputerProjectsCubit(this.deps, this.id) : super(const []) {
    if (!deps.read<ComputersLive>().it) {
      emit([
        for (final f in deps.read<mock.MockFolders>().it)
          if (f.computerId == id) ProjectView.fromMock(f),
      ]);
      return;
    }
    // The folders kept on the phone from earlier runs, so an offline
    // computer still lists them ("You can see its folders").
    for (final r in deps.read<SessionsLocal>().cachedWorkspaces(id).reversed) {
      final root = r['root'];
      if (root is String && root.isNotEmpty) _remember(root, r['name'] is String ? r['name'] as String : '');
    }
    onClose(
      deps.listen(
        (ComputerLinkStatusCubit c) => (c.state.workspaces, c.state.hello?['home']),
        (_, now) => _take(now.$1, now.$2),
        key: id,
        now: true,
      ).close,
    );
  }

  final Deps deps;

  void _take(List<Workspace> ws, Object? home) {
    // S-C7: this run's hello, else the home kept from an earlier one.
    _home = home is String && home.isNotEmpty ? home : deps.read<SessionsLocal>().home(id);
    for (final w in ws) {
      if (w.root.isNotEmpty) _remember(w.root, w.name);
    }
    emit(_list(ws));
  }

  final String id;

  /// Roots seen open in this run (root → name), newest first, at most 12.
  final Map<String, String> _seen = {};

  static const _maxSeen = 12;

  String? _home;

  /// A folder opened from here (kept in the recent list once it closes).
  void remember(String root, {String? name}) {
    _remember(root, name ?? folderName(root));
    emit(_list(deps.read<ComputerLinkStatusCubit>(id).state.workspaces));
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
class ComputerSessionsCubit extends ComputedCubit<List<Session>> {
  ComputerSessionsCubit(Deps deps, String id)
    : super(deps, (deps) {
        if (!deps.read<ComputersLive>().it) {
          return [
            for (final s in deps.read<MockSessions>().it)
              if (s.computerId == id) s,
          ];
        }
        final rows = deps.select((ComputerLinkStatusCubit c) => c.state.sessions, id);
        if (rows.isEmpty) {
          // Offline since the app started: the last ones this device saw.
          final kept = deps.watch<SessionsOfComputerCubit>(id).state?.sessions ?? const [];
          return [for (final s in kept) if (s.cached) s.toSession()];
        }
        return [for (final r in rows) sessionFromRow(r, id)];
      });
}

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
  ComputerActions(this._deps);

  final Deps _deps;

  ComputerStore? get _store => _deps.read<ComputerStoreSeam>().it;

  /// Name and colour on this device; a blank name goes back to the
  /// computer's own.
  Future<void> edit(String id, {required String alias, required ComputerColor color}) async =>
      _store?.update(id, alias: alias.trim(), color: color);

  Future<void> setKeepConnected(String id, bool on) async => _store?.update(id, keepConnected: on);

  /// Also dial the addresses that are not encrypted (or no longer).
  Future<void> setWifiToo(String id, bool on) async => _store?.update(id, wifiToo: on);

  /// Retry now (offline cards).
  void retry(String id) {
    if (_store == null) return;
    _deps.read<ComputerLinks>().retry(id);
  }

  /// D-6: remove this device on the computer when it supports it (S-C1),
  /// then forget it here. True when the computer removed it too.
  Future<bool> forget(String id) async {
    final store = _store;
    if (store == null) return false;
    // The computer closes this device's link once it has removed it (`bye`),
    // and the link may then see a 401 before the store forgets it: that is
    // this Forget, not a removal to report, so no "Removed from …" dialog.
    _deps.read<RemovedShownCubit>().claim(id);
    SavedComputer? saved;
    for (final c in store.all) {
      if (c.id == id) saved = c;
    }
    var remote = false;
    if (saved != null) {
      final token = await store.token(id);
      if (token != null) {
        try {
          remote = await _deps.read<Unpair>().it(saved, token);
        } catch (_) {
          remote = false;
        }
      }
    }
    final before = {for (final c in store.all) c.id};
    await store.forget(id);
    // With a Master go its Members, but for those with a key of their own.
    for (final gone in before.difference({for (final c in store.all) c.id})) {
      _deps.read<ComputerLinks>().remove(gone);
      // The editor's notes on that computer's files go with it (wave 4).
      unawaited(_deps.read<NotesStore>().clearAll(gone).catchError((Object _) {}));
    }
    return remote;
  }

  /// `workspace_open {path}`, then waits (15 s) until the computer lists the
  /// new window. Returns its `ws`; throws [OpenFolderError].
  Future<String> openFolder(String id, String root, {Duration wait = const Duration(seconds: 15)}) async {
    final name = _deps.read<ComputerViewCubit>(id).state?.name ?? 'the computer';
    if (_store == null) throw const OpenFolderError('Not connected to the computer.');
    final links = _deps.read<ComputerLinks>();
    String ws;
    try {
      final r = await links.rpc(id, 'workspace_open', {'path': root});
      ws = r is Map && r['ws'] is String ? r['ws'] as String : '';
    } on LinkError catch (e) {
      final m = e.message;
      throw OpenFolderError(m == 'no such folder' ? ComputerTexts.noSuchFolder(root, name) : m);
    }
    _deps.read<ComputerProjectsCubit>(id).remember(root);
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

/// Removed computers whose dialog was already shown in this run.
class RemovedShownCubit extends AppCubit<Set<String>> {
  RemovedShownCubit(Deps deps) : super(const {});

  /// Marks [id] shown; false when it already was.
  bool claim(String id) {
    if (state.contains(id)) return false;
    emit({...state, id});
    return true;
  }
}

void registerComputers(Deps deps) {
  deps.lazy<ComputersLive>((deps) => ComputersLive(deps.read<ComputerStoreSeam>().it != null));
  deps.lazy<SavedListCubit>(SavedListCubit.new);
  deps.keyed<ComputerLinkStatusCubit, String>(ComputerLinkStatusCubit.new);
  deps.lazy<ComputerViewsCubit>(ComputerViewsCubit.new);
  deps.keyed<ComputerViewCubit, String>(ComputerViewCubit.new);
  deps.keyed<OfflineComputerCubit, String>(OfflineComputerCubit.new);
  deps.keyed<ArrivingComputerCubit, String>(ArrivingComputerCubit.new);
  deps.keyed<ComputerViewOnlyCubit, String>(ComputerViewOnlyCubit.new);
  deps.lazy<RemovedComputersCubit>(RemovedComputersCubit.new);
  deps.keyed<ComputerProjectsCubit, String>(ComputerProjectsCubit.new);
  deps.keyed<ComputerSessionsCubit, String>(ComputerSessionsCubit.new);
  deps.lazy<ComputerActions>(ComputerActions.new);
  deps.lazy<RemovedShownCubit>(RemovedShownCubit.new);
}

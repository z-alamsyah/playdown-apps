// Space and Desk, the tablet's two ways to work.
//
//   Space   one folder at a time: its sessions and files are the tabs
//   Desk    the sessions and files the person put there, from any folder of
//           any computer. Nothing joins by itself, and taking a tab off never
//           stops a session or closes a file elsewhere
//
// One of them is chosen ([WorkModeCubit]); what opens a session or a folder
// opens it there (router.dart sends folder locations to the Desk). Both are
// kept on this device.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../app/di/di.dart';
import '../../../prefs/prefs_store.dart';
import '../../data/sessions.dart';

final _modePref = PrefKeys.text('tablet.mode', fallback: 'space');
final _deskPref = PrefKeys.json('tablet.desk');

enum WorkMode { space, desk }

class WorkModeCubit extends AppCubit<WorkMode> {
  /// The design's screens (no computers wired) only have Space.
  WorkModeCubit(this.deps)
    : super(
        deps.read<SessionsLive>().it && deps.read<PrefsStore>().get(_modePref) == 'desk'
            ? WorkMode.desk
            : WorkMode.space,
      );

  final Deps deps;

  void choose(WorkMode m) {
    if (state == m) return;
    emit(m);
    unawaited(deps.read<PrefsStore>().set(_modePref, m.name));
  }
}

/// A session or a file on the Desk.
@immutable
class DeskTab {
  const DeskTab.session(this.folder, this.id, {this.name = '', this.chat = false, this.agent = false, this.sid})
    : file = false;

  /// [id] = the file's absolute path.
  const DeskTab.file(this.folder, this.id)
    : file = true,
      name = '',
      chat = false,
      agent = false,
      sid = null;

  DeskTab.of(LiveSession s)
    : this.session(FolderKey(s.computer, s.root ?? ''), s.id, name: s.name, chat: s.chat, agent: s.agent);

  final FolderKey folder;
  final bool file;

  /// The session's id on the computer (a new one each time Playdown starts
  /// there), or the file's path.
  final String id;

  /// What the session was last known as.
  final String name;
  final bool chat;
  final bool agent;

  /// A chat's Claude session: finds it again under a new [id].
  final String? sid;

  String get computer => folder.computer;
  SessionKey get session => SessionKey(computer, id);
  String get key => '${file ? 'f' : 's'}:$computer\n$id';

  DeskTab _with({FolderKey? folder, String? id, String? name, bool? chat, bool? agent, String? sid}) => DeskTab.session(
    folder ?? this.folder,
    id ?? this.id,
    name: name ?? this.name,
    chat: chat ?? this.chat,
    agent: agent ?? this.agent,
    sid: sid ?? this.sid,
  );

  static DeskTab? fromJson(Object? j) {
    if (j is! Map) return null;
    final c = j['c'], r = j['r'], id = j['id'];
    if (c is! String || r is! String || id is! String) return null;
    if (j['f'] == true) return DeskTab.file(FolderKey(c, r), id);
    return DeskTab.session(
      FolderKey(c, r),
      id,
      name: '${j['n'] ?? ''}',
      chat: j['chat'] == true,
      agent: j['agent'] == true,
      sid: j['sid'] is String ? j['sid'] as String : null,
    );
  }

  Map<String, Object?> toJson() => {
    'c': computer,
    'r': folder.root,
    'id': id,
    if (file) 'f': true,
    if (name.isNotEmpty) 'n': name,
    if (chat) 'chat': true,
    if (agent) 'agent': true,
    'sid': ?sid,
  };

  @override
  bool operator ==(Object other) =>
      other is DeskTab &&
      other.key == key &&
      other.folder == folder &&
      other.name == name &&
      other.chat == chat &&
      other.agent == agent &&
      other.sid == sid;

  @override
  int get hashCode => Object.hash(key, folder, name, chat, agent, sid);
}

@immutable
class DeskState {
  const DeskState({this.panes = const [[], []], this.shown = const [null, null], this.split = false, this.focus = 0});

  /// The tabs of the left and the right panel ([split]).
  final List<List<DeskTab>> panes;

  /// The key of the tab in front in each.
  final List<String?> shown;
  final bool split;

  /// The panel used last: the toolbar is about its tab.
  final int focus;

  Iterable<DeskTab> get tabs => panes.expand((p) => p);
  bool has(String key) => tabs.any((t) => t.key == key);
  DeskTab? front(int pane) {
    for (final t in panes[pane]) {
      if (t.key == shown[pane]) return t;
    }
    return null;
  }

  DeskTab? get active => front(focus) ?? front(1 - focus);
}

class DeskCubit extends AppCubit<DeskState> {
  DeskCubit(this.deps) : super(_kept(deps.read<PrefsStore>().get(_deskPref))) {
    final index = deps.read<SessionsSnapshotCubit>();
    var was = index.state;
    _list(was);
    // The stream, for every list in turn: one skipped may be the restart.
    follow(index.stream, (now) {
      final before = was;
      was = now;
      _follow(before, now);
    });
  }

  final Deps deps;

  static DeskState _kept(Map<String, Object?> j) {
    final seen = <String>{};
    List<DeskTab> tabs(Object? l) => [
      if (l is List)
        for (final e in l)
          if (DeskTab.fromJson(e) case final t? when seen.add(t.key)) t,
    ];
    final shown = j['shown'];
    String? front(int i) => shown is List && i < shown.length && shown[i] is String ? shown[i] as String : null;
    return _settled([tabs(j['left']), tabs(j['right'])], [front(0), front(1)], j['split'] == true, j['focus'] == 1 ? 1 : 0);
  }

  /// The sessions each computer listed last. Playdown gives every session a
  /// new id when it starts, so a list with none of these = it was restarted.
  final _listed = <String, Set<String>>{};

  /// Keys of the terminal tabs a restart left without their session. One goes
  /// to the first terminal of the same name in its folder.
  final _lost = <String>{};

  /// A terminal is being opened for a tab: nothing else may take it.
  int _renewing = 0;

  /// A panel always shows one of its tabs; the left one is never the empty one.
  static DeskState _settled(List<List<DeskTab>> panes, List<String?> shown, bool split, int focus) {
    if (panes[0].isEmpty && panes[1].isNotEmpty) {
      panes = [panes[1], []];
      shown = [shown[1], null];
      split = false;
    } else if (!split && panes[1].isNotEmpty) {
      panes = [
        [...panes[0], ...panes[1]],
        [],
      ];
    }
    return DeskState(
      panes: [for (final p in panes) List.unmodifiable(p)],
      shown: [
        for (var k = 0; k < 2; k++)
          panes[k].any((t) => t.key == shown[k]) ? shown[k] : (panes[k].isEmpty ? null : panes[k].first.key),
      ],
      split: split,
      focus: split ? focus : 0,
    );
  }

  void _set({List<List<DeskTab>>? panes, List<String?>? shown, bool? split, int? focus}) {
    final s = _settled(panes ?? state.panes, shown ?? state.shown, split ?? state.split, focus ?? state.focus);
    emit(s);
    unawaited(
      deps.read<PrefsStore>().set(_deskPref, {
        'left': [for (final t in s.panes[0]) t.toJson()],
        'right': [for (final t in s.panes[1]) t.toJson()],
        'shown': s.shown,
        'split': s.split,
        'focus': s.focus,
      }),
    );
  }

  List<List<DeskTab>> _copy() => [for (final p in state.panes) List.of(p)];
  int _paneOf(String key) => state.panes.indexWhere((p) => p.any((t) => t.key == key));

  /// Shows [t], put next to the tab in front when it is not on the Desk yet.
  void put(DeskTab t) {
    final k = _paneOf(t.key);
    if (k >= 0) return select(k, t.key);
    final panes = _copy(), f = state.focus;
    panes[f].insert(panes[f].indexWhere((x) => x.key == state.shown[f]) + 1, t);
    _set(panes: panes, shown: _front(f, t.key));
  }

  List<String?> _front(int pane, String? key) => [for (var k = 0; k < 2; k++) k == pane ? key : state.shown[k]];

  void select(int pane, String key) {
    if (state.focus == pane && state.shown[pane] == key) return;
    _set(shown: _front(pane, key), focus: pane);
  }

  void focus(int pane) {
    if (state.split && state.focus != pane) _set(focus: pane);
  }

  void remove(String key) => _removeWhere((t) => t.key == key);

  void _removeWhere(bool Function(DeskTab t) gone) {
    if (!state.tabs.any(gone)) return;
    final panes = _copy(), shown = List.of(state.shown);
    for (var k = 0; k < 2; k++) {
      final at = panes[k].indexWhere((t) => t.key == shown[k]);
      if (at >= 0 && gone(panes[k][at])) {
        // The one to its left comes to the front, else to its right.
        final left = panes[k].take(at).where((t) => !gone(t));
        final right = panes[k].skip(at + 1).where((t) => !gone(t));
        shown[k] = left.isNotEmpty ? left.last.key : right.firstOrNull?.key;
      }
      panes[k].removeWhere(gone);
    }
    // A panel emptied this way closes.
    final split = state.split && !(panes[1].isEmpty && state.panes[1].isNotEmpty);
    _set(panes: panes, shown: shown, split: split);
  }

  void toggle(DeskTab t) => state.has(t.key) ? remove(t.key) : put(t);

  /// [key] goes to [pane] at [slot] (of that panel's tabs now; null = last).
  /// Into the right panel this splits; a panel left empty closes.
  void move(String key, int pane, [int? slot]) {
    final from = _paneOf(key);
    if (from < 0) return;
    final panes = _copy(), shown = List.of(state.shown);
    final i = panes[from].indexWhere((t) => t.key == key);
    final t = panes[from].removeAt(i);
    var to = (slot ?? panes[pane].length).clamp(0, panes[pane].length + (from == pane ? 1 : 0));
    if (from == pane && to > i) to--;
    panes[pane].insert(to.clamp(0, panes[pane].length), t);
    if (from != pane) {
      if (shown[from] == key) shown[from] = panes[from].isEmpty ? null : panes[from][i > 0 ? i - 1 : 0].key;
      shown[pane] = key;
    }
    _set(panes: panes, shown: shown, split: panes[1].isNotEmpty, focus: from == pane ? null : pane);
  }

  /// On: the tab in front stays, files and terminals go right (else the last
  /// other tab), and with nothing to move the next tab opens there. Off: all
  /// in one panel.
  void toggleSplit() {
    if (state.split) return _set(split: false, shown: [state.active?.key, null], focus: 0);
    final keep = state.front(0), all = state.panes[0];
    var right = [for (final t in all) if (t != keep && !t.chat) t];
    if (right.isEmpty && all.length > 1) right = [all.lastWhere((t) => t != keep)];
    _set(
      panes: [
        [for (final t in all) if (!right.contains(t)) t],
        right,
      ],
      split: true,
      focus: right.isEmpty && keep != null ? 1 : 0,
    );
  }

  /// The chat [key] is Claude's session [sid].
  void learn(String key, String sid) => _change((t) => t.key == key && t.sid != sid ? t._with(sid: sid) : t);

  /// The session of tab [key] is open under [id] now.
  void relink(String key, String id) => _change((t) => t.key == key ? t._with(id: id) : t);

  /// [from] in [folder]'s files was renamed ([to]) or deleted (null).
  void pathChanged(FolderKey folder, String from, String? to) {
    bool under(DeskTab t) => t.file && t.computer == folder.computer && (t.id == from || t.id.startsWith('$from/'));
    if (to == null) return _removeWhere(under);
    _change((t) => under(t) ? DeskTab.file(t.folder, '$to${t.id.substring(from.length)}') : t);
  }

  void _change(DeskTab Function(DeskTab t) f) {
    final shown = List.of(state.shown), keys = <String>{};
    var changed = false;
    final panes = <List<DeskTab>>[];
    for (var k = 0; k < 2; k++) {
      final out = <DeskTab>[];
      for (final t in state.panes[k]) {
        final n = f(t);
        if (n != t) changed = true;
        if (shown[k] == t.key) shown[k] = n.key;
        if (keys.add(n.key)) out.add(n); // it may be on the Desk already
      }
      panes.add(out);
    }
    if (changed) _set(panes: panes, shown: shown);
  }

  /// Tab [key] gets the session [open] starts; null = it did not start.
  Future<String?> renew(String key, Future<String?> Function() open) async {
    _renewing++;
    String? id;
    try {
      id = await open();
    } finally {
      _renewing--;
    }
    if (id != null) {
      _lost.remove(key);
      relink(key, id);
    }
    return id;
  }

  void _list(SessionsSnapshot now) {
    for (final c in now.computers) {
      if (c.sessions.isNotEmpty) _listed[c.id] = {for (final s in c.sessions) s.id};
    }
  }

  void _afterRestart(SessionsSnapshot now) {
    for (final c in now.computers) {
      final before = _listed[c.id];
      if (!c.online || c.sessions.isEmpty || c.sessions.any((s) => s.cached)) continue;
      if (before != null && !c.sessions.any((s) => before.contains(s.id))) {
        _lost.addAll([
          for (final t in state.tabs)
            if (!t.file && !t.chat && t.computer == c.id && before.contains(t.id)) t.key,
        ]);
      }
    }
    _list(now);
    if (_lost.isEmpty || _renewing > 0) return;
    for (final t in List.of(state.tabs)) {
      if (!_lost.contains(t.key)) continue;
      for (final s in now.computer(t.computer)?.sessions ?? const <LiveSession>[]) {
        final to = DeskTab.of(s);
        if (s.cached || s.chat || s.agent != t.agent || s.name != t.name || to.folder != t.folder || state.has(to.key)) {
          continue;
        }
        _lost.remove(t.key);
        relink(t.key, s.id);
        break;
      }
    }
  }

  /// Names follow the computers; a removed computer takes its tabs along.
  void _follow(SessionsSnapshot was, SessionsSnapshot now) {
    if (state.tabs.isEmpty) return _list(now);
    _afterRestart(now);
    final gone = {for (final c in was.computers) c.id}.difference({for (final c in now.computers) c.id});
    if (gone.isNotEmpty) _removeWhere((t) => gone.contains(t.computer));
    _change((t) {
      final s = t.file ? null : now.session(t.session);
      if (s == null) return t;
      final root = s.root;
      return t._with(
        folder: root == null || root.isEmpty ? null : FolderKey(t.computer, root),
        name: s.name,
        chat: s.chat,
        agent: s.agent,
      );
    });
  }
}

void registerSessionsDesk(Deps deps) {
  deps.lazy<WorkModeCubit>(WorkModeCubit.new);
  deps.lazy<DeskCubit>(DeskCubit.new);
}

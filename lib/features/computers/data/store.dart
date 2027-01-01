// The saved-computers store (PAIR-3), a port of TR/store.rs:
// - `computers.json` in the app support folder, a JSON list, written to a
//   `.tmp` file first and renamed over (atomic);
// - the token in each entry is `sealed:` + base64(iv ‖ AES-GCM) from the
//   platform key store; it is never written in the clear when sealing works;
// - a token that can never be unsealed drops that computer (pair again);
// - plain tokens (older file, or sealing was unavailable) are sealed on load;
// - pairing again with the same computer (same name and a shared address)
//   replaces the old entry instead of listing it twice.
// Owner: W1-B.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;

import '../../../platform/platform.dart';
import 'computer.dart';
import 'computer_color.dart';

class _Entry {
  _Entry(this.c, this.token, this.stored);

  SavedComputer c;

  /// The plain token; null while it could not be unsealed yet (key store not
  /// usable at load time; retried by [JsonComputerStore.token]).
  String? token;

  /// What goes into the file: the sealed form, or the plain token when
  /// sealing is not available.
  String stored;

  /// Only reached through its Master.
  bool get keyless => stored.isEmpty;
}

/// [ComputerStore] over a JSON file, or in memory when there is no path
/// (tests, goldens: [JsonComputerStore.memory]).
class JsonComputerStore implements ComputerStore {
  JsonComputerStore._(this.path, this._platform, this._list);

  /// In-memory store with no file and no sealing, already filled.
  factory JsonComputerStore.memory({
    List<SavedComputer> computers = const [],
    Map<String, String> tokens = const {},
  }) => JsonComputerStore._(null, null, [
    for (final c in computers) _Entry(_normal(c), tokens[c.id] ?? '', tokens[c.id] ?? ''),
  ]);

  /// Loads [path] (missing file = empty). [platform] seals and unseals the
  /// tokens; without it they are kept as they are (tests only).
  static Future<JsonComputerStore> open({required String path, PdPlatform? platform}) async {
    final list = <_Entry>[];
    var dirty = false;
    final file = File(path);
    List<Object?> raw = const [];
    if (await file.exists()) {
      try {
        final j = jsonDecode(await file.readAsString());
        if (j is List) {
          raw = j;
        } else {
          throw const FormatException('not a list');
        }
      } on FormatException {
        // Unreadable: keep it aside for a look, start empty.
        await _keepAside(file);
      } on FileSystemException {
        await _keepAside(file);
      }
    }
    for (final item in raw) {
      final c = SavedComputer.fromJson(item);
      final tok = item is Map ? item['token'] : null;
      if (c == null || tok is! String || (tok.isEmpty && c.via == null)) {
        dirty = true;
        continue;
      }
      list.removeWhere((e) => e.c.id == c.id);
      if (tok.isEmpty) {
        list.add(_Entry(c, '', ''));
        continue;
      }
      if (isSealed(tok)) {
        if (platform == null) {
          list.add(_Entry(c, null, tok));
          continue;
        }
        try {
          final plain = await platform.unseal(tok);
          if (plain == null || plain.isEmpty) {
            dirty = true; // the key is gone: this computer must be paired again
            continue;
          }
          list.add(_Entry(c, plain, tok));
        } on PlatformException {
          list.add(_Entry(c, null, tok)); // try again later; never drop on a passing failure
        }
      } else {
        // An older file with a plain token, or sealing was unavailable before.
        final stored = await _sealOrPlain(platform, tok);
        if (stored != tok) dirty = true;
        list.add(_Entry(c, tok, stored));
      }
    }
    // Without its Master there is no way to a Member.
    final masters = {for (final e in list) if (e.c.via == null) e.c.id};
    for (final e in [...list]) {
      if (e.c.via == null || masters.contains(e.c.via)) continue;
      _alone(list, e);
      dirty = true;
    }
    // Saved before computers had a colour.
    for (final e in list) {
      if (e.c.color != null) continue;
      e.c = e.c.copyWith(color: ComputerColor.next([for (final o in list) o.c.color]));
      dirty = true;
    }
    final s = JsonComputerStore._(path, platform, list);
    if (dirty) await s._persist();
    return s;
  }

  /// The file, or null for an in-memory store.
  final String? path;
  final PdPlatform? _platform;
  final List<_Entry> _list;
  final _changes = StreamController<List<SavedComputer>>.broadcast(sync: true);
  Future<void> _writing = Future.value();
  bool _closed = false;

  @override
  List<SavedComputer> get all => List.unmodifiable([for (final e in _list) e.c]);

  /// The computer with [id], or null.
  SavedComputer? byId(String id) {
    for (final e in _list) {
      if (e.c.id == id) return e.c;
    }
    return null;
  }

  @override
  Stream<List<SavedComputer>> changes() {
    late final StreamController<List<SavedComputer>> out;
    StreamSubscription<List<SavedComputer>>? sub;
    out = StreamController<List<SavedComputer>>(
      onListen: () {
        out.add(all);
        if (_closed) {
          out.close();
          return;
        }
        sub = _changes.stream.listen(out.add, onDone: out.close);
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  Future<void> add(SavedComputer c, String token) async {
    if (token.isEmpty) throw ArgumentError.value(token, 'token', 'empty');
    final stored = await _sealOrPlain(_platform, token);
    var n = _normal(c);
    bool replaced(_Entry o) =>
        o.c.id == n.id || (o.c.name == n.name && o.c.addrs.any((a) => n.addrs.contains(a)));
    final at = _list.indexWhere(replaced);
    if (at >= 0) {
      final old = _list[at].c;
      // A re-pair keeps what the user set on this phone.
      if (n.alias == null && old.alias != null) n = n.copyWith(alias: old.alias);
      if (n.color == null) n = n.copyWith(color: old.color);
      if (old.wifiToo) n = n.copyWith(wifiToo: true);
      if (old.via != null) n = n.copyWith(via: old.via);
      if (n.node == null) n = n.copyWith(node: old.node);
      for (final m in _list) {
        if (m.c.via == old.id) m.c = m.c.copyWith(via: n.id);
      }
      _list.removeWhere(replaced);
    }
    if (n.color == null) n = n.copyWith(color: ComputerColor.next([for (final e in _list) e.c.color]));
    final e = _Entry(n, token, stored);
    _list.insert(at >= 0 ? at.clamp(0, _list.length) : _list.length, e);
    await _changed();
  }

  @override
  Future<String?> token(String id) async {
    final i = _list.indexWhere((e) => e.c.id == id);
    if (i < 0) return null;
    final e = _list[i];
    if (e.token != null) return e.token!.isEmpty ? null : e.token;
    final p = _platform;
    if (p == null) return null;
    try {
      final plain = await p.unseal(e.stored);
      if (plain == null || plain.isEmpty) {
        // The key is gone: drop it, as on load.
        _list.remove(e);
        await _changed();
        return null;
      }
      e.token = plain;
      return plain;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> update(
    String id, {
    String? alias,
    ComputerColor? color,
    String? access,
    bool? keepConnected,
    bool? wifiToo,
    DateTime? lastOnline,
    String? lastAddr,
    String? version,
    int? proto,
    List<SavedAddr>? addrs,
    String? node,
  }) async {
    final i = _list.indexWhere((e) => e.c.id == id);
    if (i < 0) return;
    final old = _list[i].c;
    final a = alias?.trim();
    final next = _normal(
      old.copyWith(
        alias: (a == null || a.isEmpty) ? null : a,
        clearAlias: a != null && a.isEmpty,
        color: color,
        access: (access == 'full' || access == 'view') ? access : null,
        keepConnected: keepConnected,
        wifiToo: wifiToo,
        lastOnline: lastOnline,
        lastAddr: (lastAddr == null || lastAddr.isEmpty) ? null : lastAddr,
        version: version,
        proto: proto,
        addrs: (addrs == null || addrs.isEmpty) ? null : List.unmodifiable(addrs),
        node: node,
      ),
    );
    if (next == old) return;
    _list[i].c = next;
    for (final m in _list) {
      if (m.c.via == id) m.c = m.c.copyWith(keepConnected: next.keepConnected);
    }
    await _changed();
  }

  /// [e] is in no group anymore: on its own again, or gone.
  static void _alone(List<_Entry> list, _Entry e) {
    if (e.keyless) {
      list.remove(e);
    } else {
      e.c = e.c.copyWith(clearVia: true);
    }
  }

  @override
  Future<void> setMembers(String master, List<Member> members) async {
    final before = all;
    final m = byId(master);
    if (m == null || m.via != null) return;
    final now = <_Entry>[];
    for (final n in members) {
      final same = [
        for (final e in _list)
          if (e.c.id != master && !now.contains(e) && (e.c.node == n.node || (e.c.id == n.saved && e.c.node == null))) e,
      ];
      // The one with a key of its own: its chats and files are kept under its id.
      final e = same.where((e) => !e.keyless).firstOrNull ?? same.firstOrNull;
      _list.removeWhere((o) => same.contains(o) && o != e);
      if (e == null) {
        final c = SavedComputer(
          id: n.node,
          name: n.name,
          color: ComputerColor.next([for (final o in _list) o.c.color]),
          addrs: const [],
          access: n.viewOnly ? 'view' : 'full',
          added: DateTime.now(),
          keepConnected: m.keepConnected,
          node: n.node,
          via: master,
        );
        final added = _Entry(_normal(c), '', '');
        _list.add(added);
        now.add(added);
      } else {
        // A Member with Members of its own was a Master before.
        for (final o in _list.where((o) => o.c.via == e.c.id).toList()) {
          _alone(_list, o);
        }
        e.c = e.c.copyWith(
          name: n.name,
          access: n.viewOnly ? 'view' : 'full',
          keepConnected: m.keepConnected,
          node: n.node,
          via: master,
        );
        now.add(e);
      }
    }
    for (final e in _list.where((e) => e.c.via == master && !now.contains(e)).toList()) {
      _alone(_list, e);
    }
    _list.removeWhere(now.contains);
    _list.insertAll(_list.indexWhere((e) => e.c.id == master) + 1, now);
    if (!listEquals(before, all)) await _changed();
  }

  @override
  Future<void> forget(String id) async {
    final before = _list.length;
    _list.removeWhere((e) => e.c.id == id);
    if (_list.length == before) return;
    for (final e in _list.where((e) => e.c.via == id).toList()) {
      _alone(_list, e);
    }
    await _changed();
  }

  /// Stops [changes] streams. The store must not be used after.
  Future<void> close() async {
    _closed = true;
    await _writing;
    await _changes.close();
  }

  Future<void> _changed() async {
    if (!_closed) _changes.add(all);
    await _persist();
  }

  /// Writes the current list. Writes run one after another, each with the
  /// list as it was when it was queued, so the last write is the newest.
  Future<void> _persist() {
    final p = path;
    if (p == null) return Future.value();
    final text = jsonEncode([
      for (final e in _list) {...e.c.toJson(), 'token': e.stored},
    ]);
    final done = _writing.then((_) => _write(p, text));
    _writing = done.catchError((Object _) {});
    return done;
  }

  static Future<void> _write(String path, String text) async {
    final f = File(path);
    await f.parent.create(recursive: true);
    final tmp = File('$path.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(path);
  }

  static Future<void> _keepAside(File f) async {
    try {
      await f.rename('${f.path}.bad');
    } on FileSystemException {
      // nothing more to do
    }
  }

  static Future<String> _sealOrPlain(PdPlatform? p, String token) async {
    if (p == null) return token;
    try {
      return await p.seal(token);
    } on PlatformException {
      // No usable key store: kept plain in the app's private folder (as the
      // Tauri app did) and sealed on a later load.
      return token;
    }
  }

  /// Times are kept to the second, as in the file, so memory and disk agree.
  static SavedComputer _normal(SavedComputer c) {
    DateTime secs(DateTime t) => DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch ~/ 1000 * 1000);
    final lo = c.lastOnline;
    return c.copyWith(added: secs(c.added), lastOnline: lo == null ? null : secs(lo));
  }

  @visibleForTesting
  String? storedTokenOf(String id) {
    for (final e in _list) {
      if (e.c.id == id) return e.stored;
    }
    return null;
  }
}

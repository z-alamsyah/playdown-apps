// Live wiring of Wave 1 (integrator): the saved computers drive the links,
// and what the links learn goes back into the store.
//
//  - Every saved computer gets a link (`LinkHub.connect`) with its addresses
//    (last good first), its device token and `preferred = lastAddr`. A
//    forgotten computer's link is removed. Re-feeding after every store
//    change is safe: the same key keeps the open socket, and a computer that
//    removed this device (401) is not retried until a new pairing brings a
//    new key.
//  - `hello`: access (`view_only`), version and protocol are written back;
//    with S-C2 the computer's current addresses are merged in front of the
//    stored ones (the stored ones stay: the emulator reaches the host as
//    10.0.2.2, which the computer never lists).
//  - a Master's group (`LinkGroup`): its Members are saved as computers of
//    their own, reached on the Master's link with its addresses and key.
//  - online: `lastOnline` + `lastAddr`; offline: `lastOnline`.
//
// Owner: integrator.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/link/link.dart';
import '../features/computers/data/computer.dart';
import '../features/computers/data/cubits.dart';
import '../features/sessions/data/local_store.dart';
import 'di/di.dart';

/// At most this many addresses per computer (the companion sends ≤ 6).
const maxSavedAddrs = 6;

/// [current] (the computer's own list, S-C2) first, then the stored
/// addresses it does not list, at most [maxSavedAddrs]. Encrypted ones are
/// never the ones left out: without them the Wi-Fi ones would be dialled.
List<SavedAddr> mergeAddrs(List<SavedAddr> stored, List<SavedAddr> current) {
  final seen = <String>{};
  final out = <SavedAddr>[
    for (final a in current)
      if (seen.add(a.addr)) a,
    for (final a in stored)
      if (seen.add(a.addr)) a,
  ];
  for (var i = out.length - 1; i >= 0 && out.length > maxSavedAddrs; i--) {
    if (!out[i].encrypted) out.removeAt(i);
  }
  return out.length > maxSavedAddrs ? out.sublist(0, maxSavedAddrs) : out;
}

/// The link target of a saved computer: the addresses its key may go to.
LinkTarget targetFor(SavedComputer c, String token) => LinkTarget(
  addrs: [for (final a in c.dialOrder) LinkAddr(addr: a.addr, kind: a.kind)],
  deviceToken: token,
  preferred: c.lastAddr,
);

/// Keeps [hub] in step with [store] (see the top of this file).
class ComputerLinkFeeder {
  ComputerLinkFeeder({required this.store, required this.hub, this._homeOf}) {
    _storeSub = store.changes().listen(_feed);
    _noticeSub = hub.notices.listen(_onNotice);
  }

  final ComputerStore store;
  final LinkHub hub;
  late final StreamSubscription<List<SavedComputer>> _storeSub;
  late final StreamSubscription<LinkNotice> _noticeSub;
  final Set<String> _fed = {};

  /// The home folder computer `id` had before, when known.
  final String? Function(String id)? _homeOf;

  /// What each Master said last of its group in this run.
  final Map<String, List<GroupNode>> _groups = {};
  final Set<String> _waiting = {};
  int _gen = 0;
  bool _closed = false;

  Future<void> _feed(List<SavedComputer> list) async {
    final gen = ++_gen;
    final ids = {for (final c in list) c.id};
    for (final id in _fed.difference(ids)) {
      hub.remove(id);
    }
    _fed.retainAll(ids);
    for (final c in list) {
      final via = c.via, node = c.node;
      final at = via == null ? c : list.where((m) => m.id == via).firstOrNull;
      if (at == null) continue;
      final token = await store.token(at.id);
      if (_closed || gen != _gen) return; // a newer list is being fed
      if (token == null || token.isEmpty) continue; // key store busy: next change retries
      final target = targetFor(at, token);
      hub.connect(c.id, via == null || node == null ? target : target.member(via, node));
      _fed.add(c.id);
    }
  }

  SavedComputer? _saved(String id) {
    for (final c in store.all) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Saves the Members of [master]. One that was paired by itself is known by
  /// its `node`; one this app has not reached since it knows about nodes, by
  /// its name and home folder, while it cannot be reached at its own address
  /// (joining a group ends that).
  Future<void> _grouped(String master) async {
    final nodes = _groups[master];
    if (nodes == null) return;
    String? before(GroupNode n) {
      if (store.all.any((c) => c.node == n.node && c.addrs.isNotEmpty)) return null;
      final alike = [
        for (final c in store.all)
          if (c.id != master && c.via == null && c.node == null && c.name == n.name) c.id,
      ];
      if (alike.length != 1) return null;
      final id = alike.single, home = _homeOf?.call(id);
      if (home != null && n.home != null && home != n.home) return null;
      final s = hub.link(id).status;
      if (s.offline || s.removed) return id;
      if (!s.online && _waiting.add(id)) {
        // Still being tried: looked at again once that has ended.
        unawaited(
          hub.link(id).statusChanges
              .firstWhere((s) => s.online || s.offline || s.removed)
              .then((_) => _closed ? null : _grouped(master), onError: (Object _) {})
              .whenComplete(() => _waiting.remove(id)),
        );
      }
      return null;
    }

    await store.setMembers(master, [
      for (final n in nodes)
        if (!n.self) Member(node: n.node, name: n.name, viewOnly: n.viewOnly || (_saved(master)?.viewOnly ?? false), saved: before(n)),
    ]);
  }

  Future<void> _onNotice(LinkNotice n) async {
    final saved = _saved(n.computer);
    if (saved == null) return; // the /dev screen's links, or forgotten
    try {
      switch (n) {
        case LinkHello():
          final now = n.addrs;
          await store.update(
            saved.id,
            access: n.access,
            version: n.version,
            proto: n.proto,
            node: n.node,
            addrs: (now == null || now.isEmpty)
                ? null
                : mergeAddrs(saved.addrs, [for (final a in now) SavedAddr(addr: a.addr, kind: a.kind)]),
          );
          // Paired by itself, and in the group of another one.
          final node = n.node;
          if (saved.via == null && saved.node == null && node != null) {
            for (final e in _groups.entries.toList()) {
              if (e.key != saved.id && e.value.any((g) => !g.self && g.node == node)) await _grouped(e.key);
            }
          }
        case LinkGroup():
          _groups[saved.id] = n.nodes;
          await _grouped(saved.id);
        case LinkOnline():
          // A Member is at its Master's address.
          await store.update(saved.id, lastOnline: n.at, lastAddr: saved.via == null ? n.addr : null);
        case LinkOffline():
          await store.update(saved.id, lastOnline: n.lastOnline);
        case LinkRemoved():
          break; // the link status says removed; the screens show the dialog
      }
    } catch (e) {
      debugPrint('computers: could not save what the link learned ($e)');
    }
  }

  void dispose() {
    _closed = true;
    unawaited(_storeSub.cancel());
    unawaited(_noticeSub.cancel());
  }
}

void registerLive(Deps deps) {
  // Starts the feeder for the app's store and hub (read once in main.dart).
  deps.lazy<ComputerLinkFeeder>((deps) {
    final feeder = ComputerLinkFeeder(
      store: deps.read<ComputerStore>(),
      hub: deps.read<LinkHub>(),
      homeOf: deps.read<SessionsLocal>().home,
    );
    deps.onClose(feeder.dispose);
    return feeder;
  });
}

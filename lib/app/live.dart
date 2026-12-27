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
//  - online: `lastOnline` + `lastAddr`; offline: `lastOnline`.
//
// Owner: integrator.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/link/link.dart';
import '../data/providers.dart' show linkHubProvider;
import '../features/computers/data/providers.dart';

/// At most this many addresses per computer (the companion sends ≤ 6).
const maxSavedAddrs = 6;

/// [current] (the computer's own list, S-C2) first, then the stored
/// addresses it does not list, at most [maxSavedAddrs].
List<SavedAddr> mergeAddrs(List<SavedAddr> stored, List<SavedAddr> current) {
  final seen = <String>{};
  final out = <SavedAddr>[
    for (final a in current)
      if (seen.add(a.addr)) a,
    for (final a in stored)
      if (seen.add(a.addr)) a,
  ];
  return out.length > maxSavedAddrs ? out.sublist(0, maxSavedAddrs) : out;
}

/// The link target of a saved computer.
LinkTarget targetFor(SavedComputer c, String token) => LinkTarget(
  addrs: [for (final a in c.dialOrder) LinkAddr(addr: a.addr, kind: a.kind)],
  deviceToken: token,
  preferred: c.lastAddr,
);

/// Keeps [hub] in step with [store] (see the top of this file).
class ComputerLinkFeeder {
  ComputerLinkFeeder({required this.store, required this.hub}) {
    _storeSub = store.changes().listen(_feed);
    _noticeSub = hub.notices.listen(_onNotice);
  }

  final ComputerStore store;
  final LinkHub hub;
  late final StreamSubscription<List<SavedComputer>> _storeSub;
  late final StreamSubscription<LinkNotice> _noticeSub;
  final Set<String> _fed = {};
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
      final token = await store.token(c.id);
      if (_closed || gen != _gen) return; // a newer list is being fed
      if (token == null || token.isEmpty) continue; // key store busy: next change retries
      hub.connect(c.id, targetFor(c, token));
      _fed.add(c.id);
    }
  }

  SavedComputer? _saved(String id) {
    for (final c in store.all) {
      if (c.id == id) return c;
    }
    return null;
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
            addrs: (now == null || now.isEmpty)
                ? null
                : mergeAddrs(saved.addrs, [for (final a in now) SavedAddr(addr: a.addr, kind: a.kind)]),
          );
        case LinkOnline():
          await store.update(saved.id, lastOnline: n.at, lastAddr: n.addr);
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

/// Starts the feeder for the app's store and hub (read once in main.dart).
final computerLinkFeederProvider = Provider<ComputerLinkFeeder>((ref) {
  final feeder = ComputerLinkFeeder(store: ref.watch(computerStoreProvider), hub: ref.watch(linkHubProvider));
  ref.onDispose(feeder.dispose);
  return feeder;
});

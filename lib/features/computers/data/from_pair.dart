// A finished pairing becomes a saved computer (TR/pair.rs: id = deviceId,
// name = computerName, every address with its kind, added = now). Owner: W1-B.

import '../../pairing/data/pairing.dart';
import 'computer.dart';

/// The entry to save for [r] (without the token).
SavedComputer savedFromPair(PairResult r, {DateTime? now}) => SavedComputer(
  id: r.deviceId,
  name: r.computerName,
  addrs: List.unmodifiable(r.addrs.isNotEmpty ? r.addrs : [SavedAddr(addr: r.addr, kind: r.kind)]),
  access: r.access == 'view' ? 'view' : 'full',
  added: now ?? DateTime.now(),
  lastOnline: now ?? DateTime.now(),
  lastAddr: r.addr,
  version: r.version,
  proto: r.proto,
);

/// Saves [r] with its token (replacing an earlier pairing with the same
/// computer) and returns what was saved.
Future<SavedComputer> saveFromPair(ComputerStore store, PairResult r, {DateTime? now}) async {
  final c = savedFromPair(r, now: now);
  await store.add(c, r.token);
  return store.all.firstWhere((x) => x.id == c.id, orElse: () => c);
}

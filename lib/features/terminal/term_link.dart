// What a terminal needs from a computer's link: send ops, hear events
// (`scrollback`, `output`, `hello`, `open`, `close`), whether it is up and
// whether this device may type, and where the computer was reached (for
// links that say "localhost").
//
// Owner: W3-C (terminal).

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/link/link.dart';
import '../../data/providers.dart' show linkProvider;
import '../../data/sync/models.dart' show Json;

abstract interface class TermLink {
  bool get online;

  /// This device may only look (`hello.view_only`).
  bool get viewOnly;

  /// The address that answered ("host:port").
  String get addr;

  /// The computer's Tailscale IP from `hello`, if it has one.
  String? get tailscale;

  /// Sends one op; false when not connected.
  bool send(Json obj);

  /// Calls [fn] for every event named [ev]. Returns the unsubscriber.
  void Function() on(String ev, void Function(Json ev) fn);

  /// Counts the views of terminal [id] on this link (attach), so that only
  /// the last one to close detaches it.
  TermAttachments get attachments;
}

/// How many views of each terminal are open on one link.
class TermAttachments {
  final _count = <String, int>{};

  /// One more view of [id]; returns the count.
  int hold(String id) => _count[id] = (_count[id] ?? 0) + 1;

  /// One view of [id] fewer; returns the count left (0 = detach).
  int release(String id) {
    final n = (_count[id] ?? 1) - 1;
    if (n <= 0) {
      _count.remove(id);
      return 0;
    }
    return _count[id] = n;
  }

  int count(String id) => _count[id] ?? 0;
}

class _PdTermLink implements TermLink {
  _PdTermLink(this._link);

  final PdLink _link;

  @override
  final attachments = TermAttachments();

  @override
  bool get online => _link.online;

  @override
  bool get viewOnly => _link.viewOnly;

  @override
  String get addr => _link.status.addr;

  @override
  String? get tailscale => _link.status.tailscale;

  @override
  bool send(Json obj) => _link.send(obj);

  @override
  void Function() on(String ev, void Function(Json ev) fn) => _link.on(ev, fn);
}

final _adapters = Expando<TermLink>('termLink');

/// The terminal side of [link] (one per link, so the view counts are shared).
TermLink termLinkOf(PdLink link) => _adapters[link] ??= _PdTermLink(link);

/// The terminal link of a computer. Tests override it with a fake.
final terminalLinkProvider = Provider.family<TermLink, String>((ref, computer) => termLinkOf(ref.watch(linkProvider(computer))));

// Fakes for the W3-C terminal tests: a computer link that records every op
// and lets a test play the computer's events.
//
// Owner: W3-C (terminal).

import 'dart:convert';

import 'package:playdown_mobile/data/sync/models.dart' show Json;
import 'package:playdown_mobile/features/terminal/term_link.dart';

class FakeTermLink implements TermLink {
  FakeTermLink({this.online = true, this.viewOnly = false, this.addr = '10.0.2.2:7499', this.tailscale});

  @override
  bool online;

  @override
  bool viewOnly;

  @override
  String addr;

  @override
  String? tailscale;

  @override
  final attachments = TermAttachments();

  final List<Json> sent = [];
  final Map<String, Set<void Function(Json)>> _handlers = {};

  @override
  bool send(Json obj) {
    if (!online) return false;
    sent.add(obj);
    return true;
  }

  @override
  void Function() on(String ev, void Function(Json ev) fn) {
    final set = _handlers.putIfAbsent(ev, () => {});
    set.add(fn);
    return () => set.remove(fn);
  }

  int listeners(String ev) => _handlers[ev]?.length ?? 0;

  /// Plays one event from the computer.
  void emit(Json ev) {
    for (final fn in List.of(_handlers[ev['ev']] ?? const <void Function(Json)>{})) {
      fn(ev);
    }
  }

  void scrollback(String id, Object data) => emit({'ev': 'scrollback', 'id': id, 'data': _b64(data)});
  void output(String id, Object data) => emit({'ev': 'output', 'id': id, 'data': _b64(data)});

  /// The link (re)opened.
  void open() {
    online = true;
    emit({'ev': 'open'});
  }

  void close() {
    online = false;
    emit({'ev': 'close'});
  }

  static String _b64(Object data) => base64Encode(data is String ? utf8.encode(data) : data as List<int>);

  /// The ops named [op].
  List<Json> ops(String op) => [for (final o in sent) if (o['op'] == op) o];

  /// Decoded `input` data, in order.
  List<String> get inputs => [for (final o in ops('input')) utf8.decode(base64Decode(o['data'] as String))];
}

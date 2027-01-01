// The other computers of a group, on the one link to its Master (the
// engine's contract, K6.5). What is said to or by another computer carries its
// `node`. Each gets a connection of its own here, so that the rest of the app
// talks to all of them in the same way.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'link.dart';

/// A computer of the group, as the Master lists it.
@immutable
class GroupNode {
  const GroupNode({
    required this.node,
    required this.name,
    this.online = false,
    this.old = false,
    this.self = false,
    this.viewOnly = false,
    this.home,
    this.caps = const [],
  });

  /// Null when it has no usable ID: that goes into messages as it is.
  static GroupNode? fromJson(Object? j) {
    if (j is! Map) return null;
    final node = j['node'];
    if (node is! String || !_id.hasMatch(node)) return null;
    return GroupNode(
      node: node,
      name: j['name'] is String && (j['name'] as String).isNotEmpty ? j['name'] as String : node,
      online: j['status'] == 'online',
      old: j['status'] == 'update',
      self: j['self'] == true,
      viewOnly: j['view_only'] == true,
      home: j['home'] is String ? j['home'] as String : null,
      caps: j['caps'] is List ? [for (final c in j['caps'] as List) '$c'] : const [],
    );
  }

  static final _id = RegExp(r'^[0-9a-f]{16}$');

  final String node;
  final String name;
  final bool online;

  /// Its Playdown has to be updated before it can be reached.
  final bool old;

  /// The Master itself.
  final bool self;
  final bool viewOnly;
  final String? home;
  final List<String> caps;
}

/// The Members behind one link.
class Nodes {
  Nodes(this._send);

  /// Sends a text to the Master.
  final void Function(String text) _send;

  /// The Master was asked for its group: texts can have a `node` now.
  bool on = false;

  final _open = <String, _Tunnel>{};

  /// The `hello` of each that can be reached, and what it said before its
  /// connection was there.
  final _hello = <String, String>{};
  final _early = <String, List<String>>{};
  var _old = const <String>{};
  static const _maxEarly = 64;

  /// The error of the link to a Member whose Playdown has to be updated.
  static const memberOld = 'update';

  bool has(String node) => _hello.containsKey(node);

  /// Opens the connection to [node]; fails while it cannot be reached.
  LinkSocket open(String node, {required void Function(String text) onText, required void Function() onClosed}) {
    if (!has(node)) throw LinkError(_old.contains(node) ? memberOld : 'not reachable');
    final t = _open[node] = _Tunnel(this, node, onText, onClosed);
    // Whoever opened it has it after this turn.
    Timer.run(() {
      if (_open[node] != t) return;
      onText(_hello[node]!);
      t.ready = true;
      _early.remove(node)?.forEach(onText);
    });
    return t;
  }

  /// The Master's newest list. [viewOnly]: this device may only look there,
  /// so also at its Members.
  void listed(List<GroupNode> all, {required int proto, required bool viewOnly}) {
    final now = {for (final n in all) if (n.online && !n.self) n.node: n};
    _old = {for (final n in all) if (n.old) n.node};
    for (final gone in [..._hello.keys.where((n) => !now.containsKey(n))]) {
      _lost(gone);
    }
    for (final n in now.values) {
      _reached(
        n.node,
        jsonEncode({
          'ev': 'hello',
          'proto': proto,
          'view_only': n.viewOnly || viewOnly,
          'playdown': true,
          'home': ?n.home,
          'engine': {'node': n.node, 'caps': n.caps},
        }),
      );
    }
  }

  /// The link to the Master ended.
  void closed() {
    on = false;
    _old = const {};
    [..._hello.keys].forEach(_lost);
  }

  /// [text] as the Master said it, or null when it was of a Member, which has
  /// it now.
  String? mine(String text) {
    if (!on) return text;
    final (node, line) = split(text);
    if (node == null) return line;
    final t = _open[node];
    if (t != null && t.ready) {
      t.onText(line);
    } else if (has(node)) {
      // Its lists come right behind the news that it is there.
      final early = _early[node] ??= [];
      if (early.length == _maxEarly) early.removeAt(0);
      early.add(line);
    }
    return null;
  }

  /// [node] can be reached, or what may be done there is different now.
  void _reached(String node, String hello) {
    final was = _hello[node];
    _hello[node] = hello;
    final t = _open[node];
    if (was != hello && t != null && t.ready) t.onText(hello);
  }

  void _lost(String node) {
    _hello.remove(node);
    _early.remove(node);
    _open.remove(node)?.onClosed();
  }

  static const _key = ',"node":"', _id = 16;
  static const _tail = _key.length + _id + 2;

  /// Whose line it is; null: the Master's. A line of a Member is passed on as
  /// it came, with the node at its end, so a chat of 2 MB is not read for
  /// this. Only what the Master says for one that it cannot reach has it
  /// somewhere else, and that is short.
  @visibleForTesting
  static (String? node, String line) split(String text) {
    final at = text.length - _tail;
    if (at > 0 && text.startsWith(_key, at) && text.endsWith('"}')) {
      return (text.substring(at + _key.length, text.length - 2), '${text.substring(0, at)}}');
    }
    if (text.startsWith('{"ev":"part"')) {
      final e = jsonDecode(text) as Map<String, dynamic>, k = '${e['k']}'.split('/');
      return k.length == 2 ? (k.first, jsonEncode({...e, 'k': k.last})) : (null, text);
    }
    if (text.length < 2000 && text.contains('"why":') && text.contains('"node":')) {
      final e = jsonDecode(text) as Map<String, dynamic>, node = e.remove('node');
      if (node is String) return (node, jsonEncode(e));
    }
    return (null, text);
  }

  /// [text] for [node]. Of one that goes in parts the first has the beginning.
  @visibleForTesting
  static String named(String node, String text) {
    if (!text.startsWith('{"op":"part"')) return '{"node":"$node",${text.substring(1)}';
    final part = jsonDecode(text) as Map<String, dynamic>;
    return jsonEncode({
      ...part,
      'k': '$node/${part['k']}',
      if (part['i'] == 0) 'd': '{"node":"$node",${'${part['d']}'.substring(1)}',
    });
  }
}

class _Tunnel implements LinkSocket {
  _Tunnel(this._nodes, this.node, this.onText, this.onClosed);

  final Nodes _nodes;
  final String node;
  final void Function(String text) onText;
  final void Function() onClosed;
  bool ready = false;

  @override
  void send(String text) {
    // Whether the Master is there, its own link asks.
    if (text.startsWith('{"op":"ping"')) return scheduleMicrotask(() => onText('{"ev":"pong"}'));
    _nodes._send(Nodes.named(node, text));
  }

  @override
  void close() {
    if (_nodes._open[node] == this) _nodes._open.remove(node);
  }
}

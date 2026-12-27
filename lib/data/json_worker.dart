// JSON decoding off the UI thread. A chat's window is up to 1-2 MB of JSON,
// and while Claude works in a long turn the computer sends that turn again
// four times a second: decoded on the UI thread, a slow phone drops frames for
// it. One worker isolate, started with the first big text and kept.

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

class JsonWorker {
  JsonWorker();

  static final shared = JsonWorker();

  /// Texts shorter than this are decoded where they are: handing them over
  /// costs more than it saves.
  static const big = 24 * 1024;

  Future<SendPort?>? _port;
  final _waiting = <int, Completer<List<Object?>>>{};
  int _id = 0;

  static Object? decodeHere(String text) {
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  /// [texts] decoded, in order; null for one that is not JSON.
  Future<List<Object?>> decodeAll(List<String> texts) async {
    var size = 0;
    for (final t in texts) {
      size += t.length;
    }
    if (size < big) return [for (final t in texts) decodeHere(t)];
    final port = await (_port ??= _start());
    if (port == null) return [for (final t in texts) decodeHere(t)];
    final id = ++_id;
    final c = _waiting[id] = Completer<List<Object?>>();
    port.send((id, texts));
    return c.future;
  }

  Future<Object?> decode(String text) async => (await decodeAll([text])).first;

  /// Null when no isolate could be started: everything is decoded here then.
  Future<SendPort?> _start() async {
    final ready = Completer<SendPort?>();
    final from = RawReceivePort();
    from.handler = (Object? m) {
      switch (m) {
        case final SendPort p:
          ready.complete(p);
        case (final int id, final List<Object?> out):
          _waiting.remove(id)?.complete(out);
      }
    };
    try {
      await Isolate.spawn(_work, from.sendPort, debugName: 'json');
    } catch (_) {
      from.close();
      return null;
    }
    return ready.future;
  }

  static void _work(SendPort to) {
    final inbox = RawReceivePort();
    inbox.handler = (Object? m) {
      if (m case (final int id, final List<String> texts)) to.send((id, [for (final t in texts) decodeHere(t)]));
    };
    to.send(inbox.sendPort);
  }
}

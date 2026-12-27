// The real socket: dart:io WebSocket (plain ws:// over the LAN or Tailscale,
// wss:// for an https address).

import 'dart:async';
import 'dart:io';

import 'link.dart';

/// Opens [addr] of [target] (Tauri `link.rs connect`, one address).
Future<LinkSocket> openIoSocket(
  LinkTarget target,
  LinkAddr addr, {
  required Duration timeout,
  required void Function(String text) onText,
  required void Function() onClosed,
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  WebSocket ws;
  try {
    ws = await WebSocket.connect(target.wsUriFor(addr).toString(), customClient: client).timeout(timeout + const Duration(seconds: 2));
  } catch (e) {
    // The computer answered but would not upgrade: a paired app that was
    // removed gets 401, and the upgrade error does not say which status it
    // was, so ask /auth (never for a per-run token, never when nothing
    // answered).
    final answered = e is WebSocketException || e is HttpException;
    final revoked = target.paired && answered && await _revoked(target, addr, client);
    client.close(force: true);
    if (revoked) throw const LinkRevoked();
    throw LinkError(e is TimeoutException ? 'could not connect (timed out)' : 'could not connect');
  }
  var closed = false;
  void done() {
    if (closed) return;
    closed = true;
    client.close(force: true);
    onClosed();
  }

  ws.listen(
    (m) {
      if (m is String) onText(m);
    },
    onDone: done,
    onError: (Object _) => done(),
    cancelOnError: true,
  );
  return _IoSocket(ws);
}

Future<bool> _revoked(LinkTarget t, LinkAddr a, HttpClient client) async {
  try {
    final req = await client.getUrl(t.authUriFor(a)).timeout(const Duration(seconds: 5));
    final res = await req.close().timeout(const Duration(seconds: 5));
    await res.drain<void>();
    return res.statusCode == HttpStatus.unauthorized;
  } catch (_) {
    return false;
  }
}

class _IoSocket implements LinkSocket {
  _IoSocket(this._ws);

  final WebSocket _ws;

  @override
  void send(String text) {
    if (_ws.readyState == WebSocket.open) _ws.add(text);
  }

  @override
  void close() => unawaited(_ws.close());
}

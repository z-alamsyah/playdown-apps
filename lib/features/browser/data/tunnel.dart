// One connection to a site, made from the computer: `GET /tunnel` on
// playdown-remote (proto 7, src/tunnel.rs). One WebSocket is one TCP
// connection; binary messages are its bytes. The computer looks the name up
// and connects, so whatever network it is on applies: its DNS, a VPN, the proxy
// of its settings, or none of these.

import 'dart:async';
import 'dart:io';

import '../../../data/link/link.dart';

/// The first companion protocol with `/tunnel`.
const tunnelProto = 7;

/// Why a site could not be reached through the computer.
enum TunnelFailure {
  /// The link to the computer is down.
  offline,

  /// The companion is older than [tunnelProto].
  old,

  /// A Member of a group, reached through its Master.
  group,

  /// This device may look only.
  viewOnly,

  /// The computer no longer lists this device.
  notPaired,

  /// The computer does not know the name (a typo, or another network).
  noSuchName,

  /// The site refused, or there is no way there from the computer.
  refused,

  /// Nothing answered.
  timeout,

  /// The proxy in the computer's settings wants a password.
  proxyPassword,

  /// Too many connections at once.
  busy,
}

class TunnelException implements Exception {
  const TunnelException(this.why);

  final TunnelFailure why;

  @override
  String toString() => 'tunnel: ${why.name}';
}

/// An open connection. Both directions wait for a slow reader.
abstract interface class Tunnel {
  /// The site's bytes, until it closes.
  Stream<List<int>> get down;

  /// Sends [up] to the site; done when [up] is, or when the tunnel closed.
  Future<void> send(Stream<List<int>> up);

  void close();
}

/// `plain`: for one `http://` request, which a proxy of the computer takes in
/// another way.
typedef TunnelOpener = Future<Tunnel> Function(String host, int port, {bool plain});

/// `host:port`, with brackets around an IPv6 host.
String tunnelTarget(String host, int port) => host.contains(':') ? '[$host]:$port' : '$host:$port';

/// Opens connections through the computer of [link].
class LinkTunnels {
  LinkTunnels(this.link, {this.linkWait = const Duration(seconds: 8)});

  final PdLink link;

  /// Back in front the link takes a moment to come up; pages ask at once.
  final Duration linkWait;

  final HttpClient _client = HttpClient()..connectionTimeout = const Duration(seconds: 6);

  Future<Tunnel> open(String host, int port, {bool plain = false}) async {
    var s = link.status;
    if (!s.online || s.proto == 0) {
      try {
        s = await link.statusChanges.firstWhere((s) => s.online && s.proto > 0).timeout(linkWait);
      } catch (_) {
        throw const TunnelException(TunnelFailure.offline);
      }
    }
    final target = link.target;
    if (target == null || !target.paired) throw const TunnelException(TunnelFailure.notPaired);
    // A Master takes files to its Members, not connections.
    if (target.node != null) throw const TunnelException(TunnelFailure.group);
    if (s.proto < tunnelProto) throw const TunnelException(TunnelFailure.old);
    if (s.viewOnly) throw const TunnelException(TunnelFailure.viewOnly);
    // The address the link is up on now.
    final addr = target.addrs.firstWhere((a) => a.addr == s.addr, orElse: () => LinkAddr(addr: s.addr, kind: s.kind));
    final opening = WebSocket.connect(
      target.tunnelUriFor(addr, tunnelTarget(host, port), plain: plain).toString(),
      customClient: _client,
      // What goes through is encrypted or compressed already.
      compression: CompressionOptions.compressionOff,
    );
    try {
      // The computer itself gives up after 15 s.
      return _WsTunnel(await opening.timeout(const Duration(seconds: 22)));
    } on TimeoutException {
      unawaited(opening.then((ws) => ws.close(), onError: (Object _) {}));
      throw const TunnelException(TunnelFailure.timeout);
    } on WebSocketException catch (e) {
      throw TunnelException(failureOf(e.httpStatusCode));
    } catch (_) {
      throw const TunnelException(TunnelFailure.offline);
    }
  }

  void close() => _client.close(force: true);
}

/// The companion's answer to the upgrade (`tunnel_upgrade` in web.rs).
TunnelFailure failureOf(int? status) => switch (status) {
  401 => TunnelFailure.notPaired,
  403 => TunnelFailure.viewOnly,
  404 => TunnelFailure.noSuchName,
  407 => TunnelFailure.proxyPassword,
  503 => TunnelFailure.busy,
  504 => TunnelFailure.timeout,
  _ => TunnelFailure.refused,
};

class _WsTunnel implements Tunnel {
  _WsTunnel(this._ws);

  final WebSocket _ws;

  @override
  Stream<List<int>> get down => _ws.where((m) => m is List<int>).cast<List<int>>();

  @override
  Future<void> send(Stream<List<int>> up) => _ws.addStream(up);

  @override
  void close() => unawaited(_ws.close().catchError((Object _) {}));
}

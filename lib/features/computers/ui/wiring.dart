// The seams between the pairing / computers UI (W1-D) and the other Wave 1
// units: the computer store and platform channel (W1-B), the links (W1-C),
// the pairing client (W1-A) and the companion's self-unpair (S-C1).
//
// [ComputerStoreSeam] defaults to null: the screens then draw the
// mock fixtures (goldens, the debug gallery, widget tests of other groups)
// and P0 draws the design's permission dialog. The app turns the live data
// on with one setup in main.dart (next to W1-B's own):
//
//   make<ComputerStoreSeam>((deps) => ComputerStoreSeam(deps.read<ComputerStore>())),
//
// In live mode the screens also use W1-B's PdPlatform,
// DeviceNameSettingCubit and NotifyPermissionCubit, W1-A's
// PairStart and the app's LinkHub.
//
// Owner: W1-D (pairing + computers UI).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../app/di/di.dart';
import '../../../data/link/link.dart';
import '../data/computer.dart';

/// The saved computers (W1-B). Null = not wired: screens show the mock data.
class ComputerStoreSeam extends Held<ComputerStore?> {
  const ComputerStoreSeam(super.it);
}

// ------------------------------------------------------------------ links

/// What the computer screens need from the links (a port over [LinkHub], so
/// tests can drive the states without sockets).
abstract class ComputerLinks {
  LinkStatus status(String id);

  Stream<LinkStatus> changes(String id);

  /// Try again now (resets the backoff).
  void retry(String id);

  /// Runs an allowlisted command on that computer (`rpc` op).
  Future<Object?> rpc(String id, String cmd, Map<String, Object?> args, {Duration timeout});

  /// The computer was forgotten: drop its link.
  void remove(String id);
}

/// [ComputerLinks] over the app's [LinkHub].
class HubComputerLinks implements ComputerLinks {
  HubComputerLinks(this.hub);

  final LinkHub hub;

  @override
  LinkStatus status(String id) => hub.link(id).status;

  @override
  Stream<LinkStatus> changes(String id) => hub.link(id).statusChanges;

  @override
  void retry(String id) => hub.link(id).retryNow();

  @override
  Future<Object?> rpc(String id, String cmd, Map<String, Object?> args, {Duration timeout = const Duration(seconds: 30)}) =>
      hub.link(id).rpc<Object?>(cmd, args, timeout);

  @override
  void remove(String id) => hub.remove(id);
}

// ----------------------------------------------------------------- unpair

/// D-6: ask the computer to remove this device (S-C1). True when it did;
/// false when the companion is older (no such endpoint) or unreachable, in
/// which case the computer is forgotten on the phone only.
typedef Unpairer = Future<bool> Function(SavedComputer c, String token);

class Unpair extends Held<Unpairer> {
  const Unpair(super.it);
}

/// `POST http(s)://<addr>/unpair` with `{"dt":"<token>"}` → 204 (S-C1), the
/// last good address first, 4 s per address. The token goes in the body, not
/// the URL, so it never lands in a request log. An `https` address
/// (`host:443`, S-C2) is asked over https.
Future<bool> httpUnpair(SavedComputer c, String token, {Duration timeout = const Duration(seconds: 4)}) async {
  final kinds = {for (final a in c.addrs) a.addr: a.kind};
  final addrs = <String>[
    ?c.lastAddr,
    for (final a in c.addrs)
      if (a.addr != c.lastAddr) a.addr,
  ];
  for (final addr in addrs) {
    final uri = unpairUri(addr, https: kinds[addr] == 'https');
    if (uri == null) continue;
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.postUrl(uri).timeout(timeout);
      final body = utf8.encode(jsonEncode({'dt': token}));
      req.headers.contentType = ContentType.json;
      req.headers.contentLength = body.length;
      req.add(body);
      final res = await req.close().timeout(timeout);
      unawaited(res.drain<void>().catchError((_) {}));
      if (res.statusCode == 204 || res.statusCode == 200) return true;
      // 401: already removed there. 404 / 405: a companion without S-C1.
      return res.statusCode == 401;
    } catch (_) {
      // Unreachable on this address: try the next one.
    } finally {
      client.close(force: true);
    }
  }
  return false;
}

/// `/unpair` on [addr] (`host:port`, `[v6]:port`, or an `https://` URL);
/// null when it cannot be read.
@visibleForTesting
Uri? unpairUri(String addr, {bool https = false}) {
  final a = addr.trim();
  if (a.startsWith('https://') || a.startsWith('http://')) {
    final u = Uri.tryParse(a);
    if (u == null || u.host.isEmpty) return null;
    return Uri(scheme: u.scheme, host: u.host, port: u.port, path: '/unpair');
  }
  final u = Uri.tryParse('${https ? 'https' : 'http'}://$a');
  if (u == null || u.host.isEmpty) return null;
  return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : (https ? 443 : 7423), path: '/unpair');
}

/// Fallback device / platform names when no platform channel is wired.
String fallbackDeviceName() => switch (defaultTargetPlatform) {
  TargetPlatform.iOS => 'iPhone',
  _ => 'Android device',
};

String fallbackPlatformName() => switch (defaultTargetPlatform) {
  TargetPlatform.iOS => 'iOS',
  _ => 'Android',
};

void registerComputersWiring(Deps deps) {
  deps.lazy<ComputerStoreSeam>((deps) => ComputerStoreSeam(null));
  deps.lazy<ComputerLinks>((deps) => HubComputerLinks(deps.read<LinkHub>()));
  deps.lazy<Unpair>((deps) => Unpair(httpUnpair));
}

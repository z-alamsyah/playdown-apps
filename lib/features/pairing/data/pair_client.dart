// The pairing run (FEATURE_MAP.md PAIR-2): `GET /info` on each address in
// turn, then `POST /pair` on the first that answered, waiting up to 135 s for
// a person to press Approve on the computer. Cancel closes the connection, so
// the computer's dialog goes away.
//
// Port of PD/mobile/src-tauri/src/pair.rs (`reach`, `pair`), lib.rs (limits)
// and http.rs (cancellable request with connect / read timeouts).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../computers/data/computer.dart';
import 'pairing.dart';

/// Timeouts of one pairing run (TR/pair.rs).
class PairTimeouts {
  const PairTimeouts({
    this.infoConnect = const Duration(seconds: 3),
    this.infoRead = const Duration(seconds: 4),
    this.pairConnect = const Duration(seconds: 4),
    this.pairWait = const Duration(seconds: 135),
  });

  /// `GET /info`: connect, then the whole answer.
  final Duration infoConnect;
  final Duration infoRead;

  /// `POST /pair`: connect, then the wait for a person (the companion waits
  /// 120 s, so the app waits a bit longer to get its `timeout` answer).
  final Duration pairConnect;
  final Duration pairWait;
}

/// One HTTP answer.
class PairHttpResponse {
  const PairHttpResponse(this.status, this.body);

  final int status;
  final String body;
}

/// The read deadline passed with no (complete) answer.
class PairTimedOut implements Exception {
  const PairTimedOut();

  @override
  String toString() => 'PairTimedOut';
}

/// Plain HTTP to `host:port`. One instance per pairing run.
abstract class PairTransport {
  /// Sends [method] [path] to [addr] (`host:port`). Fails with [PairTimedOut]
  /// when the answer does not arrive within [read]; any other failure (connect
  /// timeout, refused, closed, too big) with another error.
  Future<PairHttpResponse> request(
    String addr,
    String method,
    String path, {
    String? body,
    required Duration connect,
    required Duration read,
  });

  /// Aborts whatever is in flight at once and refuses new requests.
  void close();
}

/// [PairTransport] over `dart:io` [HttpClient]: no proxy, no keep-alive,
/// answers capped at 1 MiB.
class IoPairTransport implements PairTransport {
  IoPairTransport() {
    _client
      ..findProxy = ((_) => 'DIRECT')
      ..userAgent = 'Playdown'
      ..idleTimeout = const Duration(seconds: 1);
  }

  static const int maxBody = 1 << 20;

  final HttpClient _client = HttpClient();
  final Set<HttpClientRequest> _open = {};
  bool _closed = false;

  @override
  Future<PairHttpResponse> request(
    String addr,
    String method,
    String path, {
    String? body,
    required Duration connect,
    required Duration read,
  }) async {
    if (_closed) throw StateError('closed');
    _client.connectionTimeout = connect;
    final req = await _client.openUrl(method, Uri.parse('http://$addr$path'));
    if (_closed) {
      req.abort();
      throw StateError('closed');
    }
    _open.add(req);
    try {
      final bytes = body == null ? const <int>[] : utf8.encode(body);
      req
        ..persistentConnection = false
        ..followRedirects = false
        ..contentLength = bytes.length;
      req.headers
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(HttpHeaders.contentTypeHeader, 'application/json');
      req.add(bytes);
      final deadline = DateTime.now().add(read);
      final resp = await req.close().timeout(
        read,
        onTimeout: () {
          req.abort(const PairTimedOut());
          throw const PairTimedOut();
        },
      );
      final left = deadline.difference(DateTime.now());
      final out = BytesBuilder(copy: false);
      final done = Completer<void>();
      late final StreamSubscription<List<int>> sub;
      sub = resp.listen(
        (chunk) {
          out.add(chunk);
          if (out.length > maxBody && !done.isCompleted) {
            sub.cancel();
            done.completeError(const HttpException('answer too big'));
          }
        },
        onError: (Object e) {
          if (!done.isCompleted) done.completeError(e);
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
        cancelOnError: true,
      );
      await done.future.timeout(
        left.isNegative ? Duration.zero : left,
        onTimeout: () {
          sub.cancel();
          throw const PairTimedOut();
        },
      );
      return PairHttpResponse(resp.statusCode, utf8.decode(out.takeBytes(), allowMalformed: true));
    } finally {
      _open.remove(req);
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    for (final r in _open.toList()) {
      r.abort();
    }
    _client.close(force: true);
  }
}

/// Runs pairings. The defaults are the real ones; tests inject a transport, a
/// nonce and short timeouts.
class PairClient {
  const PairClient({this.transport, this.nonce, this.timeouts = const PairTimeouts()});

  /// A new transport per run (default [IoPairTransport]).
  final PairTransport Function()? transport;

  /// The nonce the digits are made from (default 16 random bytes as hex).
  final String Function()? nonce;
  final PairTimeouts timeouts;

  /// See [startPairing].
  PairSession start({
    required List<String> addrs,
    required String code,
    required String deviceName,
    required String platform,
  }) {
    final s = _Session(
      transport: (transport ?? IoPairTransport.new)(),
      nonce: (nonce ?? randomNonce)(),
      timeouts: timeouts,
    );
    s._start(List.of(addrs), code.trim(), deviceName, platform);
    return s;
  }
}

/// 16 random bytes as 32 hex characters (the companion accepts 8–64 of
/// `[A-Za-z0-9_-]`).
String randomNonce() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// At most this many addresses are kept for one computer.
const int _maxSaved = 12;

class _Session implements PairSession {
  _Session({required this.transport, required this.nonce, required this.timeouts}) {
    // A caller that only watches [progress] must not see an unhandled error.
    _done.future.ignore();
  }

  final PairTransport transport;
  final String nonce;
  final PairTimeouts timeouts;

  final StreamController<PairProgress> _events = StreamController.broadcast(sync: true);
  final Completer<PairResult> _done = Completer();
  PairProgress? _latest;
  bool _cancelled = false;

  @override
  Stream<PairProgress> get progress => Stream.multi((m) {
    final latest = _latest;
    if (latest != null) m.add(latest);
    if (_events.isClosed) {
      m.close();
      return;
    }
    final sub = _events.stream.listen(m.add, onDone: m.close);
    m.onCancel = sub.cancel;
  });

  @override
  Future<PairResult> get result => _done.future;

  @override
  void cancel() {
    if (_done.isCompleted) return;
    _cancelled = true;
    transport.close();
    _end(error: const PairError(PairError.userCancelled));
  }

  void _emit(PairProgress p) {
    if (_events.isClosed) return;
    _latest = p;
    _events.add(p);
  }

  void _end({PairResult? ok, PairError? error}) {
    if (_done.isCompleted) return;
    if (ok != null) {
      _done.complete(ok);
    } else {
      _done.completeError(error!);
    }
    _events.close();
  }

  void _start(List<String> addrs, String code, String deviceName, String platform) {
    // Microtask: the caller gets the session (and can listen) before the
    // first event, and an immediate failure still goes through [result].
    scheduleMicrotask(() async {
      try {
        final r = await _pair(addrs, code, deviceName, platform);
        _end(ok: r);
      } on PairError catch (e) {
        _end(error: e);
      } catch (_) {
        _end(error: const PairError(PairError.failed));
      } finally {
        if (!_cancelled) transport.close();
      }
    });
  }

  void _check() {
    if (_cancelled) throw const PairError(PairError.userCancelled);
  }

  Future<PairResult> _pair(List<String> addrs, String code, String deviceName, String platform) async {
    // TR/lib.rs: code ≤ 32 bytes, device name ≤ 200 bytes.
    if (utf8.encode(code).length > 32 || utf8.encode(deviceName).length > 200) {
      throw const PairError(PairError.badRequest);
    }
    // TR/pair.rs: 1–6 addresses, each allowed.
    if (addrs.isEmpty || addrs.length > maxPairAddrs || !addrs.every(allowedHost)) {
      throw const PairError(PairError.badAddress);
    }
    _emit(PairReaching(List.unmodifiable(addrs)));

    // Reach: GET /info on each address in turn; the first that answers.
    String? addr;
    Map<String, dynamic>? info;
    final tried = <String>[];
    for (final a in addrs) {
      _check();
      try {
        final r = await transport.request(a, 'GET', '/info', connect: timeouts.infoConnect, read: timeouts.infoRead);
        _check();
        final v = r.status == 200 ? _json(r.body) : null;
        if (v != null) {
          addr = a;
          info = v;
          break;
        }
      } on PairError {
        rethrow;
      } catch (_) {
        _check();
      }
      tried.add(a);
    }
    if (addr == null || info == null) throw PairError(PairError.unreachable, tried: List.unmodifiable(tried));

    final proto = info['proto'] is num ? (info['proto'] as num).toInt() : 0;
    if (proto < 2) throw const PairError(PairError.updatePlaydown);
    // Nothing open on the computer: the same answer as a bad code.
    if (info['pairing'] != true) throw const PairError(PairError.invalidOrExpired);
    final infoName = info['name'];
    final name = infoName is String && infoName.isNotEmpty ? infoName : 'Computer';
    final kind = kindOf(addr);
    _emit(PairWaiting(confirm: confirmDigits(code, nonce), addr: addr, kind: kind, computerName: name));

    final body = jsonEncode({'code': code, 'deviceName': deviceName, 'platform': platform, 'nonce': nonce});
    final PairHttpResponse r;
    try {
      r = await transport.request(
        addr,
        'POST',
        '/pair',
        body: body,
        connect: timeouts.pairConnect,
        read: timeouts.pairWait,
      );
    } on PairTimedOut {
      _check();
      throw const PairError(PairError.timeout);
    } catch (_) {
      _check();
      throw const PairError(PairError.cancelledOrLost);
    }
    _check();
    final v = _json(r.body);
    if (r.status != 200) {
      final e = v?['error'];
      throw PairError(e is String && e.isNotEmpty ? e : PairError.failed);
    }
    final token = v?['token'], access = v?['access'];
    if (token is! String || token.isEmpty || access is! String || access.isEmpty) {
      throw const PairError(PairError.failed);
    }
    final deviceId = v!['deviceId'], computerName = v['computerName'];
    return PairResult(
      token: token,
      access: access,
      deviceId: deviceId is String && deviceId.isNotEmpty ? deviceId : nonce,
      computerName: computerName is String && computerName.isNotEmpty ? computerName : name,
      addr: addr,
      kind: kind,
      // S-C2: the computer's own list comes with the 200 answer of /pair
      // (and with /info only for a device that has a token).
      addrs: List.unmodifiable(savedAddrs(addrs, [
        if (v['addrs'] is List) ...v['addrs'] as List,
        if (info['addrs'] is List) ...info['addrs'] as List,
      ])),
      version: info['version'] is String ? info['version'] as String : null,
      proto: proto,
    );
  }
}

Map<String, dynamic>? _json(String body) {
  try {
    final v = jsonDecode(body);
    return v is Map<String, dynamic> ? v : null;
  } on FormatException {
    return null;
  }
}

/// The addresses to keep: [given] in their order (kind from [kindOf]), then
/// each extra address the computer listed in `/info.addrs` (companion change
/// S-C2: `[{addr, kind}]` or plain strings) that is allowed and not already
/// there. Allowed = [allowedHost], or an `https://…ts.net` Tailscale Serve URL.
List<SavedAddr> savedAddrs(List<String> given, Object? listed) {
  final out = <SavedAddr>[for (final a in given) SavedAddr(addr: a, kind: kindOf(a))];
  final seen = {for (final a in given) a.toLowerCase()};
  if (listed is List) {
    for (final e in listed) {
      final a = e is String ? e : (e is Map ? e['addr'] : null);
      if (a is! String) continue;
      final addr = a.trim();
      if (addr.isEmpty || seen.contains(addr.toLowerCase())) continue;
      final https = _tailscaleHttps(addr);
      if (!https && !allowedHost(addr)) continue;
      final k = e is Map ? e['kind'] : null;
      // The companion gives its https address as `name.ts.net:443`, kind
      // 'https' (connect with https:// and wss://): the kind it sends wins.
      final kind = https ? 'https' : (k == 'tailscale' || k == 'lan' || k == 'https' ? k as String : kindOf(addr));
      out.add(SavedAddr(addr: addr, kind: kind));
      seen.add(addr.toLowerCase());
      if (out.length >= _maxSaved) break;
    }
  }
  return out;
}

bool _tailscaleHttps(String a) {
  final u = Uri.tryParse(a);
  return u != null &&
      u.scheme == 'https' &&
      u.host.endsWith('.ts.net') &&
      u.userInfo.isEmpty &&
      !u.hasQuery &&
      !u.hasFragment &&
      (u.path.isEmpty || u.path == '/') &&
      a.length <= 200;
}

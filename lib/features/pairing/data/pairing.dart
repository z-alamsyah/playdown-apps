// Pairing core (FEATURE_MAP.md PAIR-2, Wave 1 unit W1-A).
//
// What a pairing QR / deep link holds, which addresses the app may talk to,
// the six confirmation digits both screens show, the pairing errors in words,
// and the pairing run itself (`startPairing`, implemented in pair_client.dart).
//
// Ported from the Tauri app: PD/src/tablet/paircode.ts (link, typed addresses,
// error texts) and PD/mobile/src-tauri/src/pair.rs + lib.rs (allowed hosts,
// address kinds, digits, limits, the /info + /pair run).

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../computers/data/computer.dart';
import 'pair_client.dart';

/// The port a typed address gets when it has none.
const int defaultPairPort = 7423;

/// At most this many addresses are tried (a QR lists at most 6).
const int maxPairAddrs = 6;

/// A parsed `playdown://pair?c=<code>&a=<ip:port>…&n=<name>` link.
@immutable
class PairLink {
  const PairLink({required this.code, required this.addrs, this.name});

  /// Upper case, as in the link (`K7Q2-9XMF` or `K7Q29XMF`).
  final String code;

  /// In the link's order (Tailscale first, as the QR lists them); 1 to 6.
  final List<String> addrs;

  /// The computer's name from `n` (at most 48 characters); null when absent.
  final String? name;

  @override
  bool operator ==(Object other) =>
      other is PairLink && other.code == code && other.name == name && listEquals(other.addrs, addrs);

  @override
  int get hashCode => Object.hash(code, name, Object.hashAll(addrs));

  @override
  String toString() => 'PairLink($code, $addrs, $name)';
}

final RegExp _linkCode = RegExp(r'^[A-Z0-9]{4}-?[A-Z0-9]{4}$');

/// Null if [raw] is not a pairing link (`playdown://pair?c=…&a=…[&n=…]`).
/// Tailscale first, as the QR lists them; at most 6 addresses.
PairLink? parsePairLink(String raw) {
  final Uri u;
  try {
    u = Uri.parse(raw.trim());
  } on FormatException {
    return null;
  }
  if (u.scheme.toLowerCase() != 'playdown' || u.host.toLowerCase() != 'pair') return null;
  return pairLinkFromQuery(u);
}

/// The pairing data in a URI's query, whatever its scheme and path. For deep
/// links that reach the router as `/?c=…&a=…&n=…` (Flutter's default handling
/// of `playdown://pair?…`). Same rules as [parsePairLink].
PairLink? pairLinkFromQuery(Uri u) {
  final Map<String, List<String>> q;
  try {
    q = u.queryParametersAll;
  } on FormatException {
    return null;
  }
  final code = (q['c']?.first ?? '').trim().toUpperCase();
  if (!_linkCode.hasMatch(code)) return null;
  final addrs = (q['a'] ?? const <String>[])
      .map((a) => a.trim())
      .where((a) => a.isNotEmpty)
      .take(maxPairAddrs)
      .toList();
  if (addrs.isEmpty) return null;
  final n = q['n']?.first;
  return PairLink(code: code, addrs: List.unmodifiable(addrs), name: n == null ? null : _cut(n, 48));
}

/// [s] cut to [max] UTF-16 units, never in the middle of a surrogate pair.
String _cut(String s, int max) {
  if (s.length <= max) return s;
  var end = max;
  final last = s.codeUnitAt(end - 1);
  if (last >= 0xD800 && last <= 0xDBFF) end--;
  return s.substring(0, end);
}

final RegExp _addrSplit = RegExp(r'[\s,;]+');
final RegExp _hasPort = RegExp(r':\d+$');

/// Addresses typed by hand: "100.88.14.7:7423, 192.168.1.20:7423". Split on
/// spaces, commas and semicolons; a missing port means 7423; at most 6.
List<String> parseAddrs(String typed) => typed
    .split(_addrSplit)
    .map((a) => a.trim())
    .where((a) => a.isNotEmpty)
    .map((a) => _hasPort.hasMatch(a) ? a : '$a:$defaultPairPort')
    .take(maxPairAddrs)
    .toList();

final RegExp _nameChars = RegExp(r'^[A-Za-z0-9.\-]*$');
final RegExp _digits = RegExp(r'^\d{1,5}$');

/// Where a connection may go over plain `ws://` / `http://`: this device, a
/// private network, Tailscale. Anything else is refused, so a QR code cannot
/// point the app at a server on the internet. [addr] is `host:port`
/// (`[v6]:port` for IPv6).
bool allowedHost(String addr) {
  final i = addr.lastIndexOf(':');
  if (i < 0 || addr.length > 100) return false;
  final port = addr.substring(i + 1);
  if (!_digits.hasMatch(port) || int.parse(port) > 65535) return false;
  final host = _trimBrackets(addr.substring(0, i));
  if (host == 'localhost' || host.endsWith('.ts.net')) return _nameChars.hasMatch(host);
  final v4 = _parseV4(host);
  if (v4 != null) return _privateV4(v4);
  final v6 = _parseV6(host);
  if (v6 != null) {
    final seg0 = (v6[0] << 8) | v6[1];
    final loopback = v6.sublist(0, 15).every((b) => b == 0) && v6[15] == 1;
    return loopback || (seg0 & 0xfe00) == 0xfc00 || (seg0 & 0xffc0) == 0xfe80;
  }
  return false;
}

/// 'tailscale' for 100.64.0.0/10 and `*.ts.net`, 'https' for an
/// `https://…` URL (a Tailscale Serve address the computer may list), else 'lan'.
String kindOf(String addr) {
  if (addr.toLowerCase().startsWith('https://')) return 'https';
  final i = addr.lastIndexOf(':');
  final host = i < 0 ? addr : addr.substring(0, i);
  if (host.endsWith('.ts.net')) return 'tailscale';
  final v4 = _parseV4(host);
  if (v4 != null && _cgnat(v4)) return 'tailscale';
  return 'lan';
}

/// Six digits both screens show: the first 4 bytes of
/// SHA-256(`"<CODE upper, letters and digits only>:<nonce>"`), big-endian,
/// mod 1 000 000, zero-padded. Must match playdown-remote `confirm_code`.
String confirmDigits(String code, String nonce) {
  final norm = String.fromCharCodes(code.codeUnits.where(_isAsciiAlnum)).toUpperCase();
  final h = sha256.convert(utf8.encode('$norm:$nonce')).bytes;
  final n = ((h[0] << 24) | (h[1] << 16) | (h[2] << 8) | h[3]) % 1000000;
  return n.toString().padLeft(6, '0');
}

/// `123456` → `123 456` (as the Waiting screen shows it); other text unchanged.
String formatDigits(String confirm) =>
    confirm.length == 6 ? '${confirm.substring(0, 3)} ${confirm.substring(3)}' : confirm;

/// The chip label for an address kind: 'Tailscale' (also for a Tailscale
/// Serve `https` address) or 'Wi‑Fi'.
String pairKindLabel(String kind) => pairKindEncrypted(kind) ? 'Tailscale' : 'Wi\u2011Fi';

/// Whether a link of this kind is encrypted (Tailscale and https are).
bool pairKindEncrypted(String kind) => kind == 'tailscale' || kind == 'https';

/// The Waiting screen chip: "Tailscale — encrypted" or "Wi‑Fi — not encrypted"
/// (show the "not encrypted" one in the warn style).
String pairKindChip(String kind) =>
    '${pairKindLabel(kind)}${pairKindEncrypted(kind) ? ' — encrypted' : ' — not encrypted'}';

bool _isAsciiAlnum(int c) => (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122);

String _trimBrackets(String s) {
  var a = 0, b = s.length;
  while (a < b && (s[a] == '[' || s[a] == ']')) {
    a++;
  }
  while (b > a && (s[b - 1] == '[' || s[b - 1] == ']')) {
    b--;
  }
  return s.substring(a, b);
}

final RegExp _v4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$');

/// Strict dotted quad (no leading zeros, like Rust's `Ipv4Addr`), else null.
List<int>? _parseV4(String s) {
  final m = _v4.firstMatch(s);
  if (m == null) return null;
  final out = <int>[];
  for (var g = 1; g <= 4; g++) {
    final t = m.group(g)!;
    if (t.length > 1 && t.startsWith('0')) return null;
    final v = int.parse(t);
    if (v > 255) return null;
    out.add(v);
  }
  return out;
}

/// 16 bytes of an IPv6 literal (no zone id), else null.
List<int>? _parseV6(String s) {
  if (!s.contains(':') || s.contains('%')) return null;
  try {
    return Uri.parseIPv6Address(s);
  } on FormatException {
    return null;
  }
}

bool _cgnat(List<int> o) => o[0] == 100 && o[1] >= 64 && o[1] < 128;

bool _privateV4(List<int> o) =>
    o[0] == 127 || // loopback
    o[0] == 10 ||
    (o[0] == 172 && o[1] >= 16 && o[1] < 32) ||
    (o[0] == 192 && o[1] == 168) ||
    (o[0] == 169 && o[1] == 254) || // link-local
    _cgnat(o); // Tailscale

sealed class PairProgress {
  const PairProgress();
}

/// Trying `GET /info` on these addresses, in order.
class PairReaching extends PairProgress {
  const PairReaching(this.addrs);

  final List<String> addrs;

  @override
  String toString() => 'PairReaching($addrs)';
}

/// `/pair` sent; waiting for a person to approve on the computer.
class PairWaiting extends PairProgress {
  const PairWaiting({required this.confirm, required this.addr, required this.kind, required this.computerName});

  /// Six digits, e.g. '129724'.
  final String confirm;
  final String addr;
  final String kind;
  final String computerName;

  @override
  String toString() => 'PairWaiting($confirm, $addr, $kind, $computerName)';
}

@immutable
class PairResult {
  const PairResult({
    required this.token,
    required this.access,
    required this.deviceId,
    required this.computerName,
    required this.addr,
    required this.kind,
    required this.addrs,
    this.version,
    this.proto,
  });

  /// The device token. Shown once by the computer: store it sealed, never log it.
  final String token;

  /// 'full' | 'view'.
  final String access;
  final String deviceId;
  final String computerName;

  /// The address that answered.
  final String addr;
  final String kind;

  /// Every address to keep, in the order to try: the ones pairing was given
  /// (QR / typed order), then any extra current address the computer listed in
  /// `/info` (`addrs`, companion change S-C2, when present).
  final List<SavedAddr> addrs;

  /// Companion version and protocol from `/info` (null if it did not say).
  final String? version;
  final int? proto;

  /// What the phone keeps for this computer (the token goes to the store
  /// separately: `store.add(result.toSaved(), result.token)`).
  SavedComputer toSaved({DateTime? added}) => SavedComputer(
    id: deviceId,
    name: computerName,
    addrs: addrs,
    access: access,
    added: added ?? DateTime.now(),
    lastAddr: addr,
    version: version,
    proto: proto,
  );

  @override
  String toString() => 'PairResult($computerName, $access, $deviceId, $addr)'; // never the token
}

/// A pairing failure. [code] is a short error code (from the app or the
/// companion); [text] is what the "Couldn't pair" screen shows.
class PairError implements Exception {
  const PairError(this.code, {this.tried = const []});

  /// App side: an address is not allowed ([allowedHost]) or there are 0 / > 6.
  static const badAddress = 'bad_address';

  /// App side: no address answered `GET /info`; [tried] lists them.
  static const unreachable = 'unreachable';

  /// The computer speaks an older protocol (`proto` < 2).
  static const updatePlaydown = 'update_playdown';

  /// Wrong code, or no pairing window open on the computer.
  static const invalidOrExpired = 'invalid_or_expired';

  /// Companion: another device is being paired (429).
  static const busy = 'busy';

  /// Companion: 12 devices already (409).
  static const full = 'full';

  /// Companion: a person pressed Decline (403).
  static const declined = 'declined';

  /// Nobody approved within 120 s (companion 408, or the app's 135 s wait).
  static const timeout = 'timeout';

  /// Companion: the pairing window was closed on the computer (409).
  static const cancelled = 'cancelled';

  /// The connection broke while waiting for approval.
  static const cancelledOrLost = 'cancelled_or_lost';

  /// Code or device name too long (app side), or the companion refused the body (400).
  static const badRequest = 'bad_request';

  /// The answer made no sense (no token, not JSON, …).
  static const failed = 'failed';

  /// The person pressed Cancel / Back in the app.
  static const userCancelled = 'user_cancelled';

  final String code;

  /// Addresses tried before giving up.
  final List<String> tried;

  /// The text shown under "Couldn't pair" (PD/src/tablet/paircode.ts).
  String get text => switch (code) {
    badAddress =>
      "That address isn't allowed. Playdown only connects over your own network, Tailscale, or this device.",
    unreachable =>
      "Couldn't reach the computer${tried.isEmpty ? '' : ' (tried ${tried.join(', ')})'}. Check that Playdown is running with Remote access on, and that both devices are on the same Wi\u2011Fi or on Tailscale.",
    updatePlaydown => 'This app is newer than Playdown on the computer. Update Playdown there, then try again.',
    invalidOrExpired =>
      'That code is wrong, or pairing is not open. On the computer open Settings ▸ Devices ▸ Pair a device… and scan again.',
    busy => 'Another device is being paired right now. Try again in a moment.',
    full => 'This computer has 12 paired devices already. Remove one in Settings ▸ Devices, then try again.',
    declined => 'The request was declined on the computer.',
    timeout => 'Nobody approved it in time. Start again from the computer.',
    cancelled => 'Pairing was cancelled on the computer.',
    cancelledOrLost => 'Lost contact with the computer while waiting for approval.',
    userCancelled => 'Cancelled.',
    _ => 'Pairing failed ($code).',
  };

  @override
  bool operator ==(Object other) => other is PairError && other.code == code && listEquals(other.tried, tried);

  @override
  int get hashCode => Object.hash(code, Object.hashAll(tried));

  @override
  String toString() => 'PairError($code)';
}

abstract class PairSession {
  /// [PairReaching] then [PairWaiting]. A listener that subscribes late gets
  /// the latest stage first. Closes when [result] completes.
  Stream<PairProgress> get progress;

  /// Completes with the result, or fails with a [PairError]
  /// (`PairError.userCancelled` after [cancel]).
  Future<PairResult> get result;

  /// Stops at once: closes the connection, so the computer's dialog goes away
  /// (the companion logs the request as `left`). No-op once finished.
  void cancel();
}

/// Starts pairing: checks the inputs, tries `GET /info` on [addrs] in order,
/// then `POST /pair` on the first that answered and waits (up to 135 s) for a
/// person to approve on the computer. [code] as typed or scanned (dash, space
/// and case do not matter); [platform] e.g. "Android 14".
PairSession startPairing({
  required List<String> addrs,
  required String code,
  required String deviceName,
  required String platform,
}) => const PairClient().start(addrs: addrs, code: code, deviceName: deviceName, platform: platform);

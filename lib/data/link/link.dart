// The connection from the phone to one computer's playdown-remote: one
// WebSocket per computer (a port of the Tauri app's src/remote/link.svelte.ts
// and mobile/src-tauri/src/link.rs).
//
// Health rules as the phone page: ping every 15 s, drop a link silent for
// 40 s, back off 1 -> 10 s (with jitter), check again the moment the app is
// back in front. A big message (photos, files) goes up in parts when the
// companion takes them (proto 11): each is answered, so a slow upload is not
// taken for a dead link, and small messages go in between. In the background no pings are sent and the socket is closed
// after a grace period (it would only keep the radio awake); it opens again
// on resume. A computer the user keeps connected stays open in the background,
// asked much less often so the radio can sleep ([PdLink.quietEvery])
// (`LinkHub.paused(keep:)`; which ones is decided by the background policy,
// lib/features/background). A socket that finishes opening after the grace
// period ran out is closed at once.
//
// A paired computer has several addresses (Tailscale, Wi-Fi, an https name).
// The address that answered last is tried first, then the rest in the stored
// order; one that has not answered within [PdLink.nextAddrAfter] is not waited
// for: the next is tried beside it, and the first to answer is used. A 401 from any of them means the computer
// removed this device: the link stops and never retries.

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show InternetAddress, InternetAddressType;
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../json_worker.dart';
import '../sync/chat_sync.dart';
import '../sync/clock.dart';
import '../sync/models.dart';
import 'io_socket.dart';
import 'nodes.dart';

export 'nodes.dart' show GroupNode;

enum LinkState { idle, connecting, up, down, refused }

/// The companion's port when an address does not say.
const defaultLinkPort = 7423;

/// Whether the phone may connect to [addr] over plain `ws://` / `http://`:
/// this device, a private network, Tailscale (port of `allowed_host`,
/// `mobile/src-tauri/src/pair.rs`). Anything else is refused, so a QR code or
/// a computer's address list cannot point the app at a server on the internet.
/// An `https://<name>.ts.net` address (Tailscale Serve) is allowed too.
bool isAllowedLinkHost(String addr) {
  if (addr.length > 100) return false;
  final url = _urlForm(addr);
  if (url != null) return (url.isScheme('https') || url.isScheme('wss')) && _tsName(url.host);
  final i = addr.lastIndexOf(':');
  if (i < 0) return false;
  if (!RegExp(r'^\d{1,5}$').hasMatch(addr.substring(i + 1)) || int.parse(addr.substring(i + 1)) > 65535) return false;
  final host = _stripBrackets(addr.substring(0, i));
  if (host == 'localhost' || host.endsWith('.ts.net')) return RegExp(r'^[A-Za-z0-9.-]+$').hasMatch(host);
  final ip = InternetAddress.tryParse(host);
  if (ip == null) return false;
  final b = ip.rawAddress;
  if (ip.type == InternetAddressType.IPv4) {
    return b[0] == 127 ||
        b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
        (b[0] == 192 && b[1] == 168) ||
        (b[0] == 169 && b[1] == 254) ||
        (b[0] == 100 && b[1] >= 64 && b[1] < 128);
  }
  final loopback = b.sublist(0, 15).every((x) => x == 0) && b[15] == 1;
  return loopback || (b[0] & 0xfe) == 0xfc || (b[0] == 0xfe && (b[1] & 0xc0) == 0x80);
}

/// 'tailscale' for 100.64.0.0/10 and `.ts.net`, 'https' for an `https://`
/// address (Tailscale Serve), else 'lan' (port of `kind_of`, pair.rs).
String linkAddrKind(String addr) {
  final url = _urlForm(addr);
  if (url != null) return url.isScheme('https') || url.isScheme('wss') ? 'https' : (_tsName(url.host) ? 'tailscale' : 'lan');
  final i = addr.lastIndexOf(':');
  final host = i > 0 ? addr.substring(0, i) : addr;
  if (host.endsWith('.ts.net')) return 'tailscale';
  final ip = InternetAddress.tryParse(host);
  if (ip != null && ip.type == InternetAddressType.IPv4) {
    final b = ip.rawAddress;
    if (b[0] == 100 && b[1] >= 64 && b[1] < 128) return 'tailscale';
  }
  return 'lan';
}

/// `hello.view_only` as the stored access: 'view' | 'full', or null when an
/// older companion does not say (keep what is stored). Port of
/// `access_from_hello` (`mobile/src-tauri/src/store.rs`).
String? accessFromHello(Json hello) => switch (hello['view_only']) {
  true => 'view',
  false => 'full',
  _ => null,
};

Uri? _urlForm(String addr) {
  final a = addr.trim();
  if (!RegExp(r'^(https?|wss?)://', caseSensitive: false).hasMatch(a)) return null;
  final u = Uri.tryParse(a);
  return u == null || u.host.isEmpty ? null : u;
}

bool _tsName(String host) => host.endsWith('.ts.net') && RegExp(r'^[A-Za-z0-9.-]+$').hasMatch(host);

String _stripBrackets(String h) => h.replaceAll(RegExp(r'^\[+|\]+$'), '');

/// One address of a computer: `host:port` (`100.88.14.7:7423`,
/// `[fd7a::1]:7423`, `mac.tail1234.ts.net:7423`) or an `https://` URL.
@immutable
class LinkAddr {
  const LinkAddr({required this.addr, this._kind});

  /// As stored / scanned.
  final String addr;
  final String? _kind;

  /// 'tailscale' | 'lan' | 'https' (as stored, else read from the address).
  String get kind => _kind ?? linkAddrKind(addr);

  /// Over TLS (`wss://`): an `https://` address or one stored as 'https'.
  bool get secure {
    final u = _urlForm(addr);
    if (u != null) return u.isScheme('https') || u.isScheme('wss');
    return _kind == 'https';
  }

  /// What goes to it cannot be read on the way: TLS, or Tailscale's own
  /// tunnel. Anything else (Wi-Fi) shows the device key to the network.
  bool get encrypted => secure || kind == 'tailscale';

  String get host {
    final u = _urlForm(addr);
    if (u != null) return u.host;
    final i = _portColon(addr);
    return _stripBrackets(i < 0 ? addr.trim() : addr.trim().substring(0, i));
  }

  /// The port, or null when the address gives none (the scheme's default for
  /// an `https://` address, 7423 otherwise; see [portOrDefault]).
  int? get port {
    final u = _urlForm(addr);
    if (u != null) return u.hasPort ? u.port : null;
    final i = _portColon(addr);
    return i < 0 ? null : int.tryParse(addr.trim().substring(i + 1));
  }

  int get portOrDefault => port ?? (secure ? 443 : defaultLinkPort);

  /// Where the `:port` starts, or -1 (a bare IPv6 address has no port).
  static int _portColon(String addr) {
    final a = addr.trim();
    final i = a.lastIndexOf(':');
    if (i <= 0 || int.tryParse(a.substring(i + 1)) == null) return -1;
    final h = a.substring(0, i);
    if (h.contains(':') && !(h.startsWith('[') && h.endsWith(']'))) return -1;
    return i;
  }

  Uri _uri(String plain, String tls, String path, Map<String, String> query) => Uri(
    scheme: secure ? tls : plain,
    host: host,
    port: port ?? (secure ? null : defaultLinkPort),
    path: path,
    queryParameters: query,
  );

  @override
  bool operator ==(Object other) => other is LinkAddr && other.addr == addr && other.kind == kind;

  @override
  int get hashCode => Object.hash(addr, kind);

  @override
  String toString() => '$addr ($kind)';
}

/// Where to connect: a computer's addresses and either the per-run token of
/// a link / QR (`?token=`) or a paired app's key (`?dt=`).
///
/// The short form `LinkTarget(host:, port:, token:, paired:)` is one address
/// (the /dev screen and the live tests use it).
@immutable
class LinkTarget {
  const LinkTarget({
    this._addrs = const [],
    String? deviceToken,
    String? token,
    this.preferred,
    this._host,
    this._port = defaultLinkPort,
    bool paired = false,
    this.via,
    this.node,
  }) : token = deviceToken ?? token ?? '',
       paired = paired || deviceToken != null;

  /// `host:port` as typed or scanned (`100.88.14.7:7423`; no port = 7423).
  factory LinkTarget.parse(String addr, String token, {bool paired = false}) {
    final a = LinkAddr(addr: addr.trim());
    final key = token.trim();
    return LinkTarget(
      addrs: [LinkAddr(addr: _hostPort(a.host, a.port ?? defaultLinkPort))],
      deviceToken: paired ? key : null,
      token: paired ? null : key,
    );
  }

  final List<LinkAddr> _addrs;
  final String? _host;
  final int _port;

  /// The key sent: the device token of a paired app, else the per-run token.
  final String token;

  /// [token] is a paired app's device token (`?dt=`, and a 401 means removed).
  final bool paired;

  /// The address that answered last time (`SavedComputer.lastAddr`): tried first.
  final String? preferred;

  /// A Member of a group: the ID it has there, and the computer (its Master)
  /// whose addresses and key these are and whose link it is reached on.
  final String? via;
  final String? node;

  /// [node] of the group of this computer, which is saved as [master].
  LinkTarget member(String master, String node) =>
      LinkTarget(addrs: addrs, deviceToken: token, preferred: preferred, via: master, node: node);

  String? get deviceToken => paired ? token : null;

  /// Every address, in the stored order.
  List<LinkAddr> get addrs => _host == null ? _addrs : [LinkAddr(addr: _hostPort(_host, _port)), ..._addrs];

  LinkAddr? get _first {
    final all = addrs;
    return all.isEmpty ? null : all.first;
  }

  /// Host, port and `host:port` of the first address.
  String get host => _first?.host ?? '';
  int get port => _first?.portOrDefault ?? defaultLinkPort;
  String get addr => _first?.addr ?? '';

  Map<String, String> get _key => {paired ? 'dt' : 'token': token};

  /// `engine=1`: an engine then says what it can do, its group too; an older
  /// companion does not look at it.
  Uri wsUriFor(LinkAddr a) => a._uri('ws', 'wss', '/ws', {..._key, if (paired) 'engine': '1'});

  /// A connection to [to] (`host:port`) made from the computer, for the
  /// browser (proto 7, `GET /tunnel`; a paired app only).
  Uri tunnelUriFor(LinkAddr a, String to, {bool plain = false}) =>
      a._uri('ws', 'wss', '/tunnel', {'dt': token, 'to': to, if (plain) 'plain': '1'});

  /// The file [path] of the computer as it is (proto 8, `GET /file`; a paired
  /// app only).
  Uri fileUriFor(LinkAddr a, String path) => a._uri('http', 'https', '/file', {'dt': token, 'path': path, 'node': ?node});

  /// Every file of the folder [root] with its version (proto 9, `GET /files`;
  /// a paired app only).
  Uri filesUriFor(LinkAddr a, String root) => a._uri('http', 'https', '/files', {'dt': token, 'root': root, 'node': ?node});

  /// 204 for a paired app, 401 for one that was removed.
  Uri authUriFor(LinkAddr a) => a._uri('http', 'https', '/auth', {'dt': token});

  Uri get wsUri => wsUriFor(_first ?? const LinkAddr(addr: ''));
  Uri get authUri => authUriFor(_first ?? const LinkAddr(addr: ''));

  /// The same computer and key (only the addresses or the preferred one differ).
  bool sameKey(LinkTarget o) => o.token == token && o.paired == paired && o.via == via && o.node == node;

  LinkTarget withAddrs(List<LinkAddr> addrs, {String? preferred}) =>
      LinkTarget(
        addrs: addrs,
        deviceToken: deviceToken,
        token: paired ? null : token,
        preferred: preferred ?? this.preferred,
        via: via,
        node: node,
      );

  @override
  bool operator ==(Object other) =>
      other is LinkTarget &&
      other.token == token &&
      other.paired == paired &&
      other.preferred == preferred &&
      other.via == via &&
      other.node == node &&
      listEquals(other.addrs, addrs);

  @override
  int get hashCode => Object.hash(token, paired, preferred, via, node, Object.hashAll(addrs));
}

String _hostPort(String host, int port) => host.contains(':') ? '[$host]:$port' : '$host:$port';

/// One open Playdown window on the computer (a project).
@immutable
class Workspace {
  const Workspace({
    required this.ws,
    required this.root,
    required this.name,
    required this.open,
    required this.sessions,
    required this.blocked,
    this.branch,
  });

  factory Workspace.fromJson(Json j) => Workspace(
    ws: '${j['ws'] ?? ''}',
    root: '${j['root'] ?? ''}',
    name: '${j['name'] ?? ''}',
    open: j['open'] == true,
    sessions: j['sessions'] is int ? j['sessions'] as int : 0,
    blocked: j['blocked'] is int ? j['blocked'] as int : 0,
    branch: j['branch'] is String && (j['branch'] as String).isNotEmpty ? j['branch'] as String : null,
  );

  final String ws;
  final String root;
  final String name;
  final bool open;
  final int sessions;
  final int blocked;

  /// Git branch of [root] (S-D2); null outside a repository or on an older desktop.
  final String? branch;
}

const _keep = Object();

/// What a screen shows about a link.
@immutable
class LinkStatus {
  const LinkStatus({
    this.state = LinkState.idle,
    this.proto = 0,
    this.viewOnly = false,
    this.version = '',
    this.addr = '',
    this.kind,
    this.tailscale,
    this.device,
    this.lastOnline,
    this.error = '',
    this.sessions = const [],
    this.workspaces = const [],
    this.hello,
  });

  final LinkState state;

  /// Companion protocol from `hello` (0 until it says; 3 = chat sync v2).
  final int proto;

  /// This device may only look (from `hello`).
  final bool viewOnly;

  /// Companion version from `hello` ('' until it says).
  final String version;

  /// The address that answered (while connecting: the one tried first).
  final String addr;

  /// Kind of [addr]: 'tailscale' | 'lan' | 'https' (null until connected).
  final String? kind;

  /// The computer's Tailscale IP from `hello` (where "localhost" links can be
  /// reached), null when it has none.
  final String? tailscale;

  /// The name this device is paired under, from `hello` (null on a per-run link).
  final String? device;

  /// When the computer was last heard: the connect time while up, the last
  /// frame once it dropped. Null until the first connect of this run (the
  /// store keeps the value across runs).
  final DateTime? lastOnline;

  /// Why the last attempt failed (`revoked` when the computer removed this device).
  final String error;

  /// The newest `sessions` list: `{id, label, title?, custom?, status, kind?, ws}`.
  final List<Json> sessions;
  final List<Workspace> workspaces;

  /// The `hello` of the open connection (null while not connected), so a
  /// listener that starts late still learns `home` / `playdown` (S-C4, S-C7).
  final Json? hello;

  bool get online => state == LinkState.up;

  /// Not reached: an attempt failed since the link was last up (it goes on
  /// trying). Not yet so in the first moments after a drop or a start.
  bool get offline => !online && state != LinkState.refused && error.isNotEmpty;

  /// The computer no longer lists this device (401): never retried.
  bool get removed => state == LinkState.refused && error == 'revoked';

  /// Connected, and the companion says Playdown is not running (S-C4).
  bool get playdownClosed => online && hello?['playdown'] == false;

  /// Tailscale (or its https name): encrypted. Wi-Fi is not.
  bool get encrypted => kind == 'tailscale' || kind == 'https';

  LinkStatus copyWith({
    LinkState? state,
    int? proto,
    bool? viewOnly,
    String? version,
    String? addr,
    Object? kind = _keep,
    Object? tailscale = _keep,
    Object? device = _keep,
    Object? lastOnline = _keep,
    String? error,
    List<Json>? sessions,
    List<Workspace>? workspaces,
    Object? hello = _keep,
  }) => LinkStatus(
    state: state ?? this.state,
    proto: proto ?? this.proto,
    viewOnly: viewOnly ?? this.viewOnly,
    version: version ?? this.version,
    addr: addr ?? this.addr,
    kind: identical(kind, _keep) ? this.kind : kind as String?,
    tailscale: identical(tailscale, _keep) ? this.tailscale : tailscale as String?,
    device: identical(device, _keep) ? this.device : device as String?,
    lastOnline: identical(lastOnline, _keep) ? this.lastOnline : lastOnline as DateTime?,
    error: error ?? this.error,
    sessions: sessions ?? this.sessions,
    workspaces: workspaces ?? this.workspaces,
    hello: identical(hello, _keep) ? this.hello : hello as Json?,
  );
}

/// What happened to a link that the store keeps (access, last online, the
/// address that answered, removed). [LinkHub.notices] has every computer's.
@immutable
sealed class LinkNotice {
  const LinkNotice(this.computer);

  /// The computer id the link was made for ([LinkHub.link]); '' for a bare [PdLink].
  final String computer;
}

/// The computer said hello: write back access (`hello.view_only`), version
/// and protocol; with S-C2 also its current addresses.
final class LinkHello extends LinkNotice {
  const LinkHello(super.computer, this.hello);

  final Json hello;

  /// 'view' | 'full', or null when the companion does not say.
  String? get access => accessFromHello(hello);
  /// The ID of its engine, the same in every group; null without an engine.
  String? get node => switch (hello['engine']) {
    {'node': final String n} => n,
    _ => null,
  };
  String? get version => hello['version'] is String ? hello['version'] as String : null;
  int? get proto => hello['proto'] is int ? hello['proto'] as int : null;
  String? get tailscale => hello['tailscale'] is String ? hello['tailscale'] as String : null;
  String? get device => hello['device'] is String ? hello['device'] as String : null;

  /// The computer's current addresses (`hello.addrs`, S-C2), only the allowed
  /// ones; null when the companion does not send them.
  List<LinkAddr>? get addrs {
    final v = hello['addrs'];
    if (v is! List) return null;
    return [
      for (final a in v)
        if (a is Map && a['addr'] is String && isAllowedLinkHost(a['addr'] as String))
          LinkAddr(addr: a['addr'] as String, kind: a['kind'] is String ? a['kind'] as String : null),
    ];
  }
}

/// The computers of the group this computer is the Master of (itself is one of
/// them; only itself: no group).
final class LinkGroup extends LinkNotice {
  const LinkGroup(super.computer, this.nodes);

  final List<GroupNode> nodes;
}

/// The link came up at [at] through [addr] ([kind]).
final class LinkOnline extends LinkNotice {
  const LinkOnline(super.computer, {required this.at, required this.addr, required this.kind});

  final DateTime at;
  final String addr;
  final String kind;
}

/// The link went down; the computer was last heard at [lastOnline].
final class LinkOffline extends LinkNotice {
  const LinkOffline(super.computer, {required this.lastOnline});

  final DateTime lastOnline;
}

/// The computer removed this device (401). The link stops for good.
final class LinkRemoved extends LinkNotice {
  const LinkRemoved(super.computer);
}

/// An open socket to a companion.
abstract interface class LinkSocket {
  void send(String text);
  void close();
}

/// Opens a socket to one address of [target] within [timeout]; [onText]
/// fires per text frame, [onClosed] once when it ends. Throws [LinkRevoked]
/// when the computer answered 401 to a paired app, else [LinkError].
typedef SocketOpener =
    Future<LinkSocket> Function(
      LinkTarget target,
      LinkAddr addr, {
      required Duration timeout,
      required void Function(String text) onText,
      required void Function() onClosed,
    });

/// The computer said this device is no longer paired: never retry.
class LinkRevoked implements Exception {
  const LinkRevoked();

  @override
  String toString() => 'revoked';
}

class LinkError implements Exception {
  const LinkError(this.message);

  final String message;

  @override
  String toString() => message;
}

class PdLink implements ChatLink {
  PdLink({
    this.id = '',
    SocketOpener? opener,
    this.group = false,
    this.clock = const SyncClock(),
    Random? random,
    this.pingEvery = const Duration(seconds: 15),
    this.silentLimit = const Duration(seconds: 40),
    this.backgroundGrace = const Duration(seconds: 30),
    this.connectTimeout = const Duration(seconds: 4),
  }) : _opener = opener ?? openIoSocket,
       _random = random ?? Random();

  /// Off screen but kept connected: asked this seldom. A companion before
  /// proto 11 lets go of who is silent for 45 s.
  static const quietEvery = Duration(seconds: 120);
  static const quietEveryOld = Duration(seconds: 30);

  /// A message longer than this goes in parts of this size, [partsOut] of
  /// them on their way at a time.
  static const partSize = 64 * 1024;
  static const partsOut = 4;

  static const backoffMin = Duration(seconds: 1);
  static const backoffMax = Duration(seconds: 10);

  /// Off screen a computer that is off or asleep is tried this seldom: every
  /// try keeps the phone's radio on for seconds. Back in front it is tried
  /// at once.
  static const quietBackoffMax = Duration(seconds: 60);

  /// An address that is silent this long gets company: the next one is tried
  /// too. (One that is gone, like the Wi-Fi address while away from home,
  /// takes the whole [connectTimeout] to fail.)
  static const nextAddrAfter = Duration(milliseconds: 600);

  /// Back in front: the socket must answer a ping within this.
  static const resumePongWait = Duration(seconds: 3);

  /// ... or within this much more while a request is in flight.
  static const busyPongWait = Duration(seconds: 10);

  /// The computer id (carried by [notices]).
  final String id;

  /// Ask the computer for its group ([LinkGroup]); [nodes] are its Members.
  final bool group;
  late final Nodes nodes = Nodes((text) => _sock?.send(text));
  final SyncClock clock;
  final Duration pingEvery;
  final Duration silentLimit;
  final Duration backgroundGrace;

  /// Per address (Tauri `link.rs`: 4 s each).
  final Duration connectTimeout;
  final SocketOpener _opener;
  final Random _random;

  LinkStatus _status = const LinkStatus();
  final _statusCtl = StreamController<LinkStatus>.broadcast();
  final _noticeCtl = StreamController<LinkNotice>.broadcast();
  LinkTarget? _target;
  LinkSocket? _sock;
  LinkAddr? _good; // the address that answered last in this run
  int _gen = 0; // bumped for every new socket: a late frame from an old one is ignored
  DateTime _lastRx = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _backoff = backoffMin;
  Timer? _reconnect, _ping, _pong, _grace;
  final Map<String, Set<void Function(Json)>> _handlers = {};
  final Map<int, _Rpc> _rpcs = {};
  int _rid = 0;
  bool _wanted = false;
  bool _background = false;
  bool _disposed = false;
  bool _quiet = false; // kept connected, off screen

  /// Kept connected off screen, and awake just now for its own work: the
  /// moment for small jobs that must not wake the device themselves.
  void Function()? onAwake;
  final List<_Upload> _uploads = [];
  int _uploadId = 0;
  // An old companion answers nothing while a big message goes up.
  DateTime _upUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _quick = false; // the computer said bye: reconnect at once

  // Texts behind a big one that is being decoded off the UI thread: handled
  // after it, in the order they came.
  final ListQueue<String> _inbox = ListQueue();
  String? _decoding;
  int _drainId = 0;

  /// The chats this device asked for on this connection (`ui_attach` until
  /// `ui_detach`): only their updates are read, see [_unasked].
  final Set<String> _chats = {};

  LinkStatus get status => _status;
  Stream<LinkStatus> get statusChanges => _statusCtl.stream;

  /// Hello / online / offline / removed, for the store.
  Stream<LinkNotice> get notices => _noticeCtl.stream;

  /// Every `hello` the computer sends (one per connect).
  Stream<Json> get hellos => events('hello');

  LinkTarget? get target => _target;

  /// In the background (no pings; closed after the grace period).
  bool get background => _background;

  @override
  bool get online => _status.state == LinkState.up;

  @override
  bool get offline => _status.offline;
  @override
  int get proto => _status.proto;
  @override
  bool get viewOnly => _status.viewOnly;

  /// Connect (or switch) to [t] and keep the link up until [disconnect].
  void connect(LinkTarget t) {
    disconnect();
    _target = t;
    _good = null;
    _wanted = true;
    _backoff = backoffMin;
    final order = _order(t);
    _set(_status.copyWith(addr: order.isEmpty ? t.addr : order.first.addr, kind: null, error: ''));
    unawaited(_open());
  }

  /// New addresses (or preferred address) for the same computer and key: kept
  /// for the next connect. The open socket stays while its address is still
  /// listed; else (Wi-Fi was turned off for it) the link moves at once, as
  /// downloads and the browser send the key to the address the link is up on.
  void retarget(LinkTarget t) {
    final old = _target;
    if (old == null || !old.sameKey(t)) return connect(t);
    _target = t;
    final good = _good;
    bool listed(String addr) => t.addrs.any((a) => a.addr == addr);
    if (good != null && !listed(good.addr)) _good = null;
    if (!_wanted || _disposed) return;
    final up = _sock != null;
    final moved = up
        ? good != null && _good == null
        : _status.state == LinkState.connecting && old.addrs.any((a) => !listed(a.addr));
    if (moved) {
      _drop(LinkState.down);
      if (up) _emit({'ev': 'close'});
      _backoff = backoffMin;
      unawaited(_open());
    } else if (t.addrs.any((a) => !old.addrs.any((o) => o.addr == a.addr))) {
      retryNow(); // another way to reach it: no waiting for the backoff
    }
  }

  void disconnect() {
    _wanted = false;
    final was = _sock != null;
    _drop(LinkState.idle);
    // Chats on this link learn it is gone (their messages wait again).
    if (was) _emit({'ev': 'close'});
  }

  /// Try again now (the Retry button): no waiting for the backoff. Nothing to
  /// do while connected or connecting, or after the computer removed this device.
  void retryNow() {
    if (!_wanted || _disposed) return;
    final st = _status.state;
    if (st == LinkState.up || st == LinkState.connecting || st == LinkState.refused) return;
    _clearReconnect();
    _backoff = backoffMin;
    unawaited(_open());
  }

  @override
  void Function() on(String ev, void Function(Json ev) fn) {
    final set = _handlers.putIfAbsent(ev, () => <void Function(Json)>{});
    set.add(fn);
    return () => set.remove(fn);
  }

  /// Every event named [ev], as a stream.
  Stream<Json> events(String ev) {
    late void Function() off;
    late StreamController<Json> c;
    c = StreamController<Json>.broadcast(
      onListen: () => off = on(ev, c.add),
      onCancel: () => off(),
    );
    return c.stream;
  }

  @override
  bool send(Json obj) {
    final s = _sock;
    if (s == null || !online) return false;
    if (obj case {'op': final String op, 'id': final String id}) {
      if (op == 'ui_attach') _chats.add(id);
      if (op == 'ui_detach') _chats.remove(id);
    }
    final text = jsonEncode(obj);
    final chat = obj['op'] == 'ui_send' && obj['id'] is String ? obj['id'] as String : null;
    if (proto >= 11 && (text.length > partSize || (chat != null && _uploads.any((u) => u.chat == chat)))) {
      // Behind a message of the same chat that still goes up, also a small one.
      final n = (text.length / partSize).ceil();
      _uploads.add(_Upload('${++_uploadId}', text, n, chat, obj['cid'] is String ? obj['cid'] as String : null));
      _pump();
      return true;
    }
    s.send(text);
    if (text.length > partSize) {
      final now = clock.now();
      _upUntil = (_upUntil.isAfter(now) ? _upUntil : now).add(uploadTime(text.length));
    }
    return true;
  }

  /// Sends the next parts, the oldest message first.
  void _pump() {
    final s = _sock;
    if (s == null) return;
    var out = _uploads.fold<int>(0, (n, u) => n + u.next - u.acked);
    for (final u in _uploads) {
      while (u.next < u.of && out < partsOut) {
        final from = u.next * partSize, to = min(from + partSize, u.text.length);
        s.send(jsonEncode({'op': 'part', 'k': u.key, 'i': u.next, 'n': u.of, 'd': u.text.substring(from, to)}));
        u.next++;
        out++;
      }
    }
  }

  void _onPart(Json ev) {
    final i = _uploads.indexWhere((u) => u.key == ev['k']);
    if (i < 0) return;
    final u = _uploads[i];
    if (ev['ok'] == false) {
      _uploads.removeAt(i);
      _emit({'ev': 'upload', 'id': u.chat, 'cid': u.cid, 'ok': false});
    } else {
      u.acked = min(u.acked + 1, u.next);
      if (u.acked >= u.of) _uploads.removeAt(i);
      _emit({'ev': 'upload', 'id': u.chat, 'cid': u.cid, 'done': u.acked, 'of': u.of});
    }
    _pump();
  }

  /// Runs an allowlisted Playdown command on the computer (`rpc` op).
  Future<T> rpc<T>(String cmd, [Json args = const {}, Duration timeout = const Duration(seconds: 30)]) {
    final c = Completer<T>();
    final rid = ++_rid;
    final timer = clock.timer(timeout, () {
      if (_rpcs.remove(rid) != null) c.completeError(LinkError('$cmd: the computer did not answer'));
    });
    _rpcs[rid] = _Rpc((v) {
      try {
        c.complete(v as T);
      } catch (e) {
        c.completeError(e);
      }
    }, c.completeError, timer);
    if (!send({'op': 'rpc', 'rid': rid, 'cmd': cmd, 'args': args})) {
      timer.cancel();
      _rpcs.remove(rid);
      c.completeError(const LinkError('not connected to the computer'));
    }
    return c.future;
  }

  /// Kept connected while off screen ([on]), or in front again: how often the
  /// computer is asked whether it is there.
  void quiet(bool on) {
    if (_quiet == on) return;
    _quiet = on;
    if (_ping == null) return;
    _startHeartbeat();
    if (online) _sock?.send(_pingText);
  }

  Duration get _every => !_quiet ? pingEvery : (proto >= 11 ? quietEvery : quietEveryOld);

  /// From proto 12 on it also says that the app is off screen: session lists
  /// then come only when one makes or ends an alert, the rest once it is back.
  String get _pingText => proto >= 11
      ? '{"op":"ping","every":${_every.inSeconds}${_quiet && proto >= 12 ? ',"quiet":true' : ''}}'
      : '{"op":"ping"}';

  /// The app went to the background: no pings, and the socket closes after
  /// [backgroundGrace] unless the app is back first.
  void paused() {
    if (_background) return;
    _background = true;
    _stopHeartbeat();
    _grace?.cancel();
    _grace = clock.timer(backgroundGrace, () {
      _grace = null;
      if (!_background) return;
      _clearReconnect();
      if (_sock != null) {
        _drop(LinkState.down);
        _emit({'ev': 'close'});
      }
    });
  }

  /// The app is in front again: reopen, or check the socket is still alive.
  void resumed() {
    final was = _background;
    _background = false;
    _grace?.cancel();
    _grace = null;
    if (was && _status.state == LinkState.up) _startHeartbeat();
    _healthCheck();
  }

  void dispose() {
    disconnect();
    _disposed = true;
    _grace?.cancel();
    _handlers.clear();
    unawaited(_statusCtl.close());
    unawaited(_noticeCtl.close());
  }

  // ---- internals ----

  void _set(LinkStatus s) {
    final wentDown = _status.state == LinkState.up && s.state != LinkState.up;
    // Leaving "up": the computer was last heard with the last frame.
    _status = wentDown ? s.copyWith(lastOnline: _lastRx) : s;
    if (_disposed) return;
    _statusCtl.add(_status);
    if (wentDown) _notice(LinkOffline(id, lastOnline: _lastRx));
  }

  void _notice(LinkNotice n) {
    if (!_disposed) _noticeCtl.add(n);
  }

  void _emit(Json ev) {
    final set = _handlers[ev['ev']];
    if (set == null) return;
    for (final fn in List.of(set)) {
      fn(ev);
    }
  }

  /// The addresses to try: the one that answered last (else the stored
  /// preferred one) first, then the rest in the stored order. A paired
  /// computer's addresses must pass [isAllowedLinkHost].
  List<LinkAddr> _order(LinkTarget t) {
    final seen = <String>{};
    final all = [
      for (final a in t.addrs)
        if (seen.add(a.addr) && (!t.paired || isAllowedLinkHost(a.addr))) a,
    ];
    final first = _good?.addr ?? t.preferred;
    final i = first == null ? -1 : all.indexWhere((a) => a.addr == first);
    if (i > 0) all.insert(0, all.removeAt(i));
    return all;
  }

  Future<void> _open() async {
    _clearReconnect();
    final t = _target;
    if (!_wanted || _sock != null || t == null || _background || _disposed) return;
    final gen = ++_gen;
    _forgetInbox();
    _chats.clear();
    final order = _order(t);
    if (order.isEmpty) {
      _set(_status.copyWith(state: LinkState.down, error: 'no address this app may connect to'));
      return;
    }
    _set(_status.copyWith(state: LinkState.connecting));
    final got = await _race(t, order, gen);
    if (gen != _gen) {
      got.sock?.close();
      return;
    }
    if (got.revoked case final a?) {
      // The computer answered and said no: this device was removed.
      _wanted = false;
      _set(_status.copyWith(state: LinkState.refused, addr: a.addr, kind: a.kind, error: 'revoked'));
      _notice(LinkRemoved(id));
      return;
    }
    if ((got.sock, got.addr) case (final sock?, final a?)) {
      if (_background && _grace == null) {
        // The grace period ran out while this socket was being opened (the
        // app is in the background and this computer is not kept): close it
        // rather than leave it open, silent, until the app is back.
        _gen++;
        try {
          sock.close();
        } catch (_) {}
        _set(_status.copyWith(state: LinkState.down, error: ''));
        return;
      }
      _sock = sock;
      _good = a;
      _backoff = backoffMin;
      final now = clock.now();
      _lastRx = now;
      _set(_status.copyWith(state: LinkState.up, addr: a.addr, kind: a.kind, lastOnline: now, error: ''));
      _notice(LinkOnline(id, at: now, addr: a.addr, kind: a.kind));
      if (!_background) _startHeartbeat();
      sock.send('{"op":"sessions"}');
      // The hello can be here before the socket is ours: what it asks for in
      // the background (see 'hello') is said now.
      if (_quiet && _status.hello != null) sock.send(_pingText);
      _emit({'ev': 'open'});
      _askGroup();
      return;
    }
    _set(
      _status.copyWith(
        state: LinkState.down,
        error: order.length == 1 || t.via != null ? '${got.error}' : 'could not reach ${order.map((a) => a.addr).join(', ')}',
      ),
    );
    _emit({'ev': 'offline'});
    _scheduleReconnect();
  }

  /// The first of [order] to answer. The next address is tried when one
  /// failed, or beside it when it is silent for [nextAddrAfter].
  Future<({LinkSocket? sock, LinkAddr? addr, LinkAddr? revoked, Object? error})> _race(
    LinkTarget t,
    List<LinkAddr> order,
    int gen,
  ) {
    final done = Completer<({LinkSocket? sock, LinkAddr? addr, LinkAddr? revoked, Object? error})>();
    var next = 0, open = 0;
    int? won;
    Object? lastErr;
    Timer? timer;
    void end({LinkSocket? sock, LinkAddr? addr, LinkAddr? revoked}) {
      timer?.cancel();
      done.complete((sock: sock, addr: addr, revoked: revoked, error: lastErr));
    }

    Future<void> tryNext() async {
      timer?.cancel();
      final i = next++;
      final a = order[i];
      open++;
      if (next < order.length) {
        timer = clock.timer(nextAddrAfter, () {
          if (!done.isCompleted && gen == _gen) unawaited(tryNext());
        });
      }
      try {
        final sock = await _opener(
          t,
          a,
          timeout: connectTimeout,
          onText: (text) {
            if (gen == _gen && (won ?? i) == i) _onText(text);
          },
          onClosed: () {
            if (gen == _gen && won == i) _onClosed();
          },
        );
        if (done.isCompleted) return sock.close(); // another was faster
        won = i;
        end(sock: sock, addr: a);
      } on LinkRevoked {
        if (!done.isCompleted) end(revoked: a);
      } catch (e) {
        open--;
        lastErr = e;
        if (done.isCompleted) return;
        if (gen == _gen && next < order.length) {
          unawaited(tryNext());
        } else if (open == 0) {
          end();
        }
      }
    }

    unawaited(tryNext());
    return done.future;
  }

  /// The hello and the socket are both here, in either order.
  void _askGroup() {
    if (!group || !online || _target?.via != null) return;
    if (_status.hello case {'engine': {'caps': final List<dynamic> caps}} when caps.contains('nodes')) {
      nodes.on = true;
      rpc<Object?>('nodes_watch', {'on': true}).ignore();
    }
  }

  void _onText(String said) {
    _lastRx = clock.now();
    final text = nodes.mine(said);
    if (text == null) return;
    if (_unasked(text)) return;
    if (_decoding == null && text.length < JsonWorker.big) return _onEvent(JsonWorker.decodeHere(text));
    _inbox.add(text);
    if (_decoding == null) unawaited(_drainInbox());
  }

  Future<void> _drainInbox() async {
    final run = ++_drainId;
    while (_inbox.isNotEmpty) {
      final text = _inbox.removeFirst();
      if (_superseded(text)) continue;
      _decoding = text;
      final v = text.length < JsonWorker.big ? JsonWorker.decodeHere(text) : await JsonWorker.shared.decode(text);
      if (run != _drainId) return; // settled or forgotten meanwhile
      _decoding = null;
      try {
        _onEvent(v);
      } catch (e, st) {
        Zone.current.handleUncaughtError(e, st);
      }
      if (run != _drainId) return;
    }
  }

  static final _chatHead = RegExp(r'^\{(?:"before":\d+,)?"ev":"ui(?:_page)?",(?:"from":\d+,)?"id":"([^"\\]+)"');

  /// An update of a chat that is not open here: a companion sends what one
  /// device opened to all of them. Seen from the first characters, before the
  /// text (up to 1-2 MB, 4 times a second) is read or kept. Anything that does
  /// not look like one goes on; the chats check the id themselves too.
  bool _unasked(String text) {
    final id = _chatHead.firstMatch(text)?[1] ?? _attachReplyId(text);
    return id != null && !_chats.contains(id);
  }

  /// The answer to an attach has the slash commands (a few KB) in front.
  static String? _attachReplyId(String text) {
    if (!text.startsWith('{"cmds":')) return null;
    final at = text.indexOf('"ev":"ui","from":');
    return at < 0 ? null : _uiAt.matchAsPrefix(text, at)?[1];
  }

  static final _uiAt = RegExp(r'"ev":"ui","from":\d+,"id":"([^"\\]+)"');

  void _forgetInbox() {
    _drainId++;
    _decoding = null;
    _inbox.clear();
  }

  /// The socket ended: what came before that is still handled first.
  void _settleInbox() {
    final rest = [?_decoding, ..._inbox];
    _forgetInbox();
    for (final t in rest) {
      _onEvent(JsonWorker.decodeHere(t));
    }
  }

  static final _uiHead = RegExp(r'^\{"ev":"ui","from":(\d+),"id":"([^"]+)",');

  /// Which chat a live update is of, and the first turn it replaces; null for
  /// anything else (also the answer to an attach, which starts with `cmds`).
  static (String, int)? _uiFrom(String text) {
    final m = _uiHead.firstMatch(text);
    if (m == null) return null;
    final at = text.indexOf('"offset":', m.end);
    if (at < 0) return null;
    var end = at + 9;
    while (end < text.length && (text.codeUnitAt(end) ^ 0x30) <= 9) {
      end++;
    }
    final off = int.tryParse(text.substring(at + 9, end));
    return off == null ? null : (m[2]!, off + int.parse(m[1]!));
  }

  /// A newer update of the same chat, already here, replaces everything this
  /// one would: a phone that fell behind catches up at once. (Were a turn to
  /// be missed, the `win` of the newer one shows it and it is asked for.)
  bool _superseded(String text) {
    if (_inbox.isEmpty) return false;
    final a = _uiFrom(text);
    if (a == null) return false;
    return _inbox.any((t) {
      final b = _uiFrom(t);
      return b != null && b.$1 == a.$1 && b.$2 <= a.$2;
    });
  }

  void _onEvent(Object? v) {
    if (v is! Map<String, dynamic>) return;
    final ev = v;
    switch (ev['ev']) {
      case 'pong':
        return;
      case 'part':
        return _onPart(ev);
      case 'hello':
        // Playdown's own greeting to the companion (`app: "playdown"`), which
        // companions before the verifier fix passed on whenever Playdown
        // started again: not this computer's hello (no proto, home, playdown).
        if (ev['app'] is String) return;
        _set(
          _status.copyWith(
            proto: ev['proto'] is int ? ev['proto'] as int : 0,
            viewOnly: ev['view_only'] is bool ? ev['view_only'] as bool : _status.viewOnly,
            version: ev['version'] is String ? ev['version'] as String : '',
            tailscale: ev['tailscale'] is String ? ev['tailscale'] as String : null,
            device: ev['device'] is String ? ev['device'] as String : null,
            hello: Map<String, dynamic>.unmodifiable(ev),
            // S-C4: Playdown is not running, so no list from before is current.
            sessions: ev['playdown'] == false ? const [] : null,
            workspaces: ev['playdown'] == false ? const [] : null,
          ),
        );
        _notice(LinkHello(id, ev));
        _askGroup();
        if (_quiet) {
          // How often to ask depends on what the companion can do.
          _startHeartbeat();
          _sock?.send(_pingText);
        }
      case 'playdown':
        // S-C4: keep the stored hello current for late listeners.
        // Playdown quit: its lists are gone with it (the companion clears
        // its copies too); new ones follow when it is back.
        final h = _status.hello;
        if (ev['up'] is bool) {
          final down = ev['up'] == false;
          _set(_status.copyWith(
            hello: h == null ? null : Map<String, dynamic>.unmodifiable({...h, 'playdown': ev['up']}),
            sessions: down ? const [] : null,
            workspaces: down ? const [] : null,
          ));
        }
      case 'bye':
        // S-C5: removed or access changed; the socket closes next. Come back
        // at once to learn which (401, or a new hello).
        _quick = true;
      case 'sessions':
        if (ev['sessions'] is List) {
          _set(_status.copyWith(sessions: List.unmodifiable([for (final s in ev['sessions'] as List) if (s is Map) Map<String, dynamic>.from(s)])));
        }
      case 'workspaces':
        if (ev['workspaces'] is List) {
          _set(_status.copyWith(workspaces: List.unmodifiable([for (final w in ev['workspaces'] as List) if (w is Map) Workspace.fromJson(Map<String, dynamic>.from(w))])));
        }
      case 'nodes':
        if (nodes.on && ev['nodes'] is List) {
          final all = [for (final n in ev['nodes'] as List) ?GroupNode.fromJson(n)];
          nodes.listed(all, proto: proto, viewOnly: viewOnly);
          _notice(LinkGroup(id, all));
        }
      case 'rpc_result':
        final p = _rpcs.remove(ev['rid']);
        if (p != null) {
          p.timer.cancel();
          ev['ok'] == true ? p.ok(ev['result']) : p.err(LinkError('${ev['error'] ?? 'failed'}'));
        }
        return;
    }
    _emit(ev);
  }

  void _onClosed() {
    _settleInbox();
    _uploads.clear();
    _upUntil = DateTime.fromMillisecondsSinceEpoch(0);
    _stopHeartbeat();
    _sock = null;
    nodes.closed();
    _failRpcs('connection lost');
    final quick = _quick;
    _quick = false;
    if (!_wanted) return;
    _set(_status.copyWith(state: LinkState.down, hello: null));
    _emit({'ev': 'close'});
    if (quick && !_background) {
      _backoff = backoffMin;
      unawaited(_open());
      return;
    }
    _scheduleReconnect();
  }

  void _failRpcs(String why) {
    final all = List.of(_rpcs.values);
    _rpcs.clear();
    for (final p in all) {
      p.timer.cancel();
      p.err(LinkError(why));
    }
  }

  void _scheduleReconnect() {
    _clearReconnect();
    if (_background || !_wanted) return;
    // A Member is tried once after a drop, then when its Master says that it
    // can be reached.
    if (_target?.via != null && _status.error.isNotEmpty) return;
    final d = _backoff;
    final next = _backoff * 2;
    final most = _quiet ? quietBackoffMax : backoffMax;
    _backoff = next > most ? most : next;
    _reconnect = clock.timer(d + Duration(milliseconds: _random.nextInt(250)), () {
      if (_quiet) onAwake?.call();
      unawaited(_open());
    });
  }

  void _clearReconnect() {
    _reconnect?.cancel();
    _reconnect = null;
  }

  void _startHeartbeat() {
    _stopHeartbeat();
    final every = _every;
    final limit = _quiet ? every * 2 + every * .5 : silentLimit;
    _ping = clock.periodic(every, () {
      if (_quiet) onAwake?.call();
      if (!online) return;
      final now = clock.now();
      if (now.difference(_lastRx) > limit && now.isAfter(_upUntil)) return _dropAndReconnect();
      _sock?.send(_pingText);
    });
  }

  void _stopHeartbeat() {
    _ping?.cancel();
    _ping = null;
    _pong?.cancel();
    _pong = null;
  }

  /// Abandon the socket now (a dead link can take minutes to report itself).
  void _drop(LinkState next) {
    _gen++;
    _uploads.clear();
    _upUntil = DateTime.fromMillisecondsSinceEpoch(0);
    _forgetInbox();
    final old = _sock;
    _sock = null;
    nodes.closed();
    _quick = false;
    _stopHeartbeat();
    _clearReconnect();
    _failRpcs('connection closed');
    _set(_status.copyWith(state: next, hello: null));
    try {
      old?.close();
    } catch (_) {}
  }

  void _dropAndReconnect() {
    _drop(LinkState.down);
    _backoff = backoffMin;
    _emit({'ev': 'close'});
    unawaited(_open());
  }

  void _healthCheck() {
    if (!_wanted || _background) return;
    final st = _status.state;
    if (st == LinkState.down || st == LinkState.idle) {
      _clearReconnect();
      _backoff = backoffMin;
      unawaited(_open());
      return;
    }
    if (st != LinkState.up) return;
    final t0 = clock.now();
    _sock?.send(_pingText);
    _awaitPong(t0, resumePongWait, busy: true);
  }

  /// Nothing heard since [t0] within [wait]: the socket is dead. With a
  /// request in flight (an upload of a file picked in the system picker is
  /// sent the moment the app is back, W4-DEV-2) the ping may sit behind a
  /// big frame on the same socket, so it gets [busyPongWait] more first.
  void _awaitPong(DateTime t0, Duration wait, {required bool busy}) {
    _pong?.cancel();
    _pong = clock.timer(wait, () {
      _pong = null;
      if (!_lastRx.isBefore(t0)) return;
      if (clock.now().isBefore(_upUntil)) return _awaitPong(t0, busyPongWait, busy: busy);
      if (busy && (_rpcs.isNotEmpty || _uploads.isNotEmpty)) return _awaitPong(t0, busyPongWait, busy: false);
      _dropAndReconnect();
    });
  }
}

/// A big message on its way in parts.
class _Upload {
  _Upload(this.key, this.text, this.of, this.chat, this.cid);

  final String key;
  final String text;
  final int of;
  final String? chat;
  final String? cid;
  int next = 0;
  int acked = 0;
}

class _Rpc {
  _Rpc(this.ok, this.err, this.timer);

  final void Function(Object? v) ok;
  final void Function(Object e) err;
  final Timer timer;
}

/// One link per paired computer, all paused / resumed with the app.
class LinkHub {
  LinkHub({this.opener, this.clock = const SyncClock()});

  /// How sockets are opened (tests pass a fake; the default is dart:io).
  final SocketOpener? opener;
  final SyncClock clock;

  /// See [PdLink.onAwake].
  void Function()? onAwake;
  final Map<String, PdLink> _links = {};
  final Map<String, StreamSubscription<LinkNotice>> _subs = {};
  final _noticeCtl = StreamController<LinkNotice>.broadcast();
  bool _background = false;
  Set<String> _keep = const {};

  /// Every link's hello / online / offline / removed (with the computer id):
  /// the store writes access, version, lastOnline and lastAddr from these.
  Stream<LinkNotice> get notices => _noticeCtl.stream;

  /// The link of [computer] (created idle; [connect] starts it).
  PdLink link(String computer) => _links.putIfAbsent(computer, () {
    final l = PdLink(id: computer, opener: _dial, group: true, clock: clock)..onAwake = (() => onAwake?.call());
    _subs[computer] = l.notices.listen((n) {
      _noticeCtl.add(n);
      if (n is LinkGroup) _membersOf(computer).forEach((m) => m.retryNow());
    });
    if (_background) _keep.contains(computer) ? l.quiet(true) : l.paused();
    return l;
  });

  Iterable<PdLink> _membersOf(String master) => _links.values.where((l) => l._target?.via == master);

  /// A computer by its address, a Member on the link of its Master. That one
  /// counts as reached at the address its Master is: files are asked for there.
  Future<LinkSocket> _dial(
    LinkTarget target,
    LinkAddr addr, {
    required Duration timeout,
    required void Function(String text) onText,
    required void Function() onClosed,
  }) async {
    final via = target.via, node = target.node;
    if (via == null || node == null) {
      return (opener ?? openIoSocket)(target, addr, timeout: timeout, onText: onText, onClosed: onClosed);
    }
    final master = _links[via];
    if (master == null || !master.online) throw const LinkError('not reachable');
    if (master.status.addr != addr.addr && master.nodes.has(node)) throw const LinkError('not reachable');
    return master.nodes.open(node, onText: onText, onClosed: onClosed);
  }

  Iterable<String> get computers => _links.keys;

  /// The app is in the background (see [paused]).
  bool get background => _background;

  /// The computers kept open in the background (empty in front).
  Set<String> get kept => Set.unmodifiable(_keep);

  /// Start (or keep) [computer]'s link on [target]. The same key with other
  /// addresses keeps the open socket (see [PdLink.retarget]); a removed computer is not retried for
  /// the same key (a new pairing brings a new key).
  void connect(String computer, LinkTarget target) {
    final l = link(computer);
    final old = l.target;
    final st = l.status.state;
    if (old != null && old.sameKey(target) && st != LinkState.idle) {
      if (old != target) l.retarget(target);
      return;
    }
    l.connect(target);
  }

  void disconnect(String computer) => _links[computer]?.disconnect();

  /// Retry [computer] now (the Retry button).
  /// For a Member that is its Master.
  void retryNow(String computer) {
    final l = _links[computer];
    (_links[l?.target?.via] ?? l)?.retryNow();
  }

  void remove(String computer) {
    unawaited(_subs.remove(computer)?.cancel());
    _links.remove(computer)?.dispose();
  }

  /// The app went to the background. Computers in [keep] (kept connected)
  /// stay open and keep pinging; the rest close after the grace period.
  /// Calling it again while in the background changes which are kept.
  void paused({Set<String> keep = const {}}) {
    _background = true;
    _keep = Set.of(keep);
    for (final e in _links.entries) {
      if (_keep.contains(e.key)) {
        if (e.value.background) e.value.resumed();
        e.value.quiet(true);
      } else {
        e.value.quiet(false);
        e.value.paused();
      }
    }
  }

  void resumed() {
    _background = false;
    _keep = const {};
    for (final l in _links.values) {
      l.quiet(false);
      l.resumed();
    }
  }

  void dispose() {
    for (final s in _subs.values) {
      unawaited(s.cancel());
    }
    _subs.clear();
    for (final l in _links.values) {
      l.dispose();
    }
    _links.clear();
    unawaited(_noticeCtl.close());
  }
}

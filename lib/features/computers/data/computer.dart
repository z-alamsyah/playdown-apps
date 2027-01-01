// Saved computers (PAIR-3): what the phone keeps about each paired computer.
// Owner: W1-B (platform + store). The signatures of SavedAddr, SavedComputer
// and ComputerStore are the Wave 1 contract (FEATURE_MAP.md section 5).
//
// The file format follows the Tauri app's `computers.json` (TR/store.rs: id,
// name, addrs[{addr,kind}], token, access, added in Unix seconds), plus the new
// phone fields. Unknown keys are ignored, missing new keys take their defaults,
// so a Tauri file can be read as is (REL-1).

import 'package:flutter/foundation.dart';

import '../../../data/link/link.dart' show LinkAddr;
import 'computer_color.dart';

/// One address a computer answered on, saved at pairing.
@immutable
class SavedAddr {
  const SavedAddr({required this.addr, required this.kind});

  /// `host:port`, e.g. `100.88.14.7:7423`.
  final String addr;

  /// 'tailscale' | 'lan' | 'https'.
  final String kind;

  /// See [LinkAddr.encrypted].
  bool get encrypted => LinkAddr(addr: addr, kind: kind).encrypted;

  Map<String, Object?> toJson() => {'addr': addr, 'kind': kind};

  /// Null when [j] is not an address object.
  static SavedAddr? fromJson(Object? j) {
    if (j is! Map) return null;
    final a = j['addr'], k = j['kind'];
    if (a is! String || a.isEmpty) return null;
    return SavedAddr(addr: a, kind: k is String && k.isNotEmpty ? k : 'lan');
  }

  @override
  bool operator ==(Object other) => other is SavedAddr && other.addr == addr && other.kind == kind;

  @override
  int get hashCode => Object.hash(addr, kind);

  @override
  String toString() => '$addr ($kind)';
}

/// A paired computer as kept on the phone (the token is stored separately,
/// sealed; see [ComputerStore.token]).
@immutable
class SavedComputer {
  const SavedComputer({
    required this.id,
    required this.name,
    this.alias,
    this.color,
    required this.addrs,
    required this.access,
    required this.added,
    this.keepConnected = true,
    this.wifiToo = false,
    this.lastOnline,
    this.lastAddr,
    this.version,
    this.proto,
    this.node,
    this.via,
  });

  /// `deviceId` from pairing (changes on every re-pair, D-8).
  final String id;

  /// `computerName` from pairing.
  final String name;

  /// Local rename (P7 ⋮ Rename); never sent to the computer.
  final String? alias;

  /// Marks it in the lists and on the folder bar; never sent. The store gives
  /// every computer one.
  final ComputerColor? color;
  final List<SavedAddr> addrs;

  /// 'full' | 'view'.
  final String access;
  final DateTime added;
  final bool keepConnected;

  /// "Also connect over Wi-Fi (not encrypted)": also dial the addresses that
  /// are not encrypted when there is one that is (see [dialOrder]).
  final bool wifiToo;
  final DateTime? lastOnline;
  final String? lastAddr;

  /// Companion version from `hello.version`.
  final String? version;
  final int? proto;

  /// The ID of its engine, the same in every group; null while not known (and
  /// with a companion that is no engine).
  final String? node;

  /// The computer (its Master) whose group it is in and through which it is
  /// reached. Null: by its own addresses and key. One that was paired by
  /// itself before keeps those for when it leaves the group.
  final String? via;

  /// What the lists show: the alias when set, else the computer's own name.
  String get displayName => (alias != null && alias!.trim().isNotEmpty) ? alias!.trim() : name;

  bool get viewOnly => access == 'view';

  /// It has both encrypted addresses and others: [wifiToo] is a choice.
  bool get wifiIsChoice => addrs.any((a) => a.encrypted) && addrs.any((a) => !a.encrypted);

  /// The addresses to try, the last one that answered first, then the rest
  /// in the stored order (PAIR-4).
  ///
  /// The device key goes out with every try, so a computer with an encrypted
  /// address is asked on those only, unless [wifiToo]: on another network the
  /// same Wi-Fi address may be somebody else. Everything that sends the key
  /// (the link and `httpUnpair`) takes its addresses from here.
  List<SavedAddr> get dialOrder {
    final use = wifiIsChoice && !wifiToo ? [for (final a in addrs) if (a.encrypted) a] : addrs;
    final i = use.indexWhere((a) => a.addr == lastAddr);
    if (i <= 0) return use;
    return [use[i], ...use.take(i), ...use.skip(i + 1)];
  }

  /// The kind of [lastAddr] ('tailscale' | 'lan' | 'https'), null when unknown.
  String? get lastKind {
    for (final a in addrs) {
      if (a.addr == lastAddr) return a.kind;
    }
    return null;
  }

  /// A copy with the given fields replaced. `clearAlias` / `clearLastOnline`
  /// etc. set a nullable field back to null.
  SavedComputer copyWith({
    String? id,
    String? name,
    String? alias,
    bool clearAlias = false,
    ComputerColor? color,
    List<SavedAddr>? addrs,
    String? access,
    DateTime? added,
    bool? keepConnected,
    bool? wifiToo,
    DateTime? lastOnline,
    String? lastAddr,
    String? version,
    int? proto,
    String? node,
    String? via,
    bool clearVia = false,
  }) => SavedComputer(
    id: id ?? this.id,
    name: name ?? this.name,
    alias: clearAlias ? null : (alias ?? this.alias),
    color: color ?? this.color,
    addrs: addrs ?? this.addrs,
    access: access ?? this.access,
    added: added ?? this.added,
    keepConnected: keepConnected ?? this.keepConnected,
    wifiToo: wifiToo ?? this.wifiToo,
    lastOnline: lastOnline ?? this.lastOnline,
    lastAddr: lastAddr ?? this.lastAddr,
    version: version ?? this.version,
    proto: proto ?? this.proto,
    node: node ?? this.node,
    via: clearVia ? null : (via ?? this.via),
  );

  /// The metadata as stored (no token; the store adds the sealed `token`).
  /// Times are Unix seconds, like the Tauri file.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (alias != null) 'alias': alias,
    if (color != null) 'color': color!.name,
    'addrs': [for (final a in addrs) a.toJson()],
    'access': access,
    'added': _secs(added),
    'keepConnected': keepConnected,
    if (wifiToo) 'wifiToo': true,
    if (lastOnline != null) 'lastOnline': _secs(lastOnline!),
    if (lastAddr != null) 'lastAddr': lastAddr,
    if (version != null) 'version': version,
    if (proto != null) 'proto': proto,
    if (node != null) 'node': node,
    if (via != null) 'via': via,
  };

  /// Null when [j] lacks an id, a name or a usable address (or a Master).
  static SavedComputer? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], name = j['name'];
    if (id is! String || id.isEmpty || name is! String) return null;
    final addrs = <SavedAddr>[
      for (final a in (j['addrs'] is List ? j['addrs'] as List : const [])) ?SavedAddr.fromJson(a),
    ];
    String? text(Object? v) => v is String && v.isNotEmpty ? v : null;
    final via = text(j['via']);
    if (addrs.isEmpty && via == null) return null;
    final access = j['access'];
    return SavedComputer(
      id: id,
      name: name,
      alias: j['alias'] is String && (j['alias'] as String).isNotEmpty ? j['alias'] as String : null,
      color: ComputerColor.byName(j['color']),
      addrs: List.unmodifiable(addrs),
      access: access == 'view' ? 'view' : 'full',
      added: _time(j['added']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      keepConnected: j['keepConnected'] is bool ? j['keepConnected'] as bool : true,
      wifiToo: j['wifiToo'] == true,
      lastOnline: _time(j['lastOnline']),
      lastAddr: j['lastAddr'] is String ? j['lastAddr'] as String : null,
      version: j['version'] is String ? j['version'] as String : null,
      proto: j['proto'] is int ? j['proto'] as int : null,
      node: text(j['node']),
      via: via,
    );
  }

  static int _secs(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  static DateTime? _time(Object? v) => v is num ? DateTime.fromMillisecondsSinceEpoch((v * 1000).round()) : null;

  @override
  bool operator ==(Object other) =>
      other is SavedComputer &&
      other.id == id &&
      other.name == name &&
      other.alias == alias &&
      other.color == color &&
      listEquals(other.addrs, addrs) &&
      other.access == access &&
      other.added == added &&
      other.keepConnected == keepConnected &&
      other.wifiToo == wifiToo &&
      other.lastOnline == lastOnline &&
      other.lastAddr == lastAddr &&
      other.version == version &&
      other.proto == proto &&
      other.node == node &&
      other.via == via;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    alias,
    color,
    Object.hashAll(addrs),
    access,
    added,
    keepConnected,
    wifiToo,
    lastOnline,
    lastAddr,
    version,
    proto,
    node,
    via,
  );

  @override
  String toString() => 'SavedComputer($id, $displayName, $access, $addrs)';
}

/// What a `hello` frame says this device may do: 'view' or 'full'. Null when
/// it does not say (an older companion): keep what is stored (TR/store.rs
/// `access_from_hello`).
String? accessFromHello(Map<String, Object?> hello) => switch (hello['view_only']) {
  true => 'view',
  false => 'full',
  _ => null,
};

/// A Member of a group, as its Master lists it.
@immutable
class Member {
  const Member({required this.node, required this.name, this.viewOnly = false, this.saved});

  final String node;
  final String name;
  final bool viewOnly;

  /// The id of the computer that was paired by itself before and is this one,
  /// when its [SavedComputer.node] does not say so yet.
  final String? saved;
}

abstract class ComputerStore {
  /// Every saved computer, in the order they were added (a re-pair keeps the
  /// old entry's place).
  List<SavedComputer> get all;

  /// The current list on listen, then the new list after every change.
  Stream<List<SavedComputer>> changes();

  /// Saves a newly paired computer and its token. Replaces an entry with the
  /// same name and a shared address (pairing again with the same computer),
  /// and an entry with the same id.
  Future<void> add(SavedComputer c, String token);

  /// The token of computer [id]; null when unknown or not readable right now.
  Future<String?> token(String id);

  /// Changes the given fields of computer [id]; a null argument leaves that
  /// field as it is. An empty or blank [alias] removes the alias. Unknown ids
  /// and values equal to the stored ones are no-ops (nothing is written).
  Future<void> update(
    String id, {
    String? alias,
    ComputerColor? color,
    String? access,
    bool? keepConnected,
    bool? wifiToo,
    DateTime? lastOnline,
    String? lastAddr,
    String? version,
    int? proto,
    List<SavedAddr>? addrs,
    String? node,
  });

  /// The group of computer [master], whole: its Members stand after it and
  /// follow its `keepConnected`. Each computer is there once: one that was
  /// paired by itself becomes the Member, and is on its own again when it is
  /// no longer listed.
  Future<void> setMembers(String master, List<Member> members);

  /// Removes computer [id] and its token (local only; the companion
  /// self-unpair of D-6 is the caller's job, before this). Its Members go
  /// with it.
  Future<void> forget(String id);
}

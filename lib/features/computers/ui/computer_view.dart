// What the computer screens (P6, P7, T5) draw about one paired computer,
// built either from the live store + link (ComputerView.live) or from the
// mock fixtures (ComputerView.fromMock: goldens, gallery, tests).
//
// Owner: W1-D (pairing + computers UI).

import 'package:flutter/foundation.dart';

import '../../../data/link/link.dart';
import '../../../data/link/nodes.dart' show Nodes;
import '../../../data/models.dart';
import '../../pairing/data/pairing.dart' show kindOf;
import '../data/computer.dart';
import '../data/computer_color.dart';

/// Where a computer's link stands, as the cards show it.
enum LinkPhase {
  /// First attempt (or straight after a drop) still running.
  connecting,

  /// `hello` received; the socket is up.
  online,

  /// Not reachable; the link keeps retrying (Retry tries at once).
  offline,

  /// The computer no longer lists this device (401): never retried.
  removed,
}

/// UI texts that are not in the mockup (D-3: ported from the Tauri app).
abstract final class ComputerTexts {
  static const connecting = 'Connecting…';
  static const removed = 'Removed';
  static const fullAccess = 'Full access';
  static const viewOnly = 'View only';
  static const offline = 'Offline';

  /// Online card while Playdown is not running on the computer (S-C4, D-3).
  static const playdownClosed = 'Playdown is closed';
  static const companion = 'Companion';

  /// D-5: access is changed on the computer only.
  static const accessHelp = 'Change it on the computer: Settings ▸ Devices';

  // Wi-Fi beside an encrypted way (Tailscale, https): off unless turned on.
  static const wifiToo = 'Use Wi-Fi too';
  static const wifiTooRow = 'Also connect over Wi-Fi (not encrypted)';
  static const wifiTooSub = 'When off, only Tailscale or HTTPS is used';
  static const wifiTooTitle = 'Also connect over Wi-Fi?';
  static const wifiTooBody =
      'Wi-Fi is not encrypted. On a shared network, someone else could read this device’s key and use it to control '
      'this computer. Turn it on only if you use this device on networks you trust.';
  static const wifiTooOn = 'Turn on';
  static const wifiHeld = 'Could not be reached over Tailscale. Wi-Fi is not used, because it is not encrypted.';
  static const wifiUse = 'Use Wi-Fi…';
  static const notEncrypted = 'not encrypted';

  /// A Member of a group while its Master cannot be reached.
  static String waitingFor(String master) => 'Waiting for $master';
  static const updateThere = 'Update Playdown there';
  static String via(String master) => 'via $master';

  static const noComputersTitle = 'No computers yet';
  static const noComputersBody =
      'On the computer open Playdown ▸ Settings ▸ Devices and choose “Pair a device…”, then “In the Playdown app”, then scan its QR code here.';

  static String removedTitle(String name) => 'Removed from $name';
  static const removedBody =
      'That computer no longer lists this device. Pair again from Settings ▸ Devices ▸ Pair a device.';
  static const backToComputers = 'Back to computers';

  static const editTitle = 'Edit computer';
  static const edit = 'Edit';
  static const nameField = 'Name';
  static const colorField = 'Color';
  static const colorTitle = 'Computer color';
  static const cancel = 'Cancel';
  static const save = 'Save';
  static const ok = 'OK';

  static const forgetTitle = 'Forget this computer?';
  static const forgetBody = 'You will need to pair it again to see its sessions.';
  static const keep = 'Keep';
  static const forget = 'Forget';

  static const openFolderTitle = 'Open another folder';
  static const openFolderField = 'Folder on the computer';
  static const openFolderHint = '/Users/me/project';
  static const openFolderHelp = '“Open” opens a Playdown window there, with its own terminals.';
  static const open = 'Open';
  static const opening = 'Opening…';
  static const openFailedTitle = "Couldn't open the folder";
  static const openTimeout =
      'The computer opened a window but has not reported its folder yet. It will appear above when it does.';
  static String noSuchFolder(String root, String computer) => 'There is no folder $root on $computer.';

  static const noOpenFolders = 'No Playdown window is open on the computer.';
  static const waitingForComputer = 'Waiting for the computer…';
  static const noMeters = 'Meters show when the computer is online.';
  static const noSessions = 'No sessions on this computer.';
}

/// `tailscale` → "Tailscale", `lan` → "Wi-Fi" (the mockup's spelling),
/// `https` → "HTTPS", anything else → "".
String kindLabel(String kind) => switch (kind) {
  'tailscale' => 'Tailscale',
  'lan' => 'Wi-Fi',
  'https' => 'HTTPS',
  _ => '',
};

/// "13:10" today, "24 Dec 13:10" on another day.
String formatSince(DateTime t, DateTime now) {
  final l = t.toLocal();
  final n = now.toLocal();
  final hm = '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  if (l.year == n.year && l.month == n.month && l.day == n.day) return hm;
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${l.day} ${months[l.month - 1]} $hm';
}

/// `~/work/x` for a folder under the computer's [home] (`hello.home`,
/// S-C7); without it, `/Users/me/work/x` and `/home/me/work/x` → `~/work/x`
/// (macOS and Linux homes).
String shortPath(String root, {String? home}) {
  var h = home ?? '';
  while (h.length > 1 && h.endsWith('/')) {
    h = h.substring(0, h.length - 1);
  }
  if (h.isNotEmpty && h != '/') {
    if (root == h) return '~';
    if (root.startsWith('$h/')) return '~${root.substring(h.length)}';
  }
  final m = RegExp(r'^/(?:Users|home)/[^/]+(?=/|$)').firstMatch(root);
  if (m == null) return root;
  return '~${root.substring(m.end)}';
}

/// The last path segment of [root] ("web-app" for "~/work/web-app").
String folderName(String root) {
  final parts = root.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty);
  return parts.isEmpty ? root : parts.last;
}

/// "4 sessions · 1 needs you · 3 projects" (needs-you only when > 0).
String computerSummary({required int sessions, required int needsYou, required int projects}) {
  String n(int v, String one) => '$v $one${v == 1 ? '' : 's'}';
  return [
    n(sessions, 'session'),
    if (needsYou > 0) '$needsYou needs you',
    n(projects, 'project'),
  ].join(' · ');
}

/// The phase a [LinkStatus] puts a card in.
LinkPhase phaseOf(LinkStatus s) {
  if (s.state == LinkState.up) return LinkPhase.online;
  if (s.removed || s.state == LinkState.refused) return LinkPhase.removed;
  if (s.state == LinkState.connecting && s.error.isEmpty) return LinkPhase.connecting;
  return LinkPhase.offline;
}

/// The address kind for [addr]: as saved at pairing, else derived.
String kindFor(SavedComputer c, String addr) {
  for (final a in c.addrs) {
    if (a.addr == addr) return a.kind;
  }
  if (addr.isEmpty) return '';
  try {
    return kindOf(addr);
  } catch (_) {
    return 'lan';
  }
}

@immutable
class ComputerView {
  const ComputerView({
    required this.id,
    required this.name,
    required this.computerName,
    required this.phase,
    required this.viewOnly,
    required this.statusLine,
    required this.shortStatus,
    required this.detailLine,
    this.color = ComputerColor.iris,
    this.kind = '',
    this.summary = '',
    this.sessions = 0,
    this.needsYou = 0,
    this.projects = 0,
    this.version,
    this.keepConnected = true,
    this.wifiIsChoice = false,
    this.wifiToo = false,
    this.addr = '',
    this.via,
    this.groupStatus = '',
    this.cpu,
    this.ram,
    this.cores,
    this.ramUsed,
    this.cpuState,
    this.ramState,
  });

  /// Built from the saved computer and its link's status.
  /// [master]: of a Member, what is known of the computer it is reached
  /// through.
  factory ComputerView.live(SavedComputer c, LinkStatus s, {DateTime? now, ComputerColor? color, ComputerView? master}) {
    final phase = master?.phase == LinkPhase.connecting ? LinkPhase.connecting : phaseOf(s);
    // The link's own word once its hello came (proto > 0); until then, and
    // while not connected, what the store last heard.
    final view = phase == LinkPhase.online && s.proto > 0 ? s.viewOnly : c.access == 'view';
    final access = view ? ComputerTexts.viewOnly : ComputerTexts.fullAccess;
    final addr = s.addr.isNotEmpty ? s.addr : (c.lastAddr ?? '');
    final kind = (s.kind != null && s.kind!.isNotEmpty) ? s.kind! : kindFor(c, addr);
    // Said wherever the connection is named, not only while pairing.
    final open = kind == 'lan';
    final kl = open ? '${kindLabel(kind)}, ${ComputerTexts.notEncrypted}' : kindLabel(kind);
    final version = s.version.isNotEmpty ? s.version : c.version;
    final last = s.lastOnline ?? c.lastOnline;
    final since = last == null ? null : formatSince(last, now ?? DateTime.now());
    final offline = since == null ? '${ComputerTexts.offline} · $access' : 'Offline since $since · $access';
    final blocked = s.sessions.where((x) => x['status'] == 'blocked').length;
    final (status, short, detail) = switch (phase) {
      LinkPhase.online => (
        // The longer Wi-Fi text takes the room of "Connected" (the dot says it).
        [if (!open) 'Connected', if (kl.isNotEmpty) kl, access].join(' · '),
        [if (kl.isNotEmpty) kl, access].join(' · '),
        [
          kl.isEmpty ? 'Connected' : 'Connected through $kl',
          access,
          if (version != null && version.isNotEmpty) '${ComputerTexts.companion} $version',
        ].join(' · '),
      ),
      LinkPhase.connecting => (ComputerTexts.connecting, ComputerTexts.connecting, ComputerTexts.connecting),
      LinkPhase.removed => (ComputerTexts.removed, ComputerTexts.removed, ComputerTexts.removed),
      LinkPhase.offline => (offline, '${ComputerTexts.offline} · $access', offline),
    };
    final online = phase == LinkPhase.online;
    String? inGroup;
    if (master != null && phase != LinkPhase.connecting) {
      // Inside the Master's card the way there is clear.
      inGroup = online
          ? access
          : master.online && s.error == Nodes.memberOld
          ? ComputerTexts.updateThere
          : master.online
          ? (since == null ? ComputerTexts.offline : 'Offline since $since')
          : ComputerTexts.waitingFor(master.name);
    }
    final through = inGroup == null || (master != null && !online && !master.online)
        ? inGroup
        : '${online ? '' : '$inGroup · '}${ComputerTexts.via(master!.name)}${online ? ' · $access' : ''}';
    return ComputerView(
      id: c.id,
      name: c.displayName,
      computerName: c.name,
      phase: phase,
      viewOnly: view,
      statusLine: through ?? status,
      shortStatus: through ?? short,
      detailLine: through ?? detail,
      via: master?.id,
      groupStatus: inGroup ?? status,
      color: c.color ?? color ?? ComputerColor.iris,
      kind: kind,
      summary: !online
          ? ''
          : s.playdownClosed
          ? ComputerTexts.playdownClosed
          : computerSummary(sessions: s.sessions.length, needsYou: blocked, projects: s.workspaces.length),
      sessions: s.sessions.length,
      needsYou: blocked,
      projects: s.workspaces.length,
      version: version,
      keepConnected: c.keepConnected,
      wifiIsChoice: master == null && c.wifiIsChoice,
      wifiToo: c.wifiToo,
      addr: addr,
    );
  }

  /// Built from a mock fixture (the design's three computers).
  factory ComputerView.fromMock(Computer c, {ComputerColor color = ComputerColor.iris}) {
    final version = c.companionVersion ?? (c.online ? '0.7.0' : null);
    return ComputerView(
      id: c.id,
      name: c.name,
      computerName: c.name,
      phase: c.online ? LinkPhase.online : LinkPhase.offline,
      viewOnly: c.access == ComputerTexts.viewOnly,
      statusLine: c.statusLine,
      shortStatus: c.shortStatus,
      detailLine: c.online
          ? 'Connected through ${c.link} · ${c.access} · ${ComputerTexts.companion} $version'
          : c.statusLine,
      color: color,
      kind: switch (c.link) {
        'Tailscale' => 'tailscale',
        'Wi-Fi' => 'lan',
        _ => '',
      },
      summary: c.online ? c.summary : '',
      version: version,
      keepConnected: c.keepConnected,
      cpu: c.cpu,
      ram: c.ram,
      cores: c.cores,
      ramUsed: c.ramUsed,
      cpuState: c.cpuState,
      ramState: c.ramState,
    );
  }

  final String id;

  /// Alias when renamed, else the computer's own name.
  final String name;
  final String computerName;
  final LinkPhase phase;
  final bool viewOnly;

  /// P6 / P7: "Connected · Tailscale · Full access".
  final String statusLine;

  /// T5 list: "Tailscale · Full access".
  final String shortStatus;

  /// T5 detail: "Connected through Tailscale · Full access · Companion 0.7.0".
  final String detailLine;

  /// Marks it in the lists and on the folder bar.
  final ComputerColor color;

  /// 'tailscale' | 'lan' | 'https' | ''.
  final String kind;

  /// "5 sessions · 1 needs you · 3 projects"; empty when offline.
  final String summary;
  final int sessions;
  final int needsYou;
  final int projects;

  /// Companion version (`hello.version`).
  final String? version;
  final bool keepConnected;

  /// It has an encrypted address and a Wi-Fi one, so [wifiToo] can be set.
  final bool wifiIsChoice;

  /// "Also connect over Wi-Fi (not encrypted)".
  final bool wifiToo;

  /// The address that answered (or was last good).
  final String addr;

  /// The computer (its Master) whose group it is in; null when it was paired
  /// by itself.
  final String? via;

  /// Its line inside the Master's card: "Full access", "Offline since 13:10",
  /// "Waiting for Mac mini".
  final String groupStatus;

  // Meters (wave 5; only the mock fixtures have them for now).
  final int? cpu;
  final int? ram;
  final String? cores;
  final String? ramUsed;
  final String? cpuState;
  final String? ramState;

  bool get online => phase == LinkPhase.online;
  bool get removed => phase == LinkPhase.removed;

  /// Offline and not removed: the card shows Retry.
  bool get canRetry => phase == LinkPhase.offline && via == null;

  /// Offline, with a Wi-Fi address that is not tried: the screens say why.
  bool get wifiHeld => canRetry && wifiIsChoice && !wifiToo;

  String get accessLabel => viewOnly ? ComputerTexts.viewOnly : ComputerTexts.fullAccess;

  Dot get dot => online ? Dot.ok : Dot.off;
}

/// One project (folder) of a computer on P7 / T5.
@immutable
class ProjectView {
  const ProjectView({
    required this.id,
    required this.name,
    required this.root,
    required this.path,
    this.ws,
    this.open = true,
    this.recent = false,
    this.branch,
    this.sessions = 0,
    this.needsYou = 0,
  });

  factory ProjectView.fromWorkspace(Workspace w, {String? home}) => ProjectView(
    id: w.ws,
    name: w.name.isNotEmpty ? w.name : folderName(w.root),
    root: w.root,
    path: shortPath(w.root, home: home),
    ws: w.ws,
    sessions: w.sessions,
    needsYou: w.blocked,
    branch: w.branch,
  );

  factory ProjectView.recentRoot(String root, {String? name, String? home}) => ProjectView(
    id: root,
    name: (name != null && name.isNotEmpty) ? name : folderName(root),
    root: root,
    path: shortPath(root, home: home),
    open: false,
    recent: true,
  );

  factory ProjectView.fromMock(Folder f) => ProjectView(
    id: f.id,
    name: f.name,
    root: f.path,
    path: f.path,
    ws: f.open ? f.id : null,
    open: f.open,
    recent: f.recent,
    branch: f.branch,
    sessions: f.sessionCount,
    needsYou: f.needsYouCount,
  );

  /// Route id (the window label while open, else the root).
  final String id;
  final String name;

  /// Full path on the computer (what `workspace_open` takes).
  final String root;

  /// Display path (`~/…`).
  final String path;

  /// Playdown window label while open.
  final String? ws;
  final bool open;
  final bool recent;

  /// Git branch (S-D2, wave 2).
  final String? branch;
  final int sessions;
  final int needsYou;

  /// P7: "feat/chats · 4 sessions · 1 needs you".
  String get branchLine => [?branch, ..._counts].join(' · ');

  /// T5: "4 sessions · 1 needs you".
  String get sessionsLine => _counts.join(' · ');

  /// T5: "~/work/web-app · feat/chats", "~/work/api-gateway · recent".
  String get pathLine {
    if (branch != null) return '$path · $branch';
    return recent ? '$path · recent' : path;
  }

  List<String> get _counts => [
    '$sessions session${sessions == 1 ? '' : 's'}',
    if (needsYou > 0) '$needsYou needs you',
  ];
}

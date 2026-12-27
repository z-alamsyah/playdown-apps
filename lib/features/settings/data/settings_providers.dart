// Riverpod access to the settings data (SET-1…4). P9, T6, T6b and the
// settings sub-pages read these; nothing else.
//
// Live or mock, like the other features: while the app is not wired to the
// saved computers (`computerStoreSeamProvider` is null: goldens, the debug
// gallery, other groups' tests) the providers answer the mockup's values
// (permission off, "2 muted", "2 of 3 computers connected now",
// "Playdown 1.0.0 · Build 1000001"), so the goldens stay as they are without
// any override. Preferences are real in both modes (their defaults are the
// mockup's).
//
// Owner: W5-B (settings + theme).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/mock/fixtures.dart';
import '../../../platform/notify.dart' show notifyPermissionProvider, systemNotificationsProvider;
import '../../../platform/platform.dart' show NotifyAsk;
import '../../../screens/tablet_a/mock_extra.dart' show TabletAMock;
import '../../background/background_providers.dart' show liveConnectedCountsProvider;
import '../../computers/ui/computer_view.dart' show ComputerView, ProjectView, shortPath, folderName;
import '../../computers/ui/providers.dart' show computerViewsProvider, computerProjectsProvider, savedListProvider;
import '../../computers/ui/wiring.dart' show computerStoreSeamProvider;
import '../../prefs/prefs_store.dart';
import '../../sessions/data/format.dart' show sameRoot;
import '../theme/wallpaper.dart';
import 'app_info.dart';
import 'muted_projects.dart';
import 'settings_platform.dart';
import 'settings_prefs.dart';

// ------------------------------------------------------------------ plumbing

/// True when the settings show the phone's real state; false = mockup values.
final settingsLiveProvider = Provider<bool>((ref) => ref.watch(computerStoreSeamProvider) != null);

/// The muted projects store.
final mutedProjectsProvider = Provider<MutedProjects>((ref) => MutedProjects(ref.watch(prefsStoreProvider)));

/// Drops the mutes of forgotten computers, again whenever the saved list
/// changes. main.dart keeps it alive with `container.listen` (no-op in mock).
final mutedProjectsJanitorProvider = Provider<void>((ref) {
  if (!ref.watch(settingsLiveProvider)) return;
  final ids = {for (final c in ref.watch(savedListProvider)) c.id};
  unawaited(ref.read(mutedProjectsProvider).retain(ids).catchError((Object _) {}));
});

// ------------------------------------------------------------ notifications

/// Whether phone notifications can show: true / false, null while unknown.
/// Mock: off until "Turn on" (the reference state), like the old P9.
final settingsNotifyProvider = NotifierProvider<SettingsNotify, bool?>(SettingsNotify.new);

class SettingsNotify extends Notifier<bool?> {
  bool _mockOn = false;

  @override
  bool? build() {
    if (!ref.watch(settingsLiveProvider)) return _mockOn;
    // iOS: in-app banners only (D-15), never "Notifications are off".
    if (!ref.watch(systemNotificationsProvider)) return true;
    return ref.watch(notifyPermissionProvider).value;
  }

  /// "Turn on": asks again; when Android will not ask any more, opens the
  /// app's notification settings (P9 note 1). Returns what happened.
  Future<NotifyAsk> turnOn() async {
    if (!ref.read(settingsLiveProvider)) {
      _mockOn = true;
      state = true;
      return NotifyAsk.granted;
    }
    final perm = ref.read(notifyPermissionProvider.notifier);
    final r = await perm.ask();
    if (r == NotifyAsk.permanentlyDenied) await perm.openSettings();
    return r;
  }

  /// Re-reads the permission (on resume, after the settings page).
  Future<void> recheck() async {
    if (!ref.read(settingsLiveProvider)) return;
    await ref.read(notifyPermissionProvider.notifier).refresh();
  }
}

/// Tablet "Notifications" category value: "on" / "off".
final notificationsSummaryProvider = Provider<String>((ref) {
  if (!ref.watch(settingsLiveProvider)) return Mock.settingsNav[0].$3!;
  final can = ref.watch(settingsNotifyProvider) ?? false;
  final any = ref.watchPref(SettingsPrefs.notifyNeedsYou) || ref.watchPref(SettingsPrefs.notifyFinished);
  return can && any ? 'on' : 'off';
});

// ----------------------------------------------------------- muted projects

/// One project on the Muted projects page.
class ProjectMuteRow {
  const ProjectMuteRow({required this.computer, required this.root, required this.name, required this.path, required this.muted});

  final String computer;
  final String root;
  final String name;

  /// Shown under the name: `~/work/web-app`.
  final String path;
  final bool muted;
}

/// The projects of one computer.
class ProjectMuteGroup {
  const ProjectMuteGroup({required this.computer, required this.name, required this.rows});

  final String computer;

  /// The computer's display name.
  final String name;
  final List<ProjectMuteRow> rows;

  int get muted => rows.where((r) => r.muted).length;
}

/// Every known project per computer, with its mute (mock: the two muted
/// projects of the design, `TabletAMock.mutedProjects`).
final projectMuteGroupsProvider = Provider<List<ProjectMuteGroup>>((ref) {
  ref.watchPref(SettingsPrefs.mutedProjects);
  final store = ref.watch(mutedProjectsProvider);
  if (!ref.watch(settingsLiveProvider)) return _mockGroups(store);
  return [
    for (final c in ref.watch(computerViewsProvider))
      _group(c, ref.watch(computerProjectsProvider(c.id)), store),
  ];
});

ProjectMuteGroup _group(ComputerView c, List<ProjectView> projects, MutedProjects store) {
  final muted = store.of(c.id);
  final rows = <ProjectMuteRow>[];
  for (final p in projects) {
    if (p.root.isEmpty || rows.any((r) => sameRoot(r.root, p.root))) continue;
    rows.add(ProjectMuteRow(
      computer: c.id,
      root: p.root,
      name: p.name,
      path: p.path,
      muted: muted.any((m) => sameRoot(m, p.root)),
    ));
  }
  // Muted folders the computer does not list any more stay visible, so they
  // can be unmuted.
  for (final m in muted) {
    if (rows.any((r) => sameRoot(r.root, m))) continue;
    rows.add(ProjectMuteRow(computer: c.id, root: m, name: folderName(m), path: shortPath(m), muted: true));
  }
  return ProjectMuteGroup(computer: c.id, name: c.name, rows: rows);
}

/// Mock ids for the design's muted projects (computer ids of the fixtures).
const _mockComputerIds = {'MacBook Kerja': 'macbook', 'Mac mini': 'macmini'};

String _mockRoot(String name) => '/mock/$name';

/// The design's muted projects as stored mutes (`{cid: [root]}`); the mock
/// list starts from these until something is toggled.
Map<String, Object?> mockMutedSeed() {
  final m = <String, List<String>>{};
  for (final (name, computer) in TabletAMock.mutedProjects) {
    (m[_mockComputerIds[computer] ?? computer] ??= []).add(_mockRoot(name));
  }
  return m;
}

List<ProjectMuteGroup> _mockGroups(MutedProjects store) {
  final seeded = store.prefs.has(SettingsPrefs.mutedProjects);
  final seed = mockMutedSeed();
  final groups = <String, List<ProjectMuteRow>>{};
  for (final (name, computer) in TabletAMock.mutedProjects) {
    final cid = _mockComputerIds[computer] ?? computer;
    final root = _mockRoot(name);
    final kept = seeded ? store.of(cid) : (seed[cid] as List<String>? ?? const <String>[]);
    (groups[computer] ??= []).add(
      ProjectMuteRow(computer: cid, root: root, name: name, path: computer, muted: kept.any((r) => sameRoot(r, root))),
    );
  }
  return [
    for (final e in groups.entries) ProjectMuteGroup(computer: _mockComputerIds[e.key] ?? e.key, name: e.key, rows: e.value),
  ];
}

/// How many projects are muted ("2 muted").
final mutedCountProvider = Provider<int>((ref) {
  if (!ref.watch(settingsLiveProvider)) {
    var n = 0;
    for (final g in ref.watch(projectMuteGroupsProvider)) {
      n += g.muted;
    }
    return n;
  }
  ref.watchPref(SettingsPrefs.mutedProjects);
  final known = {for (final c in ref.watch(computerViewsProvider)) c.id};
  return ref.watch(mutedProjectsProvider).all.where((m) => known.contains(m.computer)).length;
});

/// P9 "Muted projects" subtitle: "2 muted" / "None".
final mutedSummaryProvider = Provider<String>((ref) {
  final n = ref.watch(mutedCountProvider);
  if (!ref.watch(settingsLiveProvider) && n == 2) return Mock.notificationRows[3].$2;
  return n == 0 ? 'None' : '$n muted';
});

// --------------------------------------------------------- staying connected

/// iOS (D-15, REL-2): alerts are in-app banners only until the APNs relay,
/// so the settings show no lock-screen row and no "Keep connected" switch
/// (neither does anything there) and say how alerts work instead. Mock mode
/// (goldens) keeps the reference layout.
final inAppAlertsOnlyProvider = Provider<bool>(
  (ref) => ref.watch(settingsLiveProvider) && !ref.watch(systemNotificationsProvider),
);

/// The Notifications help line when [inAppAlertsOnlyProvider] is on.
const inAppOnlyNotificationsHelp = 'While Playdown is open, alerts show as a banner inside the app.';

/// Replaces "Keep connected in the background" when [inAppAlertsOnlyProvider]
/// is on ([device]: "iPhone" / "iPad").
String inAppOnlyStayingConnected(String device) =>
    'On $device, alerts show only while Playdown is open. It reconnects when you come back to it.';


/// (connected now, paired) over the saved computers' links.
final connectedCountsProvider = Provider<(int, int)>((ref) => ref.watch(liveConnectedCountsProvider));

/// "2 of 3 computers connected now".
final keepConnectedSummaryProvider = Provider<String>((ref) {
  if (!ref.watch(settingsLiveProvider)) return Mock.keepConnectedSub;
  final (on, all) = ref.watch(connectedCountsProvider);
  return keepConnectedText(on, all);
});

String keepConnectedText(int on, int all) {
  if (all == 0) return 'No computers paired yet';
  return '$on of $all ${all == 1 ? 'computer' : 'computers'} connected now';
}

/// Tablet "Staying connected" category value: "2 of 3".
final connectedShortProvider = Provider<String>((ref) {
  if (!ref.watch(settingsLiveProvider)) return Mock.settingsNav[1].$3!;
  final (on, all) = ref.watch(connectedCountsProvider);
  return all == 0 ? '' : '$on of $all';
});

/// Whether the battery note shows under "Keep connected": Android only,
/// while Keep connected is on and Android may still stop the connection.
final batteryNoteVisibleProvider = Provider<bool>((ref) {
  if (!ref.watch(settingsLiveProvider)) return true;
  final platform = ref.watch(settingsPlatformProvider);
  if (!platform.hasBatterySettings) return false;
  if (!ref.watchPref(SettingsPrefs.keepConnected)) return false;
  return ref.watch(batteryUnrestrictedProvider).value != true;
});

// --------------------------------------------------------------- appearance

/// Whether the "Wallpaper colours" row shows (Android 12+; always in mock).
final wallpaperRowVisibleProvider = Provider<bool>((ref) {
  if (!ref.watch(settingsLiveProvider)) return true;
  if (!ref.watch(settingsPlatformProvider).mayHaveWallpaperColours) return false;
  return ref.watch(wallpaperAccentProvider).value != null;
});

// -------------------------------------------------------------------- about

/// About row: ("Playdown 1.1.0", "Build 1000012").
final aboutLineProvider = Provider<(String, String?)>((ref) {
  if (!ref.watch(settingsLiveProvider)) return (Mock.aboutTitle, Mock.aboutSub);
  final v = ref.watch(appVersionProvider).value;
  if (v == null) return ('Playdown', null);
  return (v.title, v.subtitle);
});

/// Tablet "About" category value: the version ("1.0.0").
final versionShortProvider = Provider<String?>((ref) {
  if (!ref.watch(settingsLiveProvider)) return Mock.settingsNav[5].$3;
  return ref.watch(appVersionProvider).value?.version;
});

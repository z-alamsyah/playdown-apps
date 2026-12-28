// The cubits of the settings (SET-1…4). P9, T6, T6b and the
// settings sub-pages read these; nothing else.
//
// Live or mock, like the other features: while the app is not wired to the
// saved computers (`ComputerStoreSeam` is null: goldens, the debug
// gallery, other groups' tests) the cubits answer the mockup's values
// (permission off, "2 muted", "2 of 3 computers connected now",
// "Playdown 1.0.0 · Build 1000001"), so the goldens stay as they are without
// any override. Preferences are real in both modes (their defaults are the
// mockup's).
//
// Owner: W5-B (settings + theme).

import 'dart:async';

import '../../../app/di/di.dart';
import '../../../data/mock/fixtures.dart';
import '../../../platform/notify.dart';
import '../../../platform/platform.dart' show NotifyAsk;
import '../../../screens/tablet_a/mock_extra.dart' show TabletAMock;
import '../../background/background_cubits.dart';
import '../../computers/ui/computer_view.dart' show ComputerView, ProjectView, shortPath, folderName;
import '../../computers/ui/cubits.dart';
import '../../computers/ui/wiring.dart';
import '../../prefs/prefs_store.dart';
import '../../sessions/data/format.dart' show sameRoot;
import '../theme/wallpaper.dart';
import 'app_info.dart';
import 'muted_projects.dart';
import 'settings_platform.dart';
import 'settings_prefs.dart';

// ------------------------------------------------------------------ plumbing

/// True when the settings show the phone's real state; false = mockup values.
class SettingsLive extends Held<bool> {
  const SettingsLive(super.it);
}

/// Drops the mutes of forgotten computers, again whenever the saved list
/// changes. main.dart keeps it alive with `container.listen` (no-op in mock).
class MutedProjectsJanitor {
  MutedProjectsJanitor(Deps deps) {
    if (!deps.read<SettingsLive>().it) return;
    deps.onClose(
      deps.listen((SavedListCubit c) => c.state, (_, list) {
        final ids = {for (final c in list) c.id};
        unawaited(deps.read<MutedProjects>().retain(ids).catchError((Object _) {}));
      }, now: true).close,
    );
  }
}

// ------------------------------------------------------------ notifications

/// Whether phone notifications can show: true / false, null while unknown.
/// Mock: off until "Turn on" (the reference state), like the old P9.
class SettingsNotifyCubit extends AppCubit<bool?> {
  SettingsNotifyCubit(this.deps) : super(false) {
    if (!deps.read<SettingsLive>().it) return;
    // iOS: in-app banners only (D-15), never "Notifications are off".
    if (!deps.read<SystemNotifications>().it) {
      emit(true);
      return;
    }
    onClose(deps.listen((NotifyPermissionCubit c) => c.state.value, (_, v) => emit(v), now: true).close);
  }

  final Deps deps;

  /// "Turn on": asks again; when Android will not ask any more, opens the
  /// app's notification settings (P9 note 1). Returns what happened.
  Future<NotifyAsk> turnOn() async {
    if (!deps.read<SettingsLive>().it) {
      emit(true);
      return NotifyAsk.granted;
    }
    final perm = deps.read<NotifyPermissionCubit>();
    final r = await perm.ask();
    if (r == NotifyAsk.permanentlyDenied) await perm.openSettings();
    return r;
  }

  /// Re-reads the permission (on resume, after the settings page).
  Future<void> recheck() async {
    if (!deps.read<SettingsLive>().it) return;
    await deps.read<NotifyPermissionCubit>().refresh();
  }
}

/// Tablet "Notifications" category value: "on" / "off".
class NotificationsSummaryCubit extends ComputedCubit<String> {
  NotificationsSummaryCubit(Deps deps)
    : super(deps, (deps) {
        if (!deps.read<SettingsLive>().it) return Mock.settingsNav[0].$3!;
        final can = deps.watch<SettingsNotifyCubit>().state ?? false;
        final any = deps.watchPref(SettingsPrefs.notifyNeedsYou) || deps.watchPref(SettingsPrefs.notifyFinished);
        return can && any ? 'on' : 'off';
      });
}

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
class ProjectMuteGroupsCubit extends ComputedCubit<List<ProjectMuteGroup>> {
  ProjectMuteGroupsCubit(Deps deps)
    : super(deps, (deps) {
        deps.watchPref(SettingsPrefs.mutedProjects);
        final store = deps.read<MutedProjects>();
        if (!deps.read<SettingsLive>().it) return _mockGroups(store);
        return [
          for (final c in deps.watch<ComputerViewsCubit>().state)
            _group(c, deps.watch<ComputerProjectsCubit>(c.id).state, store),
        ];
      });
}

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
class MutedCountCubit extends ComputedCubit<int> {
  MutedCountCubit(Deps deps)
    : super(deps, (deps) {
        if (!deps.read<SettingsLive>().it) {
          var n = 0;
          for (final g in deps.watch<ProjectMuteGroupsCubit>().state) {
            n += g.muted;
          }
          return n;
        }
        deps.watchPref(SettingsPrefs.mutedProjects);
        final known = {for (final c in deps.watch<ComputerViewsCubit>().state) c.id};
        return deps.read<MutedProjects>().all.where((m) => known.contains(m.computer)).length;
      });
}

/// P9 "Muted projects" subtitle: "2 muted" / "None".
class MutedSummaryCubit extends ComputedCubit<String> {
  MutedSummaryCubit(Deps deps)
    : super(deps, (deps) {
        final n = deps.watch<MutedCountCubit>().state;
        if (!deps.read<SettingsLive>().it && n == 2) return Mock.notificationRows[3].$2;
        return n == 0 ? 'None' : '$n muted';
      });
}

// --------------------------------------------------------- staying connected

/// iOS (D-15, REL-2): alerts are in-app banners only until the APNs relay,
/// so the settings show no lock-screen row and no "Keep connected" switch
/// (neither does anything there) and say how alerts work instead. Mock mode
/// (goldens) keeps the reference layout.
class InAppAlertsOnly extends Held<bool> {
  const InAppAlertsOnly(super.it);
}

/// The Notifications help line when [InAppAlertsOnly] is on.
const inAppOnlyNotificationsHelp = 'While Playdown is open, alerts show as a banner inside the app.';

/// Replaces "Keep connected in the background" when [InAppAlertsOnly]
/// is on ([device]: "iPhone" / "iPad").
String inAppOnlyStayingConnected(String device) =>
    'On $device, alerts show only while Playdown is open. It reconnects when you come back to it.';

/// (connected now, paired) over the saved computers' links.
class ConnectedCountsCubit extends ComputedCubit<(int, int)> {
  ConnectedCountsCubit(Deps deps) : super(deps, (deps) => deps.watch<LiveConnectedCountsCubit>().state);
}

/// "2 of 3 computers connected now".
class KeepConnectedSummaryCubit extends ComputedCubit<String> {
  KeepConnectedSummaryCubit(Deps deps)
    : super(deps, (deps) {
        if (!deps.read<SettingsLive>().it) return Mock.keepConnectedSub;
        final (on, all) = deps.watch<ConnectedCountsCubit>().state;
        return keepConnectedText(on, all);
      });
}

String keepConnectedText(int on, int all) {
  if (all == 0) return 'No computers paired yet';
  return '$on of $all ${all == 1 ? 'computer' : 'computers'} connected now';
}

/// Tablet "Staying connected" category value: "2 of 3".
class ConnectedShortCubit extends ComputedCubit<String> {
  ConnectedShortCubit(Deps deps)
    : super(deps, (deps) {
        if (!deps.read<SettingsLive>().it) return Mock.settingsNav[1].$3!;
        final (on, all) = deps.watch<ConnectedCountsCubit>().state;
        return all == 0 ? '' : '$on of $all';
      });
}

/// Whether the battery note shows under "Keep connected": Android only,
/// while Keep connected is on and Android may still stop the connection.
class BatteryNoteVisibleCubit extends ComputedCubit<bool> {
  BatteryNoteVisibleCubit(Deps deps)
    : super(deps, (deps) {
        if (!deps.read<SettingsLive>().it) return true;
        final platform = deps.read<SettingsPlatform>();
        if (!platform.hasBatterySettings) return false;
        if (!deps.watchPref(SettingsPrefs.keepConnected)) return false;
        return deps.watch<BatteryUnrestrictedCubit>().state.value != true;
      });
}

// --------------------------------------------------------------- appearance

/// Whether the "Wallpaper colours" row shows (Android 12+; always in mock).
class WallpaperRowVisibleCubit extends ComputedCubit<bool> {
  WallpaperRowVisibleCubit(Deps deps)
    : super(deps, (deps) {
        if (!deps.read<SettingsLive>().it) return true;
        if (!deps.read<SettingsPlatform>().mayHaveWallpaperColours) return false;
        return deps.watch<WallpaperAccentCubit>().state.value != null;
      });
}

// -------------------------------------------------------------------- about

/// About row: ("Playdown 1.1.0", "Build 1000012").
class AboutLineCubit extends ComputedCubit<(String, String?)> {
  AboutLineCubit(Deps deps)
    : super(deps, (deps) {
        if (!deps.read<SettingsLive>().it) return (Mock.aboutTitle, Mock.aboutSub);
        final v = deps.watch<AppVersionCubit>().state.value;
        if (v == null) return ('Playdown', null);
        return (v.title, v.subtitle);
      });
}

/// Tablet "About" category value: the version ("1.0.0").
class VersionShortCubit extends ComputedCubit<String?> {
  VersionShortCubit(Deps deps)
    : super(deps, (deps) {
        if (!deps.read<SettingsLive>().it) return Mock.settingsNav[5].$3;
        return deps.watch<AppVersionCubit>().state.value?.version;
      });
}

void registerSettingsDataSettings(Deps deps) {
  deps.lazy<SettingsLive>((deps) => SettingsLive(deps.read<ComputerStoreSeam>().it != null));
  // The muted projects store.
  deps.lazy<MutedProjects>((deps) => MutedProjects(deps.read<PrefsStore>()));
  deps.lazy<MutedProjectsJanitor>(MutedProjectsJanitor.new);
  deps.lazy<SettingsNotifyCubit>(SettingsNotifyCubit.new);
  deps.lazy<NotificationsSummaryCubit>(NotificationsSummaryCubit.new);
  deps.lazy<ProjectMuteGroupsCubit>(ProjectMuteGroupsCubit.new);
  deps.lazy<MutedCountCubit>(MutedCountCubit.new);
  deps.lazy<MutedSummaryCubit>(MutedSummaryCubit.new);
  deps.lazy<InAppAlertsOnly>((deps) => InAppAlertsOnly(deps.read<SettingsLive>().it && !deps.read<SystemNotifications>().it));
  deps.lazy<ConnectedCountsCubit>(ConnectedCountsCubit.new);
  deps.lazy<KeepConnectedSummaryCubit>(KeepConnectedSummaryCubit.new);
  deps.lazy<ConnectedShortCubit>(ConnectedShortCubit.new);
  deps.lazy<BatteryNoteVisibleCubit>(BatteryNoteVisibleCubit.new);
  deps.lazy<WallpaperRowVisibleCubit>(WallpaperRowVisibleCubit.new);
  deps.lazy<AboutLineCubit>(AboutLineCubit.new);
  deps.lazy<VersionShortCubit>(VersionShortCubit.new);
}

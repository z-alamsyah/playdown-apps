// What the settings controls do (SET-1…4). Screens call
// `context.read<SettingsActions>().<action>`.
//
// Owner: W5-B (settings + theme).

import '../../../app/di/di.dart';
import '../../../platform/platform.dart' show NotifyAsk;
import '../../prefs/prefs_store.dart';
import '../theme/schedule.dart';
import 'muted_projects.dart';
import 'settings_cubits.dart';
import 'settings_platform.dart';
import 'settings_prefs.dart';

class SettingsActions {
  SettingsActions(this._deps);

  final Deps _deps;

  PrefsStore get _prefs => _deps.read<PrefsStore>();

  /// Sets any preference (toggles, sliders, segments).
  Future<void> set<T>(PrefKey<T> key, T value) => _prefs.set(key, value);

  /// "Turn on" on the "Notifications are off" card.
  Future<NotifyAsk> turnOnNotifications() => _deps.read<SettingsNotifyCubit>().turnOn();

  /// Re-reads what can change outside the app: the notification permission
  /// and the battery state (on resume).
  Future<void> recheck() async {
    _deps.read<BatteryUnrestrictedCubit>().reload();
    await _deps.read<SettingsNotifyCubit>().recheck();
  }

  /// "Keep connected in the background". Turning it on without the
  /// notification permission asks for it (Tauri Settings.svelte:62-64):
  /// the alerts it keeps the connection for need it.
  Future<void> setKeepConnected(bool on) async {
    await _prefs.set(SettingsPrefs.keepConnected, on);
    if (on && _deps.read<SettingsLive>().it && _deps.read<SettingsNotifyCubit>().state == false) {
      await turnOnNotifications();
    }
  }

  /// "Open battery settings".
  Future<bool> openBatterySettings() => _deps.read<SettingsPlatform>().openBatterySettings();

  /// A theme tile.
  Future<void> setTheme(ThemeChoice choice) => _prefs.set(SettingsPrefs.theme, choice);

  /// "Wallpaper colours".
  Future<void> setWallpaperColours(bool on) => _prefs.set(SettingsPrefs.wallpaperColours, on);

  /// A project's switch on the Muted projects page. In mock mode the
  /// design's two mutes are written first, so the list keeps them.
  Future<void> setProjectMuted(ProjectMuteRow row, bool muted) async {
    final store = _deps.read<MutedProjects>();
    if (!_deps.read<SettingsLive>().it && !store.prefs.has(SettingsPrefs.mutedProjects)) {
      await store.prefs.set(SettingsPrefs.mutedProjects, mockMutedSeed());
    }
    await store.setMuted(row.computer, row.root, muted);
  }
}

void registerSettingsDataSettingsActions(Deps deps) {
  deps.lazy<SettingsActions>(SettingsActions.new);
}

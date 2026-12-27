// What the settings controls do (SET-1…4). Screens call
// `ref.read(settingsActionsProvider).<action>`.
//
// Owner: W5-B (settings + theme).

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../platform/platform.dart' show NotifyAsk;
import '../../prefs/prefs_store.dart';
import '../theme/schedule.dart';
import 'settings_platform.dart';
import 'settings_prefs.dart';
import 'settings_providers.dart';

final settingsActionsProvider = Provider<SettingsActions>(SettingsActions.new);

class SettingsActions {
  SettingsActions(this._ref);

  final Ref _ref;

  PrefsStore get _prefs => _ref.read(prefsStoreProvider);

  /// Sets any preference (toggles, sliders, segments).
  Future<void> set<T>(PrefKey<T> key, T value) => _prefs.set(key, value);

  /// "Turn on" on the "Notifications are off" card.
  Future<NotifyAsk> turnOnNotifications() => _ref.read(settingsNotifyProvider.notifier).turnOn();

  /// Re-reads what can change outside the app: the notification permission
  /// and the battery state (on resume).
  Future<void> recheck() async {
    _ref.invalidate(batteryUnrestrictedProvider);
    await _ref.read(settingsNotifyProvider.notifier).recheck();
  }

  /// "Keep connected in the background". Turning it on without the
  /// notification permission asks for it (Tauri Settings.svelte:62-64):
  /// the alerts it keeps the connection for need it.
  Future<void> setKeepConnected(bool on) async {
    await _prefs.set(SettingsPrefs.keepConnected, on);
    if (on && _ref.read(settingsLiveProvider) && _ref.read(settingsNotifyProvider) == false) {
      await turnOnNotifications();
    }
  }

  /// "Open battery settings".
  Future<bool> openBatterySettings() => _ref.read(settingsPlatformProvider).openBatterySettings();

  /// A theme tile.
  Future<void> setTheme(ThemeChoice choice) => _prefs.set(SettingsPrefs.theme, choice);

  /// "Wallpaper colours".
  Future<void> setWallpaperColours(bool on) => _prefs.set(SettingsPrefs.wallpaperColours, on);

  /// A project's switch on the Muted projects page. In mock mode the
  /// design's two mutes are written first, so the list keeps them.
  Future<void> setProjectMuted(ProjectMuteRow row, bool muted) async {
    final store = _ref.read(mutedProjectsProvider);
    if (!_ref.read(settingsLiveProvider) && !store.prefs.has(SettingsPrefs.mutedProjects)) {
      await store.prefs.set(SettingsPrefs.mutedProjects, mockMutedSeed());
    }
    await store.setMuted(row.computer, row.root, muted);
  }
}

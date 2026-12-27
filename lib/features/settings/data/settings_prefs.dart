// The settings feature's preferences (SET-1…3), on the PrefsStore
// (lib/features/prefs/prefs_store.dart, keys `settings.*`).
//
// Readers in other features (alerts W6-A, background W6-C) use these keys:
//   SettingsPrefs.notifyNeedsYou / notifyFinished   which alerts to give
//   SettingsPrefs.lockScreenDetails                  public lock-screen text
//   SettingsPrefs.keepConnected                      global background switch
//   SettingsPrefs.mutedProjects + MutedProjects      (computer, root) mutes
//
// Defaults are the mockup's P9: Needs you on, Finished on, Details on the
// lock screen off, Keep connected on, theme Auto, wallpaper colours off.
//
// Owner: W5-B (settings + theme).

import '../../prefs/prefs_store.dart';
import '../theme/schedule.dart';

abstract final class SettingsPrefs {
  /// "Needs you": alert when a session starts waiting for an answer.
  static final notifyNeedsYou = PrefKeys.flag('settings.notifyNeedsYou', fallback: true);

  /// "Finished": alert when a session that was working stops.
  static final notifyFinished = PrefKeys.flag('settings.notifyFinished', fallback: true);

  /// "Details on the lock screen". Off: the lock screen only says
  /// "A session needs you" (Tauri `show_text_on_lock`).
  static final lockScreenDetails = PrefKeys.flag('settings.lockScreenDetails', fallback: false);

  /// "Keep connected in the background" (global; each computer also has its
  /// own `keepConnected` in the computer store).
  static final keepConnected = PrefKeys.flag('settings.keepConnected', fallback: true);

  /// Muted projects: `{computerId: ["/abs/root", …]}` (see MutedProjects).
  static final mutedProjects = PrefKeys.json('settings.mutedProjects');

  /// The theme choice (Auto / Dark / Dimmed / Light).
  static final theme = PrefKey<ThemeChoice>.custom('settings.theme', ThemeChoice.auto, ThemeChoice.parse);

  /// "Wallpaper colours" (Android 12+).
  static final wallpaperColours = PrefKeys.flag('settings.wallpaperColours', fallback: false);
}

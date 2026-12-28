// Battery settings (SET-2): "Battery optimisation may stop the connection.
// Open battery settings". Two calls on W1-B's `pd/platform` channel; the
// Kotlin side is added at integration (W5-B report, port of the Tauri
// Alerts.kt `batteryUnrestricted` / `batterySettings`):
//
//   batteryUnrestricted     -> bool   PowerManager.isIgnoringBatteryOptimizations
//   openBatterySettings     -> bool   ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS
//                                     (the list of apps; a one-tap exemption
//                                     needs a permission Play restricts)
//
// Until the channel has them (MissingPluginException / notImplemented) the
// app treats the battery as unknown (the note shows) and falls back to the
// app's notification settings page, which links to the app's battery page
// on most Androids. iOS has neither: the link is hidden there (REL-2).
//
// Owner: W5-B (settings + theme).

import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../../../app/di/di.dart';
import '../../../platform/platform.dart' show PdPlatform;
import '../../../platform/platform.dart';

abstract class SettingsPlatform {
  /// True when Android does not optimise the app (connections survive the
  /// screen being off); null when it cannot tell.
  Future<bool?> batteryUnrestricted();

  /// Opens the battery optimisation settings. False when nothing opened.
  Future<bool> openBatterySettings();

  /// Whether the phone has battery settings to offer (Android only).
  bool get hasBatterySettings;

  /// Whether the phone can take colours from its wallpaper (Android only;
  /// Android 12+ is checked by the wallpaper colours themselves).
  bool get mayHaveWallpaperColours;
}

/// [SettingsPlatform] over the `pd/platform` channel.
class ChannelSettingsPlatform implements SettingsPlatform {
  ChannelSettingsPlatform({MethodChannel? channel, PdPlatform? fallback, bool? android})
    : _ch = channel ?? const MethodChannel('pd/platform'),
      // ignore: prefer_initializing_formals (a named parameter cannot be private)
      _fallback = fallback,
      _android = android ?? Platform.isAndroid;

  final MethodChannel _ch;
  final PdPlatform? _fallback;
  final bool _android;

  @override
  bool get hasBatterySettings => _android;

  @override
  bool get mayHaveWallpaperColours => _android;

  @override
  Future<bool?> batteryUnrestricted() async {
    if (!_android) return true;
    try {
      return await _ch.invokeMethod<bool>('batteryUnrestricted');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<bool> openBatterySettings() async {
    if (!_android) return false;
    try {
      final r = await _ch.invokeMethod<bool>('openBatterySettings');
      if (r ?? true) return true;
    } on MissingPluginException {
      // older channel: fall back below
    } on PlatformException {
      // fall back below
    }
    final f = _fallback;
    if (f == null) return false;
    await f.openNotificationSettings();
    return true;
  }
}

/// A scriptable [SettingsPlatform] for tests.
class FakeSettingsPlatform implements SettingsPlatform {
  FakeSettingsPlatform({this.unrestricted, this.hasBatterySettings = true, this.mayHaveWallpaperColours = true});

  bool? unrestricted;
  int opened = 0;

  @override
  bool hasBatterySettings;

  @override
  bool mayHaveWallpaperColours;

  @override
  Future<bool?> batteryUnrestricted() async => unrestricted;

  @override
  Future<bool> openBatterySettings() async {
    opened++;
    return true;
  }
}

/// Whether Android leaves the app's connections alone; re-read on resume
/// ([reload]). Null = cannot tell.
class BatteryUnrestrictedCubit extends LoadCubit<bool?> {
  BatteryUnrestrictedCubit(Deps deps) : super(deps, (deps) => deps.read<SettingsPlatform>().batteryUnrestricted());
}

void registerSettingsDataSettingsPlatform(Deps deps) {
  deps.lazy<SettingsPlatform>((deps) => ChannelSettingsPlatform(fallback: deps.read<PdPlatform>()));
  deps.lazy<BatteryUnrestrictedCubit>(BatteryUnrestrictedCubit.new);
}

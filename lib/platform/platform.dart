// What only the phone can do (PAIR-1 platform part, PAIR-3 token sealing):
// the `pd/platform` method channel, implemented in Kotlin
// (android/app/src/main/kotlin/.../PdPlatformChannel.kt) and Swift
// (ios/Runner/AppDelegate.swift). D-1: native channels, no plugins.
// Owner: W1-B.
//
// Channel methods (all arguments in a map):
//   seal {v}            -> String base64(iv12 ‖ AES-256-GCM ciphertext+tag), or
//                          error `unavailable` when the key store cannot be used
//   unseal {v}          -> String plain, null when it can never be unsealed (key
//                          gone, wrong data), error `unavailable` when the key
//                          store cannot be used right now
//   deviceName          -> String? (Android model / iOS device name)
//   platformName        -> String  ("Android 14", "iOS 18.2")
//   canNotify           -> bool
//   requestNotify       -> 'granted' | 'denied' | 'permanentlyDenied'
//   openNotificationSettings -> null

import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../app/di/di.dart';

/// Result of asking for the notification permission.
enum NotifyAsk {
  granted,

  /// Refused; asking again may show the system dialog again.
  denied,

  /// The system will not ask again: only the app's notification settings
  /// can turn it on ([PdPlatform.openNotificationSettings]).
  permanentlyDenied,
}

/// Prefix of a sealed value, as in the Tauri file (TR/store.rs).
const sealedPrefix = 'sealed:';

bool isSealed(String v) => v.startsWith(sealedPrefix);

abstract class PdPlatform {
  /// Seals a token: `sealed:` + base64(iv12 ‖ AES-256-GCM), Keystore alias
  /// `playdown-tokens` on Android, Keychain on iOS. Throws [PlatformException]
  /// (code `unavailable`) when the key store cannot be used.
  Future<String> seal(String v);

  /// Null when the value cannot be unsealed, ever (the key is gone: restored
  /// to another device or the Keystore was reset; or the data is not ours).
  /// Throws [PlatformException] (code `unavailable`) when the key store cannot
  /// be used right now, so a passing failure never drops a computer.
  Future<String?> unseal(String v);

  /// The default for "This device's name" (Android: the model, e.g.
  /// "Pixel 8"; iOS: the device name). Never empty.
  Future<String> deviceName();

  /// e.g. "Android 14"; sent as `platform` in `POST /pair`.
  Future<String> platformName();

  /// True when a notification posted now would show.
  Future<bool> canNotify();

  /// Shows the system permission dialog when the system still allows it.
  Future<NotifyAsk> requestNotify();

  /// Opens this app's notification settings page.
  Future<void> openNotificationSettings();
}

/// [PdPlatform] over the `pd/platform` channel. Where the channel is missing
/// (desktop debug runs, widget tests) it answers like a phone with no key
/// store and no notifications.
class ChannelPdPlatform implements PdPlatform {
  ChannelPdPlatform({MethodChannel? channel}) : _ch = channel ?? const MethodChannel('pd/platform');

  final MethodChannel _ch;

  @override
  Future<String> seal(String v) async {
    final String? boxed;
    try {
      boxed = await _ch.invokeMethod<String>('seal', {'v': v});
    } on MissingPluginException {
      throw PlatformException(code: 'unavailable', message: 'no key store on this platform');
    }
    if (boxed == null || boxed.isEmpty) throw PlatformException(code: 'unavailable', message: 'seal failed');
    return '$sealedPrefix$boxed';
  }

  @override
  Future<String?> unseal(String v) async {
    final boxed = isSealed(v) ? v.substring(sealedPrefix.length) : v;
    if (boxed.isEmpty) return null;
    try {
      return await _ch.invokeMethod<String>('unseal', {'v': boxed});
    } on MissingPluginException {
      throw PlatformException(code: 'unavailable', message: 'no key store on this platform');
    }
  }

  @override
  Future<String> deviceName() async {
    String? n;
    try {
      n = await _ch.invokeMethod<String>('deviceName');
    } on MissingPluginException {
      n = null;
    } on PlatformException {
      n = null;
    }
    n = n?.trim();
    if (n != null && n.isNotEmpty) return n.length > 200 ? n.substring(0, 200) : n;
    return _fallbackDeviceName();
  }

  @override
  Future<String> platformName() async {
    try {
      final n = (await _ch.invokeMethod<String>('platformName'))?.trim();
      if (n != null && n.isNotEmpty) return n;
    } on MissingPluginException {
      // fall through
    } on PlatformException {
      // fall through
    }
    return _fallbackPlatformName();
  }

  @override
  Future<bool> canNotify() async {
    try {
      return await _ch.invokeMethod<bool>('canNotify') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<NotifyAsk> requestNotify() async {
    try {
      return parseNotifyAsk(await _ch.invokeMethod<String>('requestNotify'));
    } on MissingPluginException {
      return NotifyAsk.denied;
    } on PlatformException {
      return NotifyAsk.denied;
    }
  }

  @override
  Future<void> openNotificationSettings() async {
    try {
      await _ch.invokeMethod<void>('openNotificationSettings');
    } on MissingPluginException {
      // nothing to open
    } on PlatformException {
      // nothing to open
    }
  }

  static String _fallbackDeviceName() {
    if (Platform.isAndroid) return 'Android phone';
    if (Platform.isIOS) return 'iPhone';
    return 'Phone';
  }

  static String _fallbackPlatformName() {
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    return Platform.operatingSystem;
  }
}

/// Maps the channel's answer; anything unknown counts as a refusal.
NotifyAsk parseNotifyAsk(String? s) => switch (s) {
  'granted' => NotifyAsk.granted,
  'permanentlyDenied' => NotifyAsk.permanentlyDenied,
  _ => NotifyAsk.denied,
};

/// The `platform` sent with `POST /pair` ("Android 14").
class PlatformNameCubit extends LoadCubit<String> {
  PlatformNameCubit(Deps deps) : super(deps, (deps) => deps.read<PdPlatform>().platformName());
}

void registerApp(Deps deps) {
  // The phone's platform calls. Tests override it with [FakePdPlatform]
  // (`lib/platform/fake_platform.dart`).
  deps.lazy<PdPlatform>((deps) => ChannelPdPlatform());
  deps.lazy<PlatformNameCubit>(PlatformNameCubit.new);
}

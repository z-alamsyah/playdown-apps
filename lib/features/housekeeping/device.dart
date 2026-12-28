// The `pd/housekeeping` channel (Android PdHousekeepingChannel.kt, iOS
// AppDelegate.swift):
//
//   ram        → int    the device's memory in bytes
//   used       → int    this app's memory now (Android: PSS) in bytes, without the
//                       processes of web pages
//   free       → int    free bytes where the app keeps its data
//   usage      → map    used so far: cpu (ms) and up (ms) since the process began, mem
//                       (bytes), rx / tx (bytes, Android only)
//   clearWebCache → bool   the browser's cache; cookies and sign-ins stay
//
// Without the channel (tests) every answer is null / false: the fixed
// limits and the system's own memory warnings still work.

import 'package:flutter/services.dart';

abstract interface class HousekeepingDevice {
  Future<int?> ram();
  Future<int?> used();
  Future<int?> free();
  Future<Map<String, int>?> usage();
  Future<bool> clearWebCache();
}

class ChannelHousekeepingDevice implements HousekeepingDevice {
  const ChannelHousekeepingDevice();

  static const _ch = MethodChannel('pd/housekeeping');

  static Future<T?> _ask<T>(String method) async {
    try {
      return await _ch.invokeMethod<T>(method);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<int?> ram() => _ask<int>('ram');
  @override
  Future<int?> used() => _ask<int>('used');
  @override
  Future<int?> free() => _ask<int>('free');
  @override
  Future<Map<String, int>?> usage() async {
    final m = await _ask<Map<Object?, Object?>>('usage');
    return m == null ? null : {for (final e in m.entries) if (e.value is int) '${e.key}': e.value! as int};
  }

  @override
  Future<bool> clearWebCache() async => await _ask<bool>('clearWebCache') ?? false;
}

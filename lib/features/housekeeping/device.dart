// The `pd/housekeeping` channel (Android PdHousekeepingChannel.kt, iOS
// AppDelegate.swift):
//
//   ram        → int    the device's memory in bytes
//   used       → int    this app's memory now (Android: PSS) in bytes, without the
//                       processes of web pages
//   free       → int    free bytes where the app keeps its data
//   clearWebCache → bool   the browser's cache; cookies and sign-ins stay
//
// Without the channel (tests) every answer is null / false: the fixed
// limits and the system's own memory warnings still work.

import 'package:flutter/services.dart';

abstract interface class HousekeepingDevice {
  Future<int?> ram();
  Future<int?> used();
  Future<int?> free();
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
  Future<bool> clearWebCache() async => await _ask<bool>('clearWebCache') ?? false;
}

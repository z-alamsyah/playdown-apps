// A scriptable PdPlatform for tests and goldens (no channel, no key store).
// Owner: W1-B.

import 'dart:convert';

import 'package:flutter/services.dart';

import 'platform.dart';

class FakePdPlatform implements PdPlatform {
  FakePdPlatform({
    this.name = 'Pixel 8',
    this.platform = 'Android 14',
    this.notify = false,
    this.askAnswer = NotifyAsk.granted,
  });

  String name;
  String platform;

  /// What [canNotify] answers; set to true by a granted [requestNotify].
  bool notify;

  /// What the next [requestNotify] answers.
  NotifyAsk askAnswer;

  /// When true, [seal] / [unseal] throw `unavailable` (key store not usable).
  bool keyStoreDown = false;

  /// When true, [unseal] returns null (the key is gone).
  bool keyGone = false;

  int askCount = 0;
  int settingsOpened = 0;
  int sealCount = 0;
  int unsealCount = 0;

  /// Reversible and visibly different from the input: base64 of the reversed
  /// UTF-8 bytes. Never contains the plain token.
  @override
  Future<String> seal(String v) async {
    sealCount++;
    if (keyStoreDown) throw PlatformException(code: 'unavailable');
    return '$sealedPrefix${base64.encode(utf8.encode(v).reversed.toList())}';
  }

  @override
  Future<String?> unseal(String v) async {
    unsealCount++;
    if (keyStoreDown) throw PlatformException(code: 'unavailable');
    if (keyGone) return null;
    final boxed = isSealed(v) ? v.substring(sealedPrefix.length) : v;
    try {
      return utf8.decode(base64.decode(boxed).reversed.toList());
    } on FormatException {
      return null;
    }
  }

  @override
  Future<String> deviceName() async => name;

  @override
  Future<String> platformName() async => platform;

  @override
  Future<bool> canNotify() async => notify;

  @override
  Future<NotifyAsk> requestNotify() async {
    askCount++;
    if (askAnswer == NotifyAsk.granted) notify = true;
    return askAnswer;
  }

  @override
  Future<void> openNotificationSettings() async => settingsOpened++;
}

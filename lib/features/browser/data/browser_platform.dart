// The `pd/browser` channel: what the WebView plugin does not offer.
//
//   setProxy {port, user, password} → bool   every page of the app's WebViews
//       goes through 127.0.0.1:<port> from now on, also `localhost`. False:
//       this phone cannot (Android: a WebView without PROXY_OVERRIDE; iOS
//       before 17). Then no page may be opened: it would go out over the
//       phone's own network.
//   clearData → bool   cookies, storage and cache of every page, and saved
//       passwords. False: the sign-ins of the WebView's password dialog (HTTP
//       auth) stay in its memory until the app ends (Android WebView without
//       DELETE_BROWSING_DATA). iOS answers nothing, read as true.
//   guard {id} → bool   Android can end the process that draws the pages; the
//       app goes on, and `gone {id}` comes back for each page it drew. Only
//       asked on Android (iOS: the plugin tells it).

import 'dart:async';

import 'package:flutter/services.dart';

import '../../../app/di/di.dart';

abstract interface class BrowserPlatform {
  Future<bool> setProxy({required int port, required String user, required String password});
  Future<bool> clearData();

  /// [onGone] when the page of WebView [id] is lost, with the process behind it.
  Future<void> guard(int id, void Function() onGone);
  void unguard(int id);
}

class ChannelBrowserPlatform implements BrowserPlatform {
  const ChannelBrowserPlatform();

  static const _channel = MethodChannel('pd/browser');
  static final _guarded = <int, void Function()>{};

  @override
  Future<void> guard(int id, void Function() onGone) async {
    if (_guarded.isEmpty) {
      _channel.setMethodCallHandler((call) async {
        final args = call.arguments;
        if (call.method == 'gone' && args is Map) _guarded.remove(args['id'])?.call();
      });
    }
    _guarded[id] = onGone;
    try {
      await _channel.invokeMethod<bool>('guard', {'id': id});
    } on MissingPluginException catch (_) {
    } on PlatformException catch (_) {}
  }

  @override
  void unguard(int id) => _guarded.remove(id);

  @override
  Future<bool> setProxy({required int port, required String user, required String password}) async {
    try {
      return await _channel.invokeMethod<bool>('setProxy', {'port': port, 'user': user, 'password': password}) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> clearData() async {
    try {
      return await _channel.invokeMethod<bool>('clearData') ?? true;
    } on MissingPluginException {
      // Nothing was opened either (setProxy said no).
      return true;
    }
  }
}

void registerBrowserDataBrowserPlatform(Deps deps) {
  deps.lazy<BrowserPlatform>((deps) => const ChannelBrowserPlatform());
}

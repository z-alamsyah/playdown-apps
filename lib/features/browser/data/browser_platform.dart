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

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract interface class BrowserPlatform {
  Future<bool> setProxy({required int port, required String user, required String password});
  Future<bool> clearData();
}

class ChannelBrowserPlatform implements BrowserPlatform {
  const ChannelBrowserPlatform();

  static const _channel = MethodChannel('pd/browser');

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

final browserPlatformProvider = Provider<BrowserPlatform>((ref) => const ChannelBrowserPlatform());

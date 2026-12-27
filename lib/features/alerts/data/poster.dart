// Where an alert goes while the app is in the background: a system
// notification (NOTIF-3). The Android side is W6-B's (Kotlin + the
// `pd/alerts` channel, bound to the engine so it works with no activity;
// W6-B's `AlertsPlatform` implements [AlertPoster] too); this is the
// contract the alerts post through.
//
//   postAlert   {key, kind, title, text, publicTitle, publicText,
//                lockVisible, computer, ws, session, root, req, again?}
//               -> 'posted' | 'visible' | 'off' | 'bad' (W6-B; ignored here)
//   cancelAlert {key}                                            -> null
//
// `key` = "{computer}/{session}" (same key = replace; cancel by key when the
// session stops waiting). `kind` = "needsYou" | "finished" (W6-B may use
// separate channels). `req` non-empty = show Allow / Deny (D-12), answered
// through [AlertCenter.answer]. A missing method (older shell, iOS, tests)
// is ignored: the alert is simply not shown outside the app.
//
// Owner: W6-A (alerts + banners).

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'alert_models.dart';

/// W6-B's engine-bound channel.
const alertsChannel = 'pd/alerts';

abstract interface class AlertPoster {
  /// Shows (or replaces) the notification [p.key].
  Future<void> post(AlertPost p);

  /// Takes the notification [key] back (no-op when it is not shown).
  Future<void> cancel(String key);
}

/// Posts nothing (mock mode, iOS per D-15, tests).
class NoopAlertPoster implements AlertPoster {
  const NoopAlertPoster();

  @override
  Future<void> post(AlertPost p) async {}

  @override
  Future<void> cancel(String key) async {}
}

/// [AlertPoster] over a method channel (default: W6-B's `pd/alerts`
/// `postAlert` / `cancelAlert`). W6-B's `alertsPlatformProvider` is the
/// richer equivalent (post outcome, iOS stand-in).
class ChannelAlertPoster implements AlertPoster {
  ChannelAlertPoster({
    MethodChannel? channel,
    this.postMethod = 'postAlert',
    this.cancelMethod = 'cancelAlert',
  }) : channel = channel ?? const MethodChannel(alertsChannel);

  final MethodChannel channel;
  final String postMethod;
  final String cancelMethod;

  @override
  Future<void> post(AlertPost p) => _call(postMethod, p.toArgs());

  @override
  Future<void> cancel(String key) => _call(cancelMethod, {'key': key});

  Future<void> _call(String method, Map<String, Object?> args) async {
    try {
      await channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // No native side (iOS, an older shell): in-app banners only.
    } on PlatformException catch (e) {
      debugPrint('alerts: $method failed: ${e.code}');
    }
  }
}

// The Android foreground service that keeps the app process (and with it the
// Dart LinkHub and the alert tracker) alive while computers are kept
// connected in the background (D-7, NOTIF-4). Only the switch lives here; the
// service itself is Kotlin (W6-B, port of the Tauri `ConnectionService.kt` +
// `Alerts.service`).
//
// Channel contract (W6-C ↔ W6-B), on W6-B's `pd/alerts` channel (bound to
// the process engine, `PdAlertsChannel.kt`, so it answers while no activity
// is attached):
//
//   service {on: bool, text: String, count: int} -> bool
//     on = true : start the foreground service (or, when it already runs,
//                 update its notification text to [text] in place: no
//                 restart). Channel `watching` (silent, minimum importance,
//                 secret on the lock screen), title "Playdown", tap = open
//                 the app (singleTop). `specialUse` type on Android 14+,
//                 START_NOT_STICKY.
//     on = false: stop the service.
//     Returns true when done, false when Android refused (a foreground
//     service cannot be started while the app is in the background on
//     Android 12+): the app asks again the next time it is in front.
//     `count` is the number of computers kept (for logs / a future
//     plural-aware native text); [text] is what the notification shows.
//
// Where the channel or the method is missing (tests, iOS, an older Kotlin
// side) the call answers false and nothing happens.
//
// Owner: W6-C (background policy).

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// "Watching 1 computer" / "Watching 3 computers" (Tauri `monitor.rs`).
String watchingText(int n) => 'Watching $n ${n == 1 ? 'computer' : 'computers'}';

/// Starts / stops the foreground service.
abstract class BackgroundService {
  /// Runs the service with [text] ([count] computers kept) when [on], else
  /// stops it. True when it is now as asked; false when the system refused
  /// (asked again on the next resume) or there is no service on this
  /// platform.
  Future<bool> set({required bool on, required String text, required int count});
}

/// The channel W6-B's Kotlin answers `service` on.
const backgroundServiceChannel = 'pd/alerts';

/// [BackgroundService] over the `pd/alerts` channel (see the top of this file).
class ChannelBackgroundService implements BackgroundService {
  ChannelBackgroundService({MethodChannel? channel}) : _ch = channel ?? const MethodChannel(backgroundServiceChannel);

  final MethodChannel _ch;

  @override
  Future<bool> set({required bool on, required String text, required int count}) async {
    try {
      return await _ch.invokeMethod<bool>('service', {'on': on, 'text': text, 'count': count}) ?? true;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('background: the service could not be ${on ? 'started' : 'stopped'} (${e.code})');
      return false;
    }
  }
}

/// No service (iOS, D-15: alerts are in-app only; and widget tests).
class NoBackgroundService implements BackgroundService {
  const NoBackgroundService();

  @override
  Future<bool> set({required bool on, required String text, required int count}) async => !on;
}

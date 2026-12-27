// The iOS background grace (W7-B request 1, D-15), on W7-B's `pd/platform`
// channel (ios/Runner/AppDelegate.swift). A file of its own: one pd/* method
// channel per file (test/ios/support/sources.dart).
//
//   endBackgroundGrace -> null
//     Ends the one background task ("pd.link.grace") the app holds from the
//     moment it leaves the screen, so iOS does not end it at its limit
//     (about 30 s). Android has no such task: [NoBackgroundGrace].
//
// The background policy ends it when its grace ends or when the app is back
// in front (background_policy.dart).
//
// Owner: W6-C (background policy).

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Ends the iOS background grace (see the top of this file).
abstract class BackgroundGrace {
  /// Tells the platform the app is done with its background time.
  Future<void> end();
}

/// The channel W7-B's Swift answers `endBackgroundGrace` on.
const backgroundGraceChannel = 'pd/platform';

/// [BackgroundGrace] over the `pd/platform` channel (iOS). A missing channel
/// or method, or a platform error, is ignored: iOS then ends the task at its
/// limit, as before.
class ChannelBackgroundGrace implements BackgroundGrace {
  ChannelBackgroundGrace({MethodChannel? channel}) : _ch = channel ?? const MethodChannel(backgroundGraceChannel);

  final MethodChannel _ch;

  @override
  Future<void> end() async {
    try {
      await _ch.invokeMethod<void>('endBackgroundGrace');
    } on MissingPluginException {
      // No grace on this platform.
    } on PlatformException catch (e) {
      debugPrint('background: the grace could not be ended (${e.code})');
    }
  }
}

/// No background grace (Android, widget tests): nothing to end.
class NoBackgroundGrace implements BackgroundGrace {
  const NoBackgroundGrace();

  @override
  Future<void> end() async {}
}

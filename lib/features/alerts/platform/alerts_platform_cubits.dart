// The Android side of alerts (NOTIF-3, NOTIF-4 native).
//
// main.dart starts the wiring once the store and links are up:
//
//   deps.read<AlertsPlatformWiring>();
//
// It sets the `pd/alerts` handlers (taps → [AlertOpenHolder], Allow / Deny →
// [AlertActionAnswerer]), takes a tap that started the app (cold start) and
// sweeps stale "needs you" notifications of an earlier run. It is inert
// while the app is not wired to the saved computers (goldens, gallery,
// other groups' tests) and on iOS ([NoAlertsPlatform], D-15).
//
//   AlertsPlatform        Android: `pd/alerts`; else none
//   AlertOpenHolder       set `.consumer` to open a place
//   AlertAnswerSend       how an answer is sent (null = op on the link)
//   AlertActionAnswerer
//
// The same AlertsPlatform object is W6-A's AlertPoster and W6-C's
// BackgroundService: main.dart says so.
//
// Owner: W6-B (Android notifications).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../app/di/di.dart';
import '../../../data/link/link.dart';
import '../../computers/data/computer.dart' show ComputerStore;
import '../../computers/ui/wiring.dart';
import '../../sessions/data/cubits.dart';
import '../../sessions/data/link_port.dart' show SessionLink;
import 'alerts_channel.dart';
import 'notification_actions.dart';
import 'open_from_notification.dart';
import 'stale_alerts.dart';

export 'alerts_channel.dart';
export 'notification_actions.dart' show AlertActionAnswerer;
export 'open_from_notification.dart' show AlertOpenHolder, AlertOpenTarget;
export 'stale_alerts.dart' show StaleAlertSweeper;

/// Whether this platform has system notifications from Dart: Android only
/// (iOS: in-app banners only, D-15).
class AlertsPlatformSupported extends Held<bool> {
  const AlertsPlatformSupported(super.it);
}

/// Whether [computer] is saved in [store] (null store: nothing is).
bool Function(String computer) _pairedIn(ComputerStore? store) =>
    (computer) => store?.all.any((c) => c.id == computer) ?? false;

/// How an Allow / Deny answer is sent; null = `ui_allow` / `ui_deny` on the
/// link. The integrator may point it at W6-A's `AlertCenter.answer` (which
/// also closes the banner).
class AlertAnswerSend extends Held<bool Function(AlertActionRequest r)?> {
  const AlertAnswerSend(super.it);
}

/// Connects `pd/alerts` to the holder and the answerer; takes the tap that
/// started the app; sweeps stale notifications. Keep it alive from main.dart.
class AlertsPlatformWiring {
  const AlertsPlatformWiring();
}

void registerAlertsPlatform(Deps deps) {
  deps.lazy<AlertsPlatformSupported>((deps) => AlertsPlatformSupported(!kIsWeb && defaultTargetPlatform == TargetPlatform.android));
  // The `pd/alerts` calls (tests override it with FakeAlertsPlatform).
  deps.lazy<AlertsPlatform>((deps) => deps.read<AlertsPlatformSupported>().it ? ChannelAlertsPlatform() : const NoAlertsPlatform());
  // Holds a notification tap until its computer's link is ready (≤ 15 s).
  deps.lazy<AlertOpenHolder>((deps) {
    final hub = deps.read<LinkHub>();
    final SessionLink Function(String) linkOf = deps.read<SessionLinkOf>().it;
    final holder = AlertOpenHolder(
      linkOf: linkOf,
      isPaired: _pairedIn(deps.read<ComputerStoreSeam>().it),
      retry: hub.retryNow,
    );
    deps.onClose(holder.dispose);
    return holder;
  });
  deps.lazy<AlertAnswerSend>((deps) => AlertAnswerSend(null));
  // Answers Allow / Deny pressed on a notification.
  deps.lazy<AlertActionAnswerer>((deps) => AlertActionAnswerer(linkOf: deps.read<SessionLinkOf>().it, send: deps.read<AlertAnswerSend>().it));
  deps.lazy<AlertsPlatformWiring>((deps) {
    final store = deps.read<ComputerStoreSeam>().it;
    if (store == null) return const AlertsPlatformWiring();
    final platform = deps.read<AlertsPlatform>();
    final holder = deps.read<AlertOpenHolder>();
    final answerer = deps.read<AlertActionAnswerer>();
    platform.setHandlers(onOpen: holder.request, onAction: answerer.answer);
    deps.onClose(() => platform.setHandlers());
    unawaited(() async {
      final first = await platform.takeOpen();
      if (first != null) holder.request(first);
    }());
    unawaited(
      StaleAlertSweeper(
        platform: platform,
        linkOf: deps.read<SessionLinkOf>().it,
        isPaired: _pairedIn(store),
      ).sweep().catchError((Object e) {
        debugPrint('alerts: sweeping old notifications failed ($e)');
        return const <String>[];
      }),
    );
    return const AlertsPlatformWiring();
  });
}

// Riverpod access to the Android side of alerts (NOTIF-3, NOTIF-4 native).
//
// main.dart keeps the wiring alive once the store and links are up:
//
//   container.read(alertsPlatformWiringProvider);
//
// It sets the `pd/alerts` handlers (taps → [AlertOpenHolder], Allow / Deny →
// [AlertActionAnswerer]), takes a tap that started the app (cold start) and
// sweeps stale "needs you" notifications of an earlier run. It is inert
// while the app is not wired to the saved computers (goldens, gallery,
// other groups' tests) and on iOS ([NoAlertsPlatform], D-15).
//
// Providers:
//   alertsPlatformProvider     AlertsPlatform   (Android: `pd/alerts`; else none)
//   alertOpenHolderProvider    AlertOpenHolder  set `.consumer` to open a place
//   alertAnswerSendProvider    bool Function(AlertActionRequest)?  (null = op on the link)
//   alertActionAnswererProvider AlertActionAnswerer
//   alertsPlatformWiringProvider void
//
// The same AlertsPlatform object is W6-A's AlertPoster and W6-C's
// BackgroundService: the integrator overrides their providers with
// `ref.watch(alertsPlatformProvider)` (see the W6-B report).
//
// Owner: W6-B (Android notifications).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart' show linkHubProvider;
import '../../computers/data/computer.dart' show ComputerStore;
import '../../computers/ui/wiring.dart' show computerStoreSeamProvider;
import '../../sessions/data/link_port.dart' show SessionLink;
import '../../sessions/data/providers.dart' show sessionLinkOfProvider;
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
final alertsPlatformSupportedProvider = Provider<bool>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
);

/// The `pd/alerts` calls (tests override it with FakeAlertsPlatform).
final alertsPlatformProvider = Provider<AlertsPlatform>(
  (ref) => ref.watch(alertsPlatformSupportedProvider) ? ChannelAlertsPlatform() : const NoAlertsPlatform(),
);

/// Whether [computer] is saved in [store] (null store: nothing is).
bool Function(String computer) _pairedIn(ComputerStore? store) =>
    (computer) => store?.all.any((c) => c.id == computer) ?? false;

/// Holds a notification tap until its computer's link is ready (≤ 15 s).
final alertOpenHolderProvider = Provider<AlertOpenHolder>((ref) {
  final hub = ref.watch(linkHubProvider);
  final SessionLink Function(String) linkOf = ref.watch(sessionLinkOfProvider);
  final holder = AlertOpenHolder(
    linkOf: linkOf,
    isPaired: _pairedIn(ref.watch(computerStoreSeamProvider)),
    retry: hub.retryNow,
  );
  ref.onDispose(holder.dispose);
  return holder;
});

/// How an Allow / Deny answer is sent; null = `ui_allow` / `ui_deny` on the
/// link. The integrator may point it at W6-A's `AlertCenter.answer` (which
/// also closes the banner).
final alertAnswerSendProvider = Provider<bool Function(AlertActionRequest r)?>((ref) => null);

/// Answers Allow / Deny pressed on a notification.
final alertActionAnswererProvider = Provider<AlertActionAnswerer>(
  (ref) => AlertActionAnswerer(linkOf: ref.watch(sessionLinkOfProvider), send: ref.watch(alertAnswerSendProvider)),
);

/// Connects `pd/alerts` to the holder and the answerer; takes the tap that
/// started the app; sweeps stale notifications. Keep it alive from main.dart.
final alertsPlatformWiringProvider = Provider<void>((ref) {
  final store = ref.watch(computerStoreSeamProvider);
  if (store == null) return;
  final platform = ref.watch(alertsPlatformProvider);
  final holder = ref.watch(alertOpenHolderProvider);
  final answerer = ref.watch(alertActionAnswererProvider);
  platform.setHandlers(onOpen: holder.request, onAction: answerer.answer);
  ref.onDispose(() => platform.setHandlers());
  unawaited(() async {
    final first = await platform.takeOpen();
    if (first != null) holder.request(first);
  }());
  unawaited(
    StaleAlertSweeper(
      platform: platform,
      linkOf: ref.read(sessionLinkOfProvider),
      isPaired: _pairedIn(store),
    ).sweep().catchError((Object e) {
      debugPrint('alerts: sweeping old notifications failed ($e)');
      return const <String>[];
    }),
  );
});

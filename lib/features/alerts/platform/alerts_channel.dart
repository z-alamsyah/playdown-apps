// The Android side of alerts and the background (NOTIF-3, NOTIF-4 native
// part): the `pd/alerts` method channel, implemented in Kotlin
// (native_wip/W6-B → android/app/src/main/kotlin/.../PdAlertsChannel.kt).
//
// `pd/alerts` is bound to the process's Flutter engine, not to the activity,
// so it keeps working while the app is in the background with no screen
// (D-7: the foreground service keeps the engine and the Dart links alive).
// `pd/platform` (W1-B) is per activity and is gone then; that is why the
// notification and service calls live here.
//
// Dart → Android (arguments in a map):
//   postAlert {key, kind, title, text, publicTitle, publicText, lockVisible,
//              computer, ws, session, root, req, again?}  (AlertPost.toArgs, W6-A)
//                          -> 'posted' | 'visible' | 'off' | 'bad'
//   cancelAlert {key}      -> null
//   cancelAllAlerts        -> null     (the "Watching" notification stays)
//   activeAlerts           -> List<{key, kind}> alerts showing now
//   canPostAlerts          -> bool
//   appVisible             -> bool     (the activity is resumed)
//   service {on, text, count} -> bool  (W6-C BackgroundService.set; false =
//                                       Android refused to start it from the
//                                       background: ask again on resume)
//   serviceRunning         -> bool
//   takeOpen               -> {id, computer, session, ws, root} | null
//
// Android → Dart (calls this side answers):
//   open   {id, computer, session, ws, root}  -> true (handled)
//   action {key, computer, session, req, act} -> bool (the answer was sent;
//                                                Android then removes the
//                                                notification)
//
// Where the channel is missing (iOS per D-15, desktop runs, widget tests)
// every call answers like a phone without notifications.
//
// One object serves the three sides: W6-A posts through it ([AlertPoster]),
// W6-C switches the service through it ([BackgroundService]), and the open /
// action handlers here receive the taps.
//
// Owner: W6-B (Android notifications).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../background/background_service.dart' show BackgroundService;
import '../data/alert_models.dart' show AlertPost;
import '../data/poster.dart' show AlertPoster;

/// The channel name (Kotlin `PdAlertsChannel.CHANNEL`).
const alertsChannelName = 'pd/alerts';

/// What `postAlert` did.
enum PostOutcome {
  posted,

  /// The app is on screen: nothing posted (the in-app banner shows it).
  visible,

  /// Notifications are off for the app (permission or settings).
  off,

  /// No native side, or the arguments were refused.
  unavailable;

  static PostOutcome parse(Object? s) => switch (s) {
    'posted' => posted,
    'visible' => visible,
    'off' => off,
    _ => unavailable,
  };
}

/// An alert notification showing now (`activeAlerts`).
@immutable
class ShownAlert {
  const ShownAlert(this.key, {this.finished = false});

  static ShownAlert? fromMap(Object? m) {
    if (m is! Map || m['key'] is! String || (m['key'] as String).isEmpty) return null;
    return ShownAlert(m['key'] as String, finished: m['kind'] == 'finished');
  }

  /// `"{computer}/{session}"`.
  final String key;

  /// A "finished" alert (else "needs you").
  final bool finished;

  /// The computer id (the key up to the first `/`).
  String get computer {
    final i = key.indexOf('/');
    return i < 0 ? key : key.substring(0, i);
  }

  /// The session row id (the key after the first `/`).
  String get session {
    final i = key.indexOf('/');
    return i < 0 ? '' : key.substring(i + 1);
  }

  @override
  bool operator ==(Object other) => other is ShownAlert && other.key == key && other.finished == finished;

  @override
  int get hashCode => Object.hash(key, finished);

  @override
  String toString() => 'ShownAlert($key${finished ? ', finished' : ''})';
}

/// A tap on an alert notification: open this session.
@immutable
class AlertOpenRequest {
  const AlertOpenRequest({required this.id, required this.computer, this.session = '', this.ws = '', this.root = ''});

  /// Null when [m] has no computer.
  static AlertOpenRequest? fromMap(Object? m) {
    if (m is! Map) return null;
    String s(String k) => m[k] is String ? m[k] as String : '';
    if (s('computer').isEmpty) return null;
    return AlertOpenRequest(id: s('id'), computer: s('computer'), session: s('session'), ws: s('ws'), root: s('root'));
  }

  /// Unique per tap (the same tap can arrive by `open` and by `takeOpen`).
  final String id;
  final String computer;

  /// The desktop's row id; '' = just the computer.
  final String session;

  /// The Playdown window the session is in ('' when unknown).
  final String ws;

  /// The folder's absolute path ('' when unknown).
  final String root;

  Map<String, Object?> toMap() => {'id': id, 'computer': computer, 'session': session, 'ws': ws, 'root': root};

  @override
  bool operator ==(Object other) =>
      other is AlertOpenRequest &&
      other.id == id &&
      other.computer == computer &&
      other.session == session &&
      other.ws == ws &&
      other.root == root;

  @override
  int get hashCode => Object.hash(id, computer, session, ws, root);

  @override
  String toString() => 'AlertOpenRequest($id, $computer/$session, ws=$ws, root=$root)';
}

/// Allow / Deny pressed on a notification.
@immutable
class AlertActionRequest {
  const AlertActionRequest({
    required this.key,
    required this.computer,
    required this.session,
    required this.req,
    required this.act,
  });

  /// Null when a field is missing or [act] is not allow / deny.
  static AlertActionRequest? fromMap(Object? m) {
    if (m is! Map) return null;
    String s(String k) => m[k] is String ? m[k] as String : '';
    final act = s('act');
    if (s('computer').isEmpty || s('session').isEmpty || s('req').isEmpty) return null;
    if (act != 'allow' && act != 'deny') return null;
    return AlertActionRequest(key: s('key'), computer: s('computer'), session: s('session'), req: s('req'), act: act);
  }

  /// The notification key, `"{computer}/{session}"`.
  final String key;
  final String computer;
  final String session;

  /// `pending[].r`: the request the button answers.
  final String req;

  /// 'allow' | 'deny'.
  final String act;

  bool get allow => act == 'allow';

  @override
  bool operator ==(Object other) =>
      other is AlertActionRequest &&
      other.key == key &&
      other.computer == computer &&
      other.session == session &&
      other.req == req &&
      other.act == act;

  @override
  int get hashCode => Object.hash(key, computer, session, req, act);

  @override
  String toString() => 'AlertActionRequest($act, $computer/$session, req=$req)';
}

typedef AlertOpenHandler = void Function(AlertOpenRequest r);
typedef AlertActionHandler = Future<bool> Function(AlertActionRequest r);

/// The Android notification + background service calls.
abstract class AlertsPlatform implements AlertPoster, BackgroundService {
  /// Posts (or replaces) the notification [p.key].
  Future<PostOutcome> postAlert(AlertPost p);

  /// Takes back every alert notification (not the "Watching" one).
  Future<void> cancelAll();

  /// The alert notifications showing now.
  Future<List<ShownAlert>> active();

  /// Whether a notification posted now would show.
  Future<bool> canPost();

  /// Whether the activity is resumed (Android's view of "on screen").
  Future<bool> appVisible();

  /// Whether the foreground service runs now.
  Future<bool> serviceRunning();

  /// The newest notification tap not delivered yet (cold start), or null.
  Future<AlertOpenRequest?> takeOpen();

  /// Who handles taps and button presses (null = nobody: a tap waits for
  /// [takeOpen], a press answers false).
  void setHandlers({AlertOpenHandler? onOpen, AlertActionHandler? onAction});
}

/// [AlertsPlatform] over the `pd/alerts` channel.
class ChannelAlertsPlatform implements AlertsPlatform {
  ChannelAlertsPlatform({MethodChannel? channel}) : _ch = channel ?? const MethodChannel(alertsChannelName);

  final MethodChannel _ch;
  AlertOpenHandler? _onOpen;
  AlertActionHandler? _onAction;
  bool _listening = false;

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('alerts: $method failed (${e.code})');
      return null;
    }
  }

  // ------------------------------------------------------------ AlertPoster

  @override
  Future<void> post(AlertPost p) async {
    await postAlert(p);
  }

  @override
  Future<void> cancel(String key) async {
    if (key.isEmpty) return;
    await _call<void>('cancelAlert', {'key': key});
  }

  // ------------------------------------------------------ BackgroundService

  @override
  Future<bool> set({required bool on, required String text, required int count}) async =>
      await _call<bool>('service', {'on': on, 'text': text, 'count': count}) ?? false;

  // ---------------------------------------------------------------- rest

  @override
  Future<PostOutcome> postAlert(AlertPost p) async => PostOutcome.parse(await _call<String>('postAlert', p.toArgs()));

  @override
  Future<void> cancelAll() => _call<void>('cancelAllAlerts');

  @override
  Future<List<ShownAlert>> active() async {
    final l = await _call<List<Object?>>('activeAlerts');
    return [for (final m in l ?? const <Object?>[]) ?ShownAlert.fromMap(m)];
  }

  @override
  Future<bool> canPost() async => await _call<bool>('canPostAlerts') ?? false;

  @override
  Future<bool> appVisible() async => await _call<bool>('appVisible') ?? false;

  @override
  Future<bool> serviceRunning() async => await _call<bool>('serviceRunning') ?? false;

  @override
  Future<AlertOpenRequest?> takeOpen() async =>
      AlertOpenRequest.fromMap(await _call<Map<Object?, Object?>>('takeOpen'));

  @override
  void setHandlers({AlertOpenHandler? onOpen, AlertActionHandler? onAction}) {
    _onOpen = onOpen;
    _onAction = onAction;
    final want = onOpen != null || onAction != null;
    if (want == _listening) return;
    _listening = want;
    _ch.setMethodCallHandler(want ? _handle : null);
  }

  Future<Object?> _handle(MethodCall call) async {
    switch (call.method) {
      case 'open':
        final h = _onOpen;
        // No handler: Android keeps the tap for takeOpen.
        if (h == null) throw MissingPluginException('no open handler');
        final r = AlertOpenRequest.fromMap(call.arguments);
        if (r != null) h(r);
        return true;
      case 'action':
        final h = _onAction;
        final r = AlertActionRequest.fromMap(call.arguments);
        if (h == null || r == null) return false;
        try {
          return await h(r);
        } catch (e) {
          debugPrint('alerts: answering from a notification failed ($e)');
          return false;
        }
      default:
        throw MissingPluginException('pd/alerts: ${call.method}');
    }
  }
}

/// No system notifications and no service (iOS per D-15, mock mode, tests).
class NoAlertsPlatform implements AlertsPlatform {
  const NoAlertsPlatform();

  @override
  Future<void> post(AlertPost p) async {}

  @override
  Future<void> cancel(String key) async {}

  @override
  Future<bool> set({required bool on, required String text, required int count}) async => !on;

  @override
  Future<PostOutcome> postAlert(AlertPost p) async => PostOutcome.unavailable;

  @override
  Future<void> cancelAll() async {}

  @override
  Future<List<ShownAlert>> active() async => const [];

  @override
  Future<bool> canPost() async => false;

  @override
  Future<bool> appVisible() async => false;

  @override
  Future<bool> serviceRunning() async => false;

  @override
  Future<AlertOpenRequest?> takeOpen() async => null;

  @override
  void setHandlers({AlertOpenHandler? onOpen, AlertActionHandler? onAction}) {}
}

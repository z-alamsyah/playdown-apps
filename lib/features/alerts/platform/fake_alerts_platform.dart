// A scriptable [AlertsPlatform] for tests (W6-A, W6-C and the integrator may
// use it too): records posts, cancels and service switches, and plays taps
// and button presses as Android would.
//
// Owner: W6-B (Android notifications).

import '../data/alert_models.dart' show AlertKind, AlertPost;
import 'alerts_channel.dart';

class FakeAlertsPlatform implements AlertsPlatform {
  FakeAlertsPlatform({this.visible = false, this.notificationsOn = true, this.serviceStartAllowed = true});

  /// The activity is resumed: posts answer [PostOutcome.visible].
  bool visible;

  /// Permission + app notifications on.
  bool notificationsOn;

  /// Android lets the service start (false = refused from the background).
  bool serviceStartAllowed;

  /// Every post, in order.
  final List<AlertPost> posts = [];

  /// Keys cancelled, in order.
  final List<String> cancels = [];

  /// Every `service` call: (on, text, count).
  final List<(bool, String, int)> serviceCalls = [];

  /// What shows now, by key.
  final Map<String, AlertPost> showing = {};

  bool serviceOn = false;
  String serviceText = '';

  /// The tap Android keeps for [takeOpen].
  AlertOpenRequest? pendingOpen;

  AlertOpenHandler? onOpen;
  AlertActionHandler? onAction;
  int _seq = 0;

  @override
  Future<void> post(AlertPost p) async {
    await postAlert(p);
  }

  @override
  Future<PostOutcome> postAlert(AlertPost p) async {
    posts.add(p);
    if (p.key.isEmpty) return PostOutcome.unavailable;
    if (visible) return PostOutcome.visible;
    if (!notificationsOn) return PostOutcome.off;
    showing[p.key] = p;
    return PostOutcome.posted;
  }

  @override
  Future<void> cancel(String key) async {
    cancels.add(key);
    showing.remove(key);
  }

  @override
  Future<void> cancelAll() async {
    for (final k in showing.keys.toList()) {
      await cancel(k);
    }
  }

  @override
  Future<List<ShownAlert>> active() async => [
    for (final p in showing.values) ShownAlert(p.key, finished: p.kind == AlertKind.finished),
  ];

  @override
  Future<bool> canPost() async => notificationsOn;

  @override
  Future<bool> appVisible() async => visible;

  @override
  Future<bool> set({required bool on, required String text, required int count}) async {
    serviceCalls.add((on, text, count));
    if (!on) {
      serviceOn = false;
      return true;
    }
    if (!serviceOn && !serviceStartAllowed) return false;
    serviceOn = true;
    serviceText = text;
    return true;
  }

  @override
  Future<bool> serviceRunning() async => serviceOn;

  @override
  Future<AlertOpenRequest?> takeOpen() async {
    final r = pendingOpen;
    pendingOpen = null;
    return r;
  }

  @override
  void setHandlers({AlertOpenHandler? onOpen, AlertActionHandler? onAction}) {
    this.onOpen = onOpen;
    this.onAction = onAction;
  }

  /// A tap on the notification of [computer]/[session], as MainActivity
  /// hands it on: told at once when a handler listens, else kept for
  /// [takeOpen]. Returns the request.
  AlertOpenRequest tap(String computer, {String session = '', String ws = '', String root = ''}) {
    final r = AlertOpenRequest(id: 't${++_seq}', computer: computer, session: session, ws: ws, root: root);
    pendingOpen = r;
    final h = onOpen;
    if (h != null) {
      h(r);
      pendingOpen = null;
    }
    return r;
  }

  /// Allow / Deny pressed, as PdActionReceiver hands it on. Returns whether
  /// Dart sent the answer; like Android, the notification goes when it did.
  Future<bool> press(AlertActionRequest r) async {
    final h = onAction;
    if (h == null) return false;
    final sent = await h(r);
    if (sent) showing.remove(r.key);
    return sent;
  }
}

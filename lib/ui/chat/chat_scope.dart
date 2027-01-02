// What the pieces of one live chat share (the Tauri app's ChatCtx): which
// cards are open, the answers picked on a question card, the reason typed
// for a No, when running workflows started on this phone's clock, the 1 s
// tick their durations count on, the "Copied" mark and the short message in
// the status bar. Plus the calls into the chat engine (steps, pictures).
//
// Rows are built once per turn version and cached by the list, so they do
// not get this through their constructor: they read it from [ChatScope] and
// listen to it themselves. A change (opening a card) rebuilds that card
// only, never the turn row around it.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../data/sync/clock.dart';
import '../../data/sync/models.dart';

/// A message that was held: what its menu is about.
class ChatPress {
  const ChatPress({required this.at, this.mine = false, this.turnKey = '', this.text = '', this.link, this.send, this.copyKey = ''});

  /// Where, on the screen.
  final Offset at;

  /// Your message; else Claude's reply.
  final bool mine;

  /// The turn's `k` ('' while it has no turn).
  final String turnKey;

  /// What "Copy message" copies ('' = nothing to copy).
  final String text;

  /// The link or path under the finger.
  final String? link;

  /// Your message while the chat does not show it yet.
  final PendingSend? send;

  /// Where the ✓ shows after a copy.
  final String copyKey;
}

class ChatUiState extends ChangeNotifier {
  ChatUiState({this.clock = const SyncClock()}) : _tick = _Ticker(clock);

  final SyncClock clock;

  // ---- calls into the chat (set by the screen; absent in a bare list) ----

  /// Ask for every step of a workflow agent ([ChatSync.loadSteps]).
  void Function(String tool, String agent, {int? tc, bool again})? onLoadSteps;

  /// The full picture [n] of turn [k] ([ChatSync.loadPicture]).
  Future<Uint8List> Function(String k, int n)? onLoadPicture;

  /// Bring the rows left out of turn [ix] ([ChatSync.loadWhole]). False: it
  /// did not work.
  Future<bool> Function(int ix)? onLoadWhole;

  /// All of a reply whose message is copied, by its `copyKey`: [text] is what
  /// is here of it. Null: the rest could not be loaded.
  Future<String?> Function(String copyKey, String text)? onWholeReply;

  /// A link tapped in a message.
  void Function(String url)? onOpenLink;

  /// A message was held.
  void Function(BuildContext context, ChatPress press)? onPress;

  /// The link or path the finger went down on (null = none), for [onPress].
  String? pressedLink;

  /// Your messages on screen (or near it), by the `ix` of their turn.
  final Map<String, BuildContext> bubbles = {};

  /// Who the chat is with.
  String agent = 'Claude';

  /// Connected to the computer (step requests can go).
  bool Function() isOnline = _yes;
  static bool _yes() => true;

  // ---- open / closed cards ----

  // `key` = opened by hand, `!key` = closed by hand; otherwise the default.
  final Set<String> _opened = {};

  bool isOpen(String key, bool dflt) => _opened.contains(key)
      ? true
      : _opened.contains('!$key')
      ? false
      : dflt;

  /// Turns [key] the other way ([now] = whether it is open now).
  void flip(String key, bool now) {
    if (now) {
      _opened
        ..remove(key)
        ..add('!$key');
    } else {
      _opened
        ..add(key)
        ..remove('!$key');
    }
    notifyListeners();
  }

  // ---- your long messages ([ChatLook.fold]) ----

  /// Folds or unfolds a message ([change]) with its top where it is, or in
  /// view if [show] (set by the list).
  void Function(BuildContext context, VoidCallback change, {required bool show})? keepTop;

  /// Words are selected: a click lets go of them and does nothing else.
  bool Function()? hasSelection;

  bool _unfolded = false;

  /// All of them are open (while words are looked for).
  bool get unfolded => _unfolded;
  set unfolded(bool on) {
    if (on == _unfolded) return;
    _unfolded = on;
    notifyListeners();
  }

  // ---- question cards ----

  final Map<String, List<String>> _picks = {};

  /// Labels picked for question [q] of request [req].
  List<String> picks(String req, int q) => _picks['$req:$q'] ?? const [];

  /// A tap on an answer: one answer replaces the pick, [multi] adds / removes.
  void pick(String req, int q, String label, {required bool multi}) {
    final k = '$req:$q';
    final cur = _picks[k] ?? const <String>[];
    _picks[k] = multi
        ? (cur.contains(label) ? [for (final l in cur) if (l != label) l] : [...cur, label])
        : [label];
    notifyListeners();
  }

  // ---- permission cards: the reason for a No ----

  final Map<String, TextEditingController> _reasons = {};

  TextEditingController reasonFor(String req) => _reasons.putIfAbsent(req, TextEditingController.new);

  /// Forgets what was typed for requests that are no longer pending.
  void keepRequests(Iterable<String> reqs) {
    final live = reqs.toSet();
    for (final k in _reasons.keys.where((k) => !live.contains(k)).toList()) {
      final c = _reasons.remove(k)!;
      // A field may still show it during this frame.
      SchedulerBinding.instance.addPostFrameCallback((_) => c.dispose());
    }
    _picks.removeWhere((k, _) => !live.contains(k.substring(0, k.lastIndexOf(':'))));
  }

  // ---- running durations ----

  final Map<String, DateTime> _starts = {};
  final Map<String, int> _seenEl = {};

  /// When something that has run for [el] ms started, on this phone's clock
  /// (null when not running). Playdown sends how long, not since when (the
  /// clocks may differ); each new `el` gives an estimate and the earliest is
  /// kept (ctx.svelte.ts `startOf`).
  DateTime? started(String key, int? el) {
    if (el == null || el <= 0) return null;
    final prev = _starts[key];
    if (_seenEl[key] != el || prev == null) {
      _seenEl[key] = el;
      final e = clock.now().subtract(Duration(milliseconds: el));
      _starts[key] = prev == null || e.isBefore(prev) ? e : prev;
    }
    return _starts[key];
  }

  final _Ticker _tick;

  /// The clock running durations count on: a new value every second while
  /// someone listens.
  ValueListenable<DateTime> get ticks => _tick;

  // ---- copy mark ----

  final ValueNotifier<String?> copied = ValueNotifier(null);
  Timer? _copiedTimer;

  /// Shows ✓ by the time of turn [key] for 1.5 s.
  void markCopied(String key) {
    _copiedTimer?.cancel();
    copied.value = key;
    _copiedTimer = clock.timer(const Duration(milliseconds: 1500), () => copied.value = null);
  }

  // ---- the status bar's short message ----

  final ValueNotifier<String?> flash = ValueNotifier(null);
  Timer? _flashTimer;

  /// Shows [message] in the status bar for 3.5 s (PhoneChat.svelte `flash`).
  void showFlash(String message) {
    _flashTimer?.cancel();
    flash.value = message;
    _flashTimer = clock.timer(const Duration(milliseconds: 3500), () => flash.value = null);
  }

  bool _disposed = false;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _copiedTimer?.cancel();
    _flashTimer?.cancel();
    _tick.dispose();
    copied.dispose();
    flash.dispose();
    for (final c in _reasons.values) {
      c.dispose();
    }
    _reasons.clear();
    super.dispose();
  }
}

/// A 1 s tick that runs only while listened to.
class _Ticker extends ChangeNotifier implements ValueListenable<DateTime> {
  _Ticker(this.clock) : _value = clock.now();

  final SyncClock clock;
  DateTime _value;
  Timer? _timer;
  int _listeners = 0;

  @override
  DateTime get value => _listeners > 0 ? _value : clock.now();

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    if (_listeners++ == 0) {
      _value = clock.now();
      _timer = clock.periodic(const Duration(seconds: 1), () {
        _value = clock.now();
        notifyListeners();
      });
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (--_listeners == 0) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// Gives the rows of one chat its [ChatUiState] (stable: never notifies by
/// itself; widgets listen to the state).
class ChatScope extends InheritedWidget {
  const ChatScope({super.key, required this.ui, required super.child});

  final ChatUiState ui;

  /// The nearest state, or null in a list without one.
  static ChatUiState? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ChatScope>()?.ui;

  /// The nearest state without depending on it (for event handlers).
  static ChatUiState? read(BuildContext context) => context.getInheritedWidgetOfExactType<ChatScope>()?.ui;

  @override
  bool updateShouldNotify(ChatScope old) => old.ui != ui;
}

/// The workflow agent steps of the chat ([ChatView.steps] / [ChatView.stepAsks]):
/// only the agent rows depend on it, so a new answer rebuilds those only.
class ChatStepsScope extends InheritedWidget {
  const ChatStepsScope({super.key, required this.steps, required this.asks, required super.child});

  final Map<String, ChatSteps> steps;
  final Map<String, StepsAsk> asks;

  static ChatStepsScope? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ChatStepsScope>();

  @override
  bool updateShouldNotify(ChatStepsScope old) => !identical(old.steps, steps) || !identical(old.asks, asks);
}

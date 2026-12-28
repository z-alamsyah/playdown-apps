// Chat sync v2, the phone's part (docs/CHAT_SYNC.md section 5): one engine per
// open chat.
//
// - Open: the newest 50 turns come from the phone's own store, then
//   `ui_attach v:2` with `have` asks only for what is missing.
// - Merge (`ui`, `ui_page`): every turn goes to its `ix`; an equal `h` is
//   skipped, another `h` replaces, `ix >= n` is dropped (rewind / fork).
//   After a `ui` event, `win` is checked against what is held and a missing or
//   different turn asks again (at most once per 2 s). Never "clear and reload".
// - The view is one contiguous run of turns ending at the newest one: a turn
//   that would leave a gap waits off screen until the gap is filled.
// - Older turns: from the store first, else `ui_page before=<lowest>`; one
//   request at a time.
// - Stored turns below what the computer confirmed this session (its window,
//   or pages) are shown at once and checked with a `ui_page` + `have` in the
//   background (addendum: hashes change after a desktop restart, and a rewind
//   while no phone watched leaves stale turns). Only what changed is replaced.
// - Instant send: a local message with a `cid` until the turn with that `cid`
//   arrives (removed in the same view that adds the turn), an answer says it
//   was not sent, or 20 s pass. It is kept in the store until then, so one
//   that was not sent is still there (with its Retry) after the app was closed.
// - In parts (companion proto 10, `first` in `ui_attach`): the newest 10 turns
//   come first, then 20 and 20 up to the newest 50, then 20 at a time when
//   scrolling up. A very long turn comes without its first rows (`cut`) until
//   it is opened ([ChatSync.loadWhole]), and of a change only what changed
//   (`p`, steps.dart) on top of the version held here (`b`). One that does not
//   fit is left out: `win` then differs, and the turn is asked for again.
// - Old desktop (turns without `h`, no `win`): the whole window replaces the
//   turns as before (offset / from), paging off.
//
// - Parked: a chat no screen shows is told so to the computer (`ui_detach`)
//   and keeps its newest turns, so going back is instant and only what is new
//   is asked for. Turns far above the end are let go ([ChatSync.letGo]); they
//   come back from the store.
//
// Pure Dart: the link and the store are passed in, so tests run it with a
// fake link and an in-memory database.

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'clock.dart';
import 'debug.dart';
import 'models.dart';
import 'steps.dart';
import 'store.dart';

/// What the engine needs from a computer's link (PdLink implements it).
abstract interface class ChatLink {
  bool get online;

  /// The computer cannot be reached: an attempt to connect failed (event
  /// `offline`), not just a connection that is on its way.
  bool get offline;

  /// Companion protocol from `hello` (0 until it says): 3 has `ui_page`.
  int get proto;
  bool get viewOnly;

  /// Sends one op; false when not connected.
  bool send(Json obj);

  /// Calls [fn] for every event named [ev] (`ui`, `ui_page`, `ui_ack`,
  /// `hello`, and `open` / `close` / `offline` for the link itself). Returns the unsubscriber.
  void Function() on(String ev, void Function(Json ev) fn);
}

/// How long [chars] of a message may take to go up: about 25 KB a second is
/// the slowest that is waited for.
Duration uploadTime(int chars) => Duration(milliseconds: chars * 1000 ~/ (25 * 1024));

/// 32-bit FNV-1a over UTF-16 code units, base 36 (the desktop's turn hash).
/// The phone only uses it for turns from an old desktop, which has none.
String fnv1a36(String s) {
  var h = 0x811c9dc5;
  for (final cu in s.codeUnits) {
    h ^= cu;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(36);
}

bool _sameJson(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (!_sameJson(e.value, b[e.key]) || (e.value == null && !b.containsKey(e.key))) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// The turn [t] with every row that [old] has the same as [old]'s object: the
/// computer sends a whole turn for each new word, and a row that is the same
/// object is not parsed or built again.
Json _withRowsOf(SyncTurn? old, Map<dynamic, dynamic> t) {
  final json = Map<String, dynamic>.from(t);
  final was = old?.json['rows'], now = json['rows'];
  if (was is List && now is List) {
    // Rows are counted from the first of the turn, also when some were left out.
    final by = (json['cut'] is int ? json['cut'] as int : 0) - old!.cut;
    json['rows'] = [
      for (var i = 0; i < now.length; i++)
        i + by >= 0 && i + by < was.length && _sameJson(was[i + by], now[i]) ? was[i + by] : now[i],
    ];
  }
  return json;
}

final Random _secure = Random.secure();
const _cidChars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

/// A new message id: 22 random url-safe characters (desktop accepts
/// `[A-Za-z0-9._:-]{1,64}`).
String newCid([Random? r]) {
  final rnd = r ?? _secure;
  return String.fromCharCodes(List.generate(22, (_) => _cidChars.codeUnitAt(rnd.nextInt(_cidChars.length))));
}

class ChatSync {
  ChatSync({
    required this.link,
    required Future<ChatStore> store,
    required this.computer,
    required this.rowId,
    this.clock = const SyncClock(),
    this.random,
    bool unseen = false,
  }) : _unseen = unseen,
       _storeF = store,
       _key = ChatKeys.row(computer, rowId) {
    _view = ChatView(chat: _key, connected: link.online);
  }

  /// The newest turns a chat opens with, in steps: [first], then [pageSize]
  /// at a time. Older ones come [pageSize] at a time when scrolling up.
  static const window = 50;
  static const first = 10;
  static const pageSize = 20;
  static const reaskEvery = Duration(seconds: 2);
  static const sendTimeout = Duration(seconds: 20);

  /// A message with files whose connection broke this often while it went up
  /// waits for Retry: it would start over for ever.
  static const uploadTries = 3;
  static const pageTimeout = Duration(seconds: 10);

  /// A turn still being written goes to the store at most this often (each
  /// update is the whole turn, 4 a second), and once it is done.
  static const keepLiveEvery = Duration(seconds: 5);

  /// [ChatView.fetching] ends after this long without an answer (the chat may
  /// be gone there).
  static const fetchTimeout = Duration(seconds: 12);

  /// `ui_steps`: asked again at most this often, at most [stepsTries] times
  /// (the answer is lost when a companion falls behind).
  static const stepsEvery = Duration(seconds: 4);
  static const stepsTries = 3;

  /// `ui_pic`: asked again after [picRetry], given up after [picTimeout].
  static const picRetry = Duration(seconds: 5);
  static const picTimeout = Duration(seconds: 10);

  /// Set by the list that shows the chat: lets go of turns when it can.
  bool Function()? onTight;

  /// `ui_deny` reasons are cut to this many characters (desktop limit).
  static const maxDenyMessage = 2000;

  final ChatLink link;
  final String computer;

  /// The desktop's id for the chat (`id` in every op and event).
  final String rowId;
  final SyncClock clock;
  final Future<ChatStore> _storeF;

  /// Source of message ids (tests pass a seeded one).
  final Random? random;

  /// Only brought to this device; nobody has looked at it yet.
  bool _unseen;

  ChatStore? _store;
  String _key;
  final _views = StreamController<ChatView>.broadcast();
  late ChatView _view;
  final List<void Function()> _offs = [];
  final List<(String, Json)> _early = [];
  bool _opened = false;
  bool _loaded = false;
  bool _closed = false;
  bool _parked = false;

  // What is held: every turn known in memory, by ix. The view is the run that
  // ends at the newest one and goes down to `_viewLo` (or the first gap).
  final SplayTreeMap<int, SyncTurn> _held = SplayTreeMap();
  int? _viewLo;

  /// Turns being written that the store does not have in this version.
  final Map<int, SyncTurn> _unkept = {};
  Timer? _keepTimer;
  int? _n;
  Json? _meta;
  String _metaSig = 'null';
  List<Json> _pending = const [];
  String _pendSig = '[]';
  List<dynamic>? _cmds;
  String _cmdsSig = '';
  List<SlashCommand> _commands = const [];

  // Workflow agent steps (`ui_steps`), by "<tool>:<agent>".
  Map<String, ChatSteps> _steps = const {};
  Map<String, StepsAsk> _stepAsks = const {};
  final Map<String, Timer> _stepTimers = {};

  // Full pictures on their way (`ui_pic`), by "<turn key>:<n>".
  final Map<String, _PicAsk> _pics = {};
  bool _seen = false;
  bool _legacy = false;
  bool _connected = false;
  bool _fetching = false;
  Timer? _fetchTimer;

  // Old desktop: partial updates only fit after a whole window.
  bool _v1Wait = true;
  int _v1Offset = 0;

  // Asking again when `win` shows something missing.
  DateTime? _lastAsk;
  Timer? _askTimer;
  List<dynamic>? _lastWin;

  // Older turns.
  bool _storeBusy = false;

  /// The newest turns are still being read from the store, step by step.
  bool _stepping = false;

  /// Turns from here on are asked for by themselves after opening (null: done).
  int? _warmTo;

  /// The lowest turn in the computer's last `win`.
  int? _winLo;

  /// Turns asked for with all their rows, by ix.
  final Map<int, _WholeAsk> _wholes = {};
  bool _storeExhausted = false;
  int? _pageBefore;

  /// Turns the page on its way asks for (a check asks only for what is shown).
  int _pageN = pageSize;
  int _pageTries = 0;
  Timer? _pageTimer;
  DateTime? _pageSent;

  /// The page on its way extends the view (a spinner shows); otherwise it
  /// only checks stored turns that are already shown.
  bool _pageShows = false;

  /// Older turns were asked for while a check was on its way: asked once it ends.
  bool _wantOlder = false;

  /// Every held turn at or above this ix is as the computer has it, as far as
  /// this session knows (its window matched, or a page covered it). Null until
  /// the computer answered since the link (re)opened.
  int? _freshLo;

  // Messages typed here that have no turn yet.
  List<PendingSend> _sends = const [];

  /// Old desktop: user turns that already confirmed a message.
  final Set<int> _claimed = {};
  final Map<String, Timer> _sendTimers = {};
  final Map<String, int> _broke = {}; // connections lost while it went up

  /// The current view; [views] gives every change after it.
  ChatView get view => _view;

  /// A new value only when something a screen draws changed.
  Stream<ChatView> get views => _views.stream;

  /// Store key in use (changes once the Claude session id is known).
  String get chatKey => _key;

  bool get closed => _closed;

  /// Kept, but not followed: no screen shows it.
  bool get parked => _parked;

  /// Messages still on their way (the hub keeps the engine while there are).
  /// One that failed is in the store; without a store it stays for its Retry.
  bool get hasUnsent => _sends.any((s) => s.state != SendState.failed || (_store == null && s.why == 'offline'));

  bool get _canPage => !_legacy && link.proto >= 3;

  /// The companion sends chats in parts.
  bool get _parts => link.proto >= 10;

  // ---- open / close ----

  /// Reads the phone's copy, shows it, then asks the computer for the rest.
  Future<void> open() async {
    if (_opened || _closed) return;
    _opened = true;
    _connected = link.online;
    _offs.addAll([
      link.on('ui', (e) => _early.isEmpty && _loaded ? _onUi(e) : _buffer('ui', e)),
      link.on('ui_page', (e) => _early.isEmpty && _loaded ? _onPage(e) : _buffer('ui_page', e)),
      link.on('ui_ack', _onAck),
      link.on('upload', _onUpload),
      link.on('ui_steps', _onSteps),
      link.on('ui_pic', _onPic),
      link.on('open', (_) => _onOpen()),
      link.on('close', (_) => _onClose()),
      link.on('offline', (_) => _onOffline()),
      link.on('hello', (_) => _emit()),
    ]);
    final t0 = clock.now();
    try {
      final store = _store = await _storeF;
      if (_closed) return;
      final found = await store.findChat(computer, rowId);
      if (_closed) return;
      if (found != null) {
        _key = found.chat;
        _n = found.n;
        _setMeta(found.meta, persist: false);
        final rows = await store.newest(_key, limit: first);
        if (_closed) return;
        // Only the run that ends at the newest stored turn: a gap below it is
        // filled from the store or the computer when scrolling up.
        for (var i = rows.length - 1; i >= 0; i--) {
          if (i < rows.length - 1 && rows[i].ix != rows[i + 1].ix - 1) break;
          _held[rows[i].ix] = rows[i];
          _viewLo = rows[i].ix;
        }
        _stepping = _held.length == first && _viewLo! > 0;
      }
      store.saveChat(_key, computer: computer, rid: rowId, opened: !_unseen);
      if (!_unseen) store.touch(_key);
      for (final s in _sends) {
        store.saveSend(_key, s); // typed before the store was open
      }
      _addKept(await store.sends(_key));
      if (_closed) return;
    } catch (_) {
      // No store (it could not be opened or read): the chat still works from
      // the computer, it is just not kept.
      _store = null;
      _stepping = false;
      if (_closed) return;
    }
    _loaded = true;
    syncLog(() => 'store-read $rowId held=${_held.length} lo=$_viewLo n=$_n ms=${clock.now().difference(t0).inMilliseconds}');
    _emit();
    final early = List.of(_early);
    _early.clear();
    for (final (name, e) in early) {
      name == 'ui' ? _onUi(e) : _onPage(e);
    }
    if (link.online && !_parked) _fetch();
    if (!_stepping) return;
    while (_stepping && _held.length < window) {
      if (!await _step()) break;
    }
    _stepping = false;
    if (_closed || _parked) return;
    // An older companion answers with everything from the first turn missing
    // in `have`: it was not asked before that is complete.
    if (link.online && !_parts) _attach();
    _maybeValidate();
  }

  /// Shows the next older turns of the store. False when there are none.
  Future<bool> _step() async {
    final store = _store, lo = _viewLo, key = _key;
    if (store == null || lo == null || lo <= 0) return false;
    List<SyncTurn> rows;
    try {
      rows = await store.before(key, lo, limit: pageSize);
    } catch (_) {
      return false;
    }
    if (_closed || _parked || key != _key || _viewLo != lo || !_held.containsKey(lo)) return false;
    var at = lo;
    for (final t in rows.reversed) {
      if (t.ix != at - 1) break;
      _held.putIfAbsent(t.ix, () => t);
      at = t.ix;
    }
    if (at == lo) return false;
    _viewLo = at;
    _emit();
    return at > 0;
  }

  /// Messages of an earlier run that were not sent: above those typed since.
  void _addKept(List<PendingSend> kept) {
    final here = {for (final s in _sends) s.cid};
    final add = [
      for (final s in kept)
        if (!here.contains(s.cid)) s,
    ];
    if (add.isNotEmpty) _sends = List.unmodifiable([...add, ..._sends]);
  }

  /// Asks for what is new since the link opened, and says so until the answer.
  void _fetch() {
    _fetching = true;
    _warmTo = _parts ? -1 : null; // known with the answer
    _fetchTimer?.cancel();
    _fetchTimer = clock.timer(fetchTimeout, () {
      if (_closed) return;
      _fetched();
      _emit();
    });
    _attach();
    _emit();
  }

  void _fetched() {
    _fetching = false;
    _fetchTimer?.cancel();
    _fetchTimer = null;
  }

  /// No screen shows the chat: the computer stops sending it, and only its
  /// newest turns stay (all of them without [trim]: the list is still there).
  void park({bool trim = true}) {
    if (_closed || _parked) return;
    _parked = true;
    _keepLive();
    _askTimer?.cancel();
    _askTimer = null;
    _fetched();
    _pageTimer?.cancel();
    _pageTimer = null;
    _pageBefore = null;
    _pageShows = false;
    _wantOlder = false;
    _warmTo = null;
    _dropWholes();
    // What the computer has may change unseen from here on.
    _freshLo = null;
    if (_opened && link.online) link.send({'op': 'ui_detach', 'id': rowId});
    if (trim) letGo(keep: window);
    _emit();
  }

  /// A screen shows it again.
  void resume() {
    if (_closed || !_parked) return;
    _parked = false;
    _connected = link.online;
    _v1Wait = true;
    _store?.touch(_key);
    if (_loaded && link.online) _fetch();
    _emit();
  }

  /// Turns far above the end leave memory; scrolling up reads them from the
  /// store again. The newest [keep] stay, and all from [from] on (what a list
  /// must not lose). False when there was nothing to let go.
  bool letGo({required int keep, int? from}) {
    final top = _held.lastKey();
    // Without a copy they would have to come over the network again.
    if (!_loaded || _closed || _store == null || _legacy || top == null) return false;
    if (_storeBusy || _stepping || _pageBefore != null || _wantOlder) return false;
    var lo = top - keep + 1;
    if (from != null) lo = min(lo, from);
    if (_held.firstKey()! >= lo) return false;
    _held.removeWhere((ix, _) => ix < lo);
    _warmTo = null;
    _viewLo = max(_viewLo ?? lo, lo);
    _storeExhausted = false;
    final f = _freshLo;
    if (f != null && f < lo) _freshLo = lo;
    _emit();
    return true;
  }

  Future<void> close() async {
    if (_closed) return;
    _keepLive();
    _closed = true;
    for (final off in _offs) {
      off();
    }
    _offs.clear();
    if (_settle?.isCompleted == false) _settle!.complete();
    _askTimer?.cancel();
    _fetchTimer?.cancel();
    _pageTimer?.cancel();
    for (final t in _sendTimers.values) {
      t.cancel();
    }
    _sendTimers.clear();
    for (final t in _stepTimers.values) {
      t.cancel();
    }
    _stepTimers.clear();
    for (final p in _pics.values) {
      p.fail(const PictureError('closed'));
    }
    _pics.clear();
    _dropWholes();
    if (_opened && !_parked && link.online) link.send({'op': 'ui_detach', 'id': rowId});
    await _views.close();
  }

  /// A screen shows it: from now on it counts as opened.
  void seen() {
    if (!_unseen) return;
    _unseen = false;
    if (_loaded) _store?.touch(_key);
  }

  bool get unseen => _unseen;

  /// The newest [window] turns are here, as the computer has them.
  bool get settled {
    if (!_loaded || _closed || !_seen || _fetching || _stepping || !_connected || _pageBefore != null) return false;
    if (!_canPage) return true;
    final fresh = _freshLo;
    return fresh != null && (fresh <= 0 || _warmTo == null);
  }

  Completer<void>? _settle;

  /// Waits for [settled]; false when that took longer than [limit].
  Future<bool> whenSettled(Duration limit) async {
    if (settled) return true;
    final c = _settle ??= Completer<void>();
    final t = clock.timer(limit, () {
      if (!c.isCompleted) c.complete();
    });
    await c.future;
    t.cancel();
    if (identical(_settle, c)) _settle = null;
    return settled;
  }

  void _checkSettled() {
    final c = _settle;
    if (c != null && !c.isCompleted && settled) c.complete();
  }

  /// Ask the computer again for whatever this copy lacks.
  void resync() {
    if (_loaded && !_closed && !_parked) _attach();
  }

  // ---- older turns ----

  /// Loads the next older turns: from what is held, the store, or the computer.
  Future<void> loadOlder() async {
    if (!_loaded || _closed || _storeBusy || _stepping || _pageShows || _wantOlder) return;
    final lo = _view.lowestIx;
    if (lo == null || lo <= 0) return;
    final floor = max(0, lo - pageSize);
    // 1. Already in memory (a page another phone asked for, or past a gap).
    if (_held.containsKey(lo - 1)) {
      _viewLo = min(_viewLo ?? floor, floor);
      _emit();
      _maybeValidate();
      return;
    }
    // 2. The store (shown at once; checked with the computer afterwards).
    final store = _store;
    if (store != null && !_storeExhausted) {
      _storeBusy = true;
      final key = _key;
      List<SyncTurn> rows;
      try {
        rows = await store.before(key, lo, limit: pageSize);
      } catch (_) {
        rows = const [];
      } finally {
        _storeBusy = false;
      }
      if (_closed) return;
      if (key == _key) {
        for (final t in rows) {
          _held.putIfAbsent(t.ix, () => t);
        }
      }
      if (_held.containsKey(lo - 1)) {
        _viewLo = min(_viewLo ?? floor, floor);
        _emit();
        _maybeValidate();
        return;
      }
      _storeExhausted = true;
    }
    // 3. The computer.
    if (!_canPage) {
      _emit();
      return;
    }
    if (_pageBefore != null) {
      // A check of stored turns is on its way: ask right after it.
      _wantOlder = true;
      _emit();
      return;
    }
    _pageBefore = lo;
    _pageN = pageSize;
    _pageShows = true;
    _pageTries = 0;
    _sendPage();
    _emit();
  }

  /// Checks shown turns that came from the store (below [_freshLo]) with a
  /// page that leaves out every turn the computer has the same: usually an
  /// empty answer. One page at a time, from the top down.
  ///
  /// After opening in parts it goes on like this to the newest [window] turns,
  /// whether they are held here or not.
  void _maybeValidate() {
    if (_closed || _parked || _stepping || !_canPage || !link.online || _pageBefore != null) return;
    final fresh = _freshLo, shown = _view.lowestIx;
    if (fresh == null || shown == null || fresh <= 0) return;
    var warm = _warmTo;
    if (warm != null && warm < 0) warm = _warmTo = max(0, (_n ?? 0) - window);
    if (warm != null && fresh <= warm) warm = _warmTo = null;
    final lo = min(shown, warm ?? shown);
    if (fresh <= lo) return;
    _pageBefore = fresh;
    _pageN = min(pageSize, fresh - lo);
    _pageShows = false;
    _pageTries = 0;
    _sendPage();
  }

  void _sendPage() {
    final before = _pageBefore;
    if (before == null || !link.online) return;
    final have = <List<Object>>[
      for (final t in _held.values)
        if (t.ix < before && t.ix >= before - _pageN) _pair(t),
    ];
    link.send({'op': 'ui_page', 'id': rowId, 'before': before, 'n': _pageN, 'have': have});
    _pageSent = clock.now();
    syncLog(() => 'page-ask $rowId before=$before have=${have.length} ${_pageShows ? 'load' : 'check'}');
    _pageTimer?.cancel();
    _pageTimer = clock.timer(pageTimeout, () {
      _pageTimer = null;
      if (_pageBefore == null || _closed) return;
      // Pages are not replayed when a companion falls behind: ask once more.
      if (++_pageTries < 2 && link.online) {
        _sendPage();
      } else {
        _pageBefore = null;
        _pageShows = false;
        _emit();
        _afterPage();
      }
    });
  }

  // ---- very long turns ----

  /// Brings the rows that were left out of turn [ix]. True once it has them.
  Future<bool> loadWhole(int ix) {
    final t = _held[ix];
    if (t == null || _closed) return Future.value(false);
    if (t.cut == 0) return Future.value(true);
    final have = _wholes[ix];
    if (have != null) return have.done.future;
    if (!_canPage || !link.send({'op': 'ui_page', 'id': rowId, 'before': ix + 1, 'n': 1, 'have': const [], 'whole': true})) {
      return Future.value(false);
    }
    final ask = _wholes[ix] = _WholeAsk();
    ask.timeout = clock.timer(pageTimeout, () => _endWhole(ix, false));
    return ask.done.future;
  }

  void _endWhole(int ix, bool ok) {
    final ask = _wholes.remove(ix);
    ask?.timeout?.cancel();
    ask?.done.complete(ok);
  }

  void _dropWholes() {
    for (final ix in _wholes.keys.toList()) {
      _endWhole(ix, false);
    }
  }

  // ---- sending ----

  /// Shows the message at once and sends it (or keeps it until connected).
  /// Null when there is nothing to send or this device may only look.
  /// With [queue], a message typed while Claude works waits on the phone and
  /// goes out when Claude is done (the desktop takes none mid-turn).
  PendingSend? send(String text, {List<SendFile> files = const [], bool queue = false}) {
    final t = text.trim();
    if ((t.isEmpty && files.isEmpty) || _closed || link.viewOnly) return null;
    final p = PendingSend(
      cid: newCid(random),
      text: t,
      files: List.unmodifiable(files),
      state: SendState.waiting,
      baseN: max(_n ?? 0, (_held.isEmpty ? -1 : _held.lastKey()!) + 1),
      created: clock.now(),
      queue: queue,
    );
    // Behind another one that waits: it keeps its place.
    final behind = _sends.any((s) => s.state == SendState.queued);
    _sends = List.unmodifiable([..._sends, p]);
    _store?.saveSend(_key, p);
    queue && behind ? _hold(p.cid) : _transmit(p.cid);
    _emit();
    return _sendOf(p.cid);
  }

  /// Sends a message that was not sent again, with the same `cid`. While the
  /// computer is offline it waits for the attempt to connect that comes with
  /// a Retry, and fails again with it.
  void retry(String cid) {
    final p = _sendOf(cid);
    if (p == null || p.state != SendState.failed || _closed) return;
    _broke.remove(cid);
    _transmit(cid, retry: true);
    _emit();
  }

  /// Drops a message that was not sent.
  void discard(String cid) {
    if (_sendOf(cid) == null) return;
    _dropSend(cid);
    _emit();
  }

  PendingSend? _sendOf(String cid) {
    for (final s in _sends) {
      if (s.cid == cid) return s;
    }
    return null;
  }

  void _setSend(String cid, PendingSend Function(PendingSend p) f) {
    _sends = List.unmodifiable([for (final s in _sends) s.cid == cid ? f(s) : s]);
  }

  void _dropSend(String cid) {
    _sendTimers.remove(cid)?.cancel();
    _broke.remove(cid);
    _sends = List.unmodifiable(_sends.where((s) => s.cid != cid));
    _store?.dropSend(cid);
  }

  bool get _claudeBusy => _meta?['busy'] == true || _meta?['starting'] == true;

  void _hold(String cid) => _setSend(cid, (s) => s.copyWith(state: SendState.queued, clearWhy: true));

  /// The oldest message that waits for Claude goes out once Claude is done:
  /// one at a time, since each one starts a turn.
  void _sendNext() {
    if (_closed || !link.online || _claudeBusy || _sends.any((s) => s.state == SendState.sending)) return;
    for (final s in _sends) {
      if (s.state != SendState.queued) continue;
      _transmit(s.cid);
      _emit();
      return;
    }
  }

  void _transmit(String cid, {bool retry = false}) {
    final p = _sendOf(cid);
    if (p == null) return;
    _sendTimers.remove(cid)?.cancel();
    if (p.queue && link.online && _claudeBusy) return _hold(cid);
    final ok =
        link.online &&
        link.send({
          'op': 'ui_send',
          'id': rowId,
          'text': p.text,
          if (p.files.isNotEmpty) 'files': [for (final f in p.files) f.toWire()],
          'cid': cid,
        });
    if (!ok) {
      _setSend(
        cid,
        (s) => link.offline && !retry
            ? s.copyWith(state: SendState.failed, why: 'offline')
            : s.copyWith(state: SendState.waiting, clearWhy: true),
      );
      return;
    }
    _setSend(cid, (s) => s.copyWith(state: SendState.sending, clearWhy: true));
    // A photo takes its time on a slow network (about 25 KB a second is
    // still fine). In parts, each one that arrives starts the wait again.
    final size = p.files.fold<int>(0, (n, f) => n + f.data.length);
    _waitFor(cid, sendTimeout + (link.proto >= 11 ? Duration.zero : uploadTime(size)));
  }

  void _waitFor(String cid, Duration wait) {
    _sendTimers.remove(cid)?.cancel();
    _sendTimers[cid] = clock.timer(wait, () {
      _sendTimers.remove(cid);
      if (_closed || _sendOf(cid)?.state != SendState.sending) return;
      _setSend(cid, (s) => s.copyWith(state: SendState.failed, why: 'timeout'));
      _emit();
    });
  }

  /// How far a big message is.
  void _onUpload(Json ev) {
    final cid = ev['cid'];
    if (ev['id'] != rowId || _closed || cid is! String || _sendOf(cid)?.state != SendState.sending) return;
    if (ev['ok'] == false) {
      _sendTimers.remove(cid)?.cancel();
      _setSend(cid, (s) => s.copyWith(state: SendState.failed, why: 'failed'));
    } else {
      final done = ev['done'], of = ev['of'];
      if (done is! int || of is! int || of <= 0) return;
      _waitFor(cid, sendTimeout);
      _setSend(cid, (s) => s.copyWith(progress: done / of));
    }
    _emit();
  }

  void _onAck(Json ev) {
    if (ev['id'] != rowId || _closed) return;
    final cid = ev['cid'];
    if (cid is! String || _sendOf(cid) == null) return;
    if (ev['ok'] == false) {
      _sendTimers.remove(cid)?.cancel();
      final why = ev['why'];
      if (_sendOf(cid)!.queue && (why == 'busy' || why == 'starting')) {
        // Claude began to work just before it got there: it waits its turn.
        _hold(cid);
        _emit();
        return;
      }
      _setSend(cid, (s) => s.copyWith(state: SendState.failed, why: why is String && why.isNotEmpty ? why : 'failed'));
      _emit();
    } else if (ev['ok'] == true) {
      // Taken (a fake bridge says so; the real desktop only sends the turn):
      // it will come, so it no longer times out.
      _sendTimers.remove(cid)?.cancel();
    }
  }

  /// Shown turns that confirm local messages: the `cid` on the turn, or on an
  /// old desktop the first new user turn whose text starts with the message.
  /// Run while building the view, so the message goes in the same view that
  /// shows its turn (and not before the turn is visible).
  void _resolve(List<SyncTurn> shown) {
    if (_sends.isEmpty || shown.isEmpty) return;
    if (!_legacy) {
      final cids = {for (final s in _sends) s.cid};
      for (var i = shown.length - 1; i >= 0; i--) {
        final cid = shown[i].cid;
        if (cid != null && cids.contains(cid)) {
          _logResolved(cid);
          _dropSend(cid);
        }
      }
      return;
    }
    for (final p in List.of(_sends)) {
      for (final t in shown) {
        if (t.ix < p.baseN || !t.isUser || _claimed.contains(t.ix)) continue;
        if (t.cid == p.cid || (t.cid == null && t.userText!.trim().startsWith(p.text))) {
          _claimed.add(t.ix);
          _logResolved(p.cid);
          _dropSend(p.cid);
          break;
        }
      }
    }
  }

  void _logResolved(String cid) {
    final p = _sendOf(cid);
    if (p != null) syncLog(() => 'send-confirmed $rowId cid=$cid ms=${clock.now().difference(p.created).inMilliseconds}');
  }

  // ---- actions on the chat ----

  /// Sends [op] for this chat (its `id` added). False when not connected or
  /// this device may only look.
  bool act(Json op) {
    if (_closed || !link.online || link.viewOnly) return false;
    return link.send({...op, 'id': rowId});
  }

  /// Yes to request [req]: plain, "Yes, always" ([always]), a plan's [mode]
  /// (`acceptEdits` / `default`), or the [answers] to questions (each value
  /// the picked labels joined with ", ").
  bool allow(String req, {bool always = false, String? mode, Map<String, String>? answers}) => act({
    'op': 'ui_allow',
    'req': req,
    if (always) 'always': true,
    'mode': ?mode,
    'answers': ?answers,
  });

  /// No to request [req], with an optional reason (cut to [maxDenyMessage]).
  bool deny(String req, {String? message}) {
    final m = message?.trim() ?? '';
    return act({
      'op': 'ui_deny',
      'req': req,
      if (m.isNotEmpty) 'message': m.length > maxDenyMessage ? m.substring(0, maxDenyMessage) : m,
    });
  }

  /// Stops Claude's current turn.
  bool interrupt() => act({'op': 'ui_interrupt'});

  bool setMode(String mode) => act({'op': 'ui_mode', 'mode': mode});
  bool setModel(String model) => act({'op': 'ui_model', 'model': model});

  /// `ui_effort`: a level (`low` … `max`, `auto`), or `ultracode` with [on].
  bool setEffort(String level, {bool? on}) => act({'op': 'ui_effort', 'level': level, 'on': ?on});

  // ---- workflow agent steps (`ui_steps`) ----

  /// Asks for every step of [agent] of workflow tool [tool]. Nothing is sent
  /// while the steps are here for the same tool count [tc], or a request is
  /// less than [stepsEvery] old; a lost answer is asked for again on its own,
  /// at most [stepsTries] times in all. [again] starts the tries over (the
  /// list was closed and opened again).
  void loadSteps(String tool, String agent, {int? tc, bool again = false}) {
    if (_closed || tool.isEmpty || agent.isEmpty) return;
    final k = '$tool:$agent';
    final got = _steps[k];
    if (got != null && (tc == null || got.tc == tc)) return;
    var ask = _stepAsks[k];
    if (again && ask != null) {
      _stepTimers.remove(k)?.cancel();
      _stepAsks = Map.unmodifiable({..._stepAsks}..remove(k));
      ask = null;
    }
    if (ask != null) {
      if (ask.failed || ask.tries >= stepsTries) return;
      if (clock.now().difference(ask.at) < stepsEvery) return;
    }
    if (!link.online) {
      _emit();
      return;
    }
    if (!link.send({'op': 'ui_steps', 'id': rowId, 'tool': tool, 'agent': agent})) return;
    final tries = (ask?.tries ?? 0) + 1;
    _stepAsks = Map.unmodifiable({..._stepAsks, k: StepsAsk(tries: tries, at: clock.now(), tc: tc)});
    _stepTimers.remove(k)?.cancel();
    _stepTimers[k] = clock.timer(stepsEvery, () {
      _stepTimers.remove(k);
      final a = _stepAsks[k];
      if (_closed || a == null) return;
      if (a.tries >= stepsTries) {
        _stepAsks = Map.unmodifiable({..._stepAsks, k: StepsAsk(tries: a.tries, at: a.at, tc: a.tc, failed: true)});
        _emit();
      } else {
        loadSteps(tool, agent, tc: tc);
      }
    });
    _emit();
  }

  void _onSteps(Json ev) {
    if (ev['id'] != rowId || _closed) return;
    final tool = ev['tool'], agent = ev['agent'];
    if (tool is! String || agent == null) return;
    final k = '$tool:$agent';
    final raw = ev['steps'];
    final steps = <String>[
      if (raw is List)
        for (final s in raw) '$s',
    ];
    final count = ev['count'] is int ? ev['count'] as int : steps.length;
    _stepTimers.remove(k)?.cancel();
    final ask = _stepAsks[k];
    _stepAsks = Map.unmodifiable({..._stepAsks}..remove(k));
    _steps = Map.unmodifiable({
      ..._steps,
      k: ChatSteps(count: max(count, steps.length), steps: List.unmodifiable(steps), tc: ask?.tc ?? _steps[k]?.tc),
    });
    _emit();
  }

  // ---- full pictures (`ui_pic`) ----

  /// The full picture [n] of turn [turnKey] (`k`): the bytes of a jpeg / png
  /// / gif / webp. Asked again after [picRetry]; fails with [PictureError]
  /// after [picTimeout] (`timeout`), when not connected (`offline`), or when
  /// the answer is not a picture (`type`).
  Future<Uint8List> loadPicture(String turnKey, int n) {
    if (_closed) return Future.error(const PictureError('closed'));
    if (!link.online) return Future.error(const PictureError('offline'));
    final k = '$turnKey:$n';
    final have = _pics[k];
    if (have != null) return have.done.future;
    final p = _PicAsk(turnKey, n);
    _pics[k] = p;
    _sendPic(p);
    p.timeout = clock.timer(picTimeout, () {
      if (_pics.remove(k) == p) p.fail(const PictureError('timeout'));
    });
    return p.done.future;
  }

  void _sendPic(_PicAsk p) {
    if (!link.online) return;
    link.send({'op': 'ui_pic', 'id': rowId, 'k': p.k, 'n': p.n});
    p.tries++;
    p.retry?.cancel();
    p.retry = clock.timer(picRetry, () {
      if (_pics[p.key] == p && p.tries < 2) _sendPic(p);
    });
  }

  void _onPic(Json ev) {
    if (ev['id'] != rowId || _closed) return;
    final k = ev['k'], n = ev['n'];
    if (k is! String || n is! int) return;
    final p = _pics.remove('$k:$n');
    if (p == null) return;
    final mime = ev['mime'], data = ev['data'];
    if (mime is! String || !picMime.hasMatch(mime) || data is! String) {
      p.fail(const PictureError('type'));
      return;
    }
    try {
      p.ok(base64Decode(data));
    } catch (_) {
      p.fail(const PictureError('type'));
    }
  }

  // ---- link events ----

  void _buffer(String name, Json e) {
    if (e['id'] == rowId) _early.add((name, e));
  }

  void _onOpen() {
    if (_closed) return;
    _connected = true;
    _v1Wait = true;
    // The desktop may have restarted meanwhile (every hash changes): nothing
    // held counts as checked until it answers again.
    _freshLo = null;
    if (_pageBefore != null && !_pageShows) {
      _pageTimer?.cancel();
      _pageTimer = null;
      _pageBefore = null;
    }
    if (_loaded && !_parked) _fetch();
    for (final s in List.of(_sends)) {
      if (s.state == SendState.waiting) _transmit(s.cid);
    }
    // A dropped connection loses unanswered step requests: they may go again.
    if (_stepAsks.isNotEmpty) {
      for (final t in _stepTimers.values) {
        t.cancel();
      }
      _stepTimers.clear();
      _stepAsks = const {};
    }
    for (final p in _pics.values) {
      p.tries = 0;
      _sendPic(p);
    }
    if (_pageBefore != null) {
      _pageTries = 0;
      _sendPage();
    } else if (_wantOlder) {
      _wantOlder = false;
      unawaited(loadOlder());
    }
    _emit();
  }

  void _onClose() {
    if (_closed) return;
    _connected = false;
    _fetched();
    _dropWholes();
    _pageTimer?.cancel();
    _pageTimer = null;
    for (final s in List.of(_sends)) {
      if (s.state == SendState.sending) {
        // Unknown whether it went: it goes again on reconnect with the same
        // cid, and the desktop ignores a cid it already sent.
        _sendTimers.remove(s.cid)?.cancel();
        final broke = s.files.isEmpty ? 0 : (_broke[s.cid] ?? 0) + 1;
        _broke[s.cid] = broke;
        _setSend(
          s.cid,
          (p) => broke >= uploadTries
              ? p.copyWith(state: SendState.failed, why: 'timeout')
              : p.copyWith(state: SendState.waiting),
        );
      }
    }
    _emit();
  }

  /// The computer cannot be reached: what waited for it was not sent.
  void _onOffline() {
    if (_closed) return;
    for (final s in List.of(_sends)) {
      if (s.state == SendState.waiting) _setSend(s.cid, (p) => p.copyWith(state: SendState.failed, why: 'offline'));
    }
    _emit();
  }

  void _attach() {
    if (!link.online || _closed || _parked || (_stepping && !_parts)) return;
    _lastAsk = clock.now();
    _askTimer?.cancel();
    _askTimer = null;
    link.send({'op': 'ui_attach', 'id': rowId, 'v': 2, 'have': _have(), if (_parts) 'first': first});
  }

  /// A turn in `have`: its place, its version, and how many rows it lacks.
  static List<Object> _pair(SyncTurn t) => [t.ix, t.h, if (t.cut > 0) t.cut];

  /// The newest held turns, at most 50 [_pair]s.
  List<List<Object>> _have() {
    final out = <List<Object>>[];
    var k = _held.lastKey();
    while (k != null && out.length < window) {
      out.add(_pair(_held[k]!));
      k = _held.lastKeyBefore(k);
    }
    return out;
  }

  void _onUi(Json ev) {
    // Parked: this is the answer to someone else's look at the chat.
    if (ev['id'] != rowId || _closed || _parked) return;
    _seen = true;
    _fetched();
    final part = ev['part'] == true;
    final meta = _meta;
    _setMeta(
      ev['meta'] is Map
          ? Map<String, dynamic>.from(ev['meta'] as Map)
          : ev['mp'] != null && meta != null
          ? applySteps(meta, ev['mp'])
          : meta,
    );
    // In parts: not there when it is as before.
    if (!part || ev['pending'] is List) {
      final pend = ev['pending'] is List
          ? [for (final p in ev['pending'] as List) if (p is Map) Map<String, dynamic>.from(p)]
          : const <Json>[];
      final ps = jsonEncode(pend);
      if (ps != _pendSig) {
        _pendSig = ps;
        _pending = List.unmodifiable(pend);
      }
    }
    if (ev['cmds'] is List) {
      final cs = jsonEncode(ev['cmds']);
      if (cs != _cmdsSig) {
        _cmdsSig = cs;
        _cmds = List.unmodifiable(ev['cmds'] as List);
        _commands = SlashCommand.parse(_cmds);
      }
    }
    final win = ev['win'];
    if (win is List) {
      _winLo = null;
      for (final p in win) {
        if (p is List && p.isNotEmpty && p[0] is int) _winLo = min(_winLo ?? p[0] as int, p[0] as int);
      }
    }
    final v2 = win is List && ev['n'] is int && _allStamped(ev['turns']);
    final changed = v2 ? _mergeV2(ev) : _mergeV1(ev);
    _legacy = !v2;
    if (changed.isNotEmpty) _claimed.removeWhere((ix) => ix >= (_n ?? 0));
    syncLog(() => 'ui $rowId turns=${ev['turns'] is List ? (ev['turns'] as List).length : 0} changed=${changed.length} n=$_n');
    _emit();
    if (v2) {
      _checkWin(win);
      _confirmWin(win);
      _maybeValidate();
    }
    _checkSettled();
    _sendNext();
  }

  /// The window matches what is held: everything from its first turn up is
  /// confirmed for this session.
  void _confirmWin(List<dynamic> win) {
    if (_winMismatch(win)) return;
    var lo = _n ?? 0;
    for (final p in win) {
      if (p is List && p.isNotEmpty && p[0] is int && (p[0] as int) < lo) lo = p[0] as int;
    }
    final f = _freshLo;
    _freshLo = f == null ? lo : min(f, lo);
  }

  void _onPage(Json ev) {
    if (ev['id'] != rowId || _closed || _parked || _legacy) return;
    // A page only lowers `n` (a rewind it saw); a page older than the last
    // live update must not bring back turns a rewind removed.
    final n = ev['n'];
    if (n is int && (_n == null || n < _n!)) _truncate(n);
    final changed = _put(ev['turns']);
    final before = ev['before'];
    if (_pageBefore != null && before == _pageBefore && ev['whole'] != true) {
      final shows = _pageShows || _warmTo != null;
      final sent = _pageSent;
      _pageTimer?.cancel();
      _pageTimer = null;
      _pageBefore = null;
      _pageShows = false;
      final from = ev['from'];
      var low = from is int ? from : before as int;
      for (final t in changed) {
        low = min(low, t.ix);
      }
      if (shows) {
        _viewLo = min(_viewLo ?? low, low);
        // Below what the page brought, the store may have turns again.
        _storeExhausted = false;
      }
      // Everything from `from` up to `before` is now as the computer has it.
      final f = _freshLo;
      if (f != null && (before as int) >= f && from is int && from < f) _freshLo = from;
      syncLog(
        () =>
            'page $rowId before=$before from=$from turns=${ev['turns'] is List ? (ev['turns'] as List).length : 0} '
            'changed=${changed.length} ${shows ? 'load' : 'check'} ms=${sent == null ? -1 : clock.now().difference(sent).inMilliseconds}',
      );
      _emit();
      _afterPage();
      _checkSettled();
      return;
    }
    _emit();
  }

  /// A page ended (answered or given up): older turns asked for meanwhile,
  /// or the next check.
  void _afterPage() {
    if (_wantOlder) {
      _wantOlder = false;
      unawaited(loadOlder());
    } else {
      _maybeValidate();
    }
  }

  static bool _allStamped(Object? turns) {
    if (turns is! List) return true;
    for (final t in turns) {
      if (t is! Map || t['ix'] is! int || t['h'] is! String) return false;
    }
    return true;
  }

  void _setMeta(Json? meta, {bool persist = true}) {
    if (meta == null) return;
    final sig = jsonEncode(meta);
    if (sig == _metaSig) return;
    _metaSig = sig;
    _meta = Map.unmodifiable(meta);
    final sid = meta['sid'];
    if (sid is String && sid.isNotEmpty) _adoptSid(sid);
    if (persist) _store?.saveChat(_key, meta: meta);
  }

  /// The Claude session id became known: the copy moves under it (the row id
  /// changes when the desktop restarts, the session id does not).
  void _adoptSid(String sid) {
    final store = _store;
    final to = ChatKeys.sid(computer, sid);
    if (store == null || to == _key) return;
    final from = _key;
    _key = to;
    _storeExhausted = false;
    if (from == ChatKeys.row(computer, rowId)) {
      store.migrate(from, to);
    } else {
      // Another session in the same row (a new conversation): its own copy.
      store.putTurns(to, _held.values);
      store.moveSends([for (final s in _sends) s.cid], to);
    }
    // The chat had another row before (Playdown restarted): what was not sent there.
    unawaited(
      store.sends(to).then((kept) {
        if (_closed || _key != to) return;
        _addKept(kept);
        _emit();
      }, onError: (Object _) {}),
    );
    store.saveChat(to, computer: computer, rid: rowId, n: _n, opened: !_unseen);
    final n = _n;
    if (n != null) store.truncate(to, n);
    if (!_unseen) store.touch(to);
  }

  /// Drops held turns at `ix >= n`.
  void _truncate(int n) {
    final changedN = _n != n;
    _n = n;
    final f = _freshLo;
    if (f != null && f > n) _freshLo = n;
    var dropped = false;
    while (_held.isNotEmpty && _held.lastKey()! >= n) {
      _held.remove(_held.lastKey());
      dropped = true;
    }
    _unkept.removeWhere((ix, _) => ix >= n);
    if (dropped) _store?.truncate(_key, n);
    if (changedN) _store?.saveChat(_key, n: n);
  }

  /// Puts stamped turns at their ix; returns the ones that are new or changed.
  List<SyncTurn> _put(Object? turns) {
    final changed = <SyncTurn>[];
    if (turns is! List) return changed;
    for (final t in turns) {
      if (t is! Map) continue;
      final ix = t['ix'], h = t['h'];
      if (ix is! int || h is! String || ix < 0) continue;
      final n = _n;
      if (n != null && ix >= n) continue;
      final was = _held[ix];
      final steps = t['p'];
      final SyncTurn turn;
      if (steps != null) {
        if (was == null || was.h == h || was.h != t['b'] || was.cut != (t['c'] ?? 0)) continue;
        final json = applySteps(was.json, steps);
        if (json == null) continue;
        turn = SyncTurn(ix: ix, h: h, json: json..['h'] = h);
      } else {
        turn = SyncTurn(ix: ix, h: h, json: _withRowsOf(was, t));
        // The same version: only news when it has rows that were left out.
        if (was != null && was.h == h && turn.cut >= was.cut) continue;
      }
      _held[ix] = turn;
      if (turn.cut == 0) _endWhole(ix, true);
      changed.add(turn);
    }
    _keep(changed);
    return changed;
  }

  void _keep(List<SyncTurn> changed) {
    final store = _store;
    if (store == null) return;
    store.putTurns(_key, [
      for (final t in changed)
        if (t.done) t,
    ]);
    for (final t in changed) {
      t.done ? _unkept.remove(t.ix) : _unkept[t.ix] = t;
    }
    if (_unkept.isNotEmpty) _keepTimer ??= clock.timer(keepLiveEvery, _keepLive);
  }

  void _keepLive() {
    _keepTimer?.cancel();
    _keepTimer = null;
    if (_unkept.isEmpty) return;
    _store?.putTurns(_key, _unkept.values);
    _unkept.clear();
  }

  List<SyncTurn> _mergeV2(Json ev) {
    _truncate(ev['n'] as int);
    final turns = ev['turns'];
    final changed = _put(turns);
    // A live update is part of the desktop's window (the newest 50): it
    // belongs in the view.
    if (turns is List) {
      for (final t in turns) {
        if (t is Map && t['ix'] is int && (t['ix'] as int) < (_n ?? 0)) _viewLo = min(_viewLo ?? t['ix'] as int, t['ix'] as int);
      }
    }
    return changed;
  }

  /// Old desktop (playdown-remote page.html rules): `turns` replaces the
  /// window's turns from `from` on; the window starts at turn `offset`.
  List<SyncTurn> _mergeV1(Json ev) {
    final off = ev['offset'] is int ? ev['offset'] as int : 0;
    final from = ev['from'] is int ? ev['from'] as int : 0;
    final turns = ev['turns'] is List ? ev['turns'] as List : const [];
    final inWin = _held.keys.where((k) => k >= _v1Offset).length;
    if (from > 0 && (_v1Wait || off != _v1Offset || from > inWin)) {
      // Missed something: only a whole window fits now.
      if (!_v1Wait && link.online) {
        _v1Wait = true;
        _attach();
      }
      return const [];
    }
    _v1Wait = false;
    _v1Offset = off;
    final base = off + from;
    final n = base + turns.length;
    _held.removeWhere((k, _) => k < off || k >= n);
    if (_n != n) {
      _store?.truncate(_key, n);
      _store?.saveChat(_key, n: n);
    }
    _n = n;
    final changed = <SyncTurn>[];
    for (var i = 0; i < turns.length; i++) {
      final t = turns[i];
      if (t is! Map) continue;
      final json = Map<String, dynamic>.from(t);
      final h = 'L${fnv1a36(jsonEncode(json))}';
      final ix = base + i;
      if (_held[ix]?.h == h) continue;
      final turn = SyncTurn(ix: ix, h: h, json: json);
      _held[ix] = turn;
      changed.add(turn);
    }
    _viewLo = off;
    _store?.putTurns(_key, changed);
    _store?.saveChat(_key, n: n);
    return changed;
  }

  void _checkWin(List<dynamic> win) {
    _lastWin = win;
    if (!_winMismatch(win)) {
      _askTimer?.cancel();
      _askTimer = null;
      return;
    }
    final last = _lastAsk;
    final now = clock.now();
    if (last == null || now.difference(last) >= reaskEvery) {
      _attach();
      return;
    }
    _askTimer ??= clock.timer(reaskEvery - now.difference(last), () {
      _askTimer = null;
      final w = _lastWin;
      if (!_closed && w != null && _winMismatch(w)) _attach();
    });
  }

  bool _winMismatch(List<dynamic> win) {
    for (final p in win) {
      if (p is! List || p.length < 2 || p[0] is! int) continue;
      final ix = p[0] as int;
      if (_n != null && ix >= _n!) continue;
      if (_held[ix]?.h != p[1]) return true;
    }
    return false;
  }

  // ---- the view ----

  /// The turns to show: one run without a gap, from the newest held turn
  /// down to `_viewLo`. A gap inside the desktop's window is a missed update
  /// that the next attach fills: until then the turns above it wait and the
  /// run below stays. A gap below the window (the copy is older than the
  /// window) is only filled by paging: the newest run is shown.
  List<SyncTurn> _run() {
    final lo = _viewLo ?? 0;
    var top = _held.lastKey();
    final winStart = _winLo ?? max(0, (_n ?? ((top ?? -1) + 1)) - window);
    while (top != null && top >= lo) {
      final out = <SyncTurn>[];
      int? k = top;
      while (k != null && k >= lo) {
        out.add(_held[k]!);
        final next = _held.lastKeyBefore(k);
        if (next != k - 1) break;
        k = next;
      }
      final segLo = out.last.ix;
      final below = _held.lastKeyBefore(segLo);
      if (segLo > lo && below != null && below >= lo && segLo - 1 >= winStart) {
        top = below;
        continue;
      }
      return out.reversed.toList(growable: false);
    }
    return const [];
  }

  (Json, Json)? _still;

  /// While the computer is offline the last `meta` says nothing about what
  /// Claude does now: no "Working…", no agents, no ■ Stop.
  Json? _shownMeta() {
    final m = _meta;
    if (m == null || !link.offline) return m;
    final s = _still;
    if (s != null && identical(s.$1, m)) return s.$2;
    const running = {'busy', 'starting', 'st', 'bg', 'wfs'};
    final still = {
      for (final e in m.entries)
        if (!running.contains(e.key)) e.key: e.value,
    };
    _still = (m, still);
    return still;
  }

  void _emit() {
    if (_closed) return;
    final turns = _run();
    _resolve(turns);
    final old = _view;
    var same = old.turns.length == turns.length;
    for (var i = 0; same && i < turns.length; i++) {
      same = identical(old.turns[i], turns[i]);
    }
    final lo = turns.isEmpty ? null : turns.first.ix;
    final atTop = lo == 0 || (turns.isEmpty && _n == 0);
    final older =
        !atTop && lo != null && (_held.containsKey(lo - 1) || !_storeExhausted || _canPage);
    final v = ChatView(
      chat: _key,
      turns: same ? old.turns : List.unmodifiable(turns),
      sends: _sends,
      meta: _shownMeta(),
      pending: _pending,
      cmds: _cmds,
      commands: _commands,
      steps: _steps,
      stepAsks: _stepAsks,
      n: _n,
      loaded: _loaded,
      seen: _seen,
      atTop: atTop,
      olderAvailable: older,
      loadingOlder: (_pageBefore != null && _pageShows) || _wantOlder,
      connected: _connected,
      fetching: _fetching,
      legacy: _legacy,
    );
    if (identical(v.turns, old.turns) &&
        identical(v.sends, old.sends) &&
        identical(v.meta, old.meta) &&
        identical(v.pending, old.pending) &&
        identical(v.cmds, old.cmds) &&
        identical(v.commands, old.commands) &&
        identical(v.steps, old.steps) &&
        identical(v.stepAsks, old.stepAsks) &&
        v.chat == old.chat &&
        v.n == old.n &&
        v.loaded == old.loaded &&
        v.seen == old.seen &&
        v.atTop == old.atTop &&
        v.olderAvailable == old.olderAvailable &&
        v.loadingOlder == old.loadingOlder &&
        v.connected == old.connected &&
        v.fetching == old.fetching &&
        v.legacy == old.legacy) {
      return;
    }
    _view = v;
    _views.add(v);
  }
}

/// Which chat: the computer and the desktop's row id.
class ChatRef {
  const ChatRef(this.computer, this.rowId);

  final String computer;
  final String rowId;

  @override
  bool operator ==(Object other) => other is ChatRef && other.computer == computer && other.rowId == rowId;

  @override
  int get hashCode => Object.hash(computer, rowId);

  @override
  String toString() => 'ChatRef($computer, $rowId)';
}

/// Keeps one engine per open chat, shared by every screen showing it. A chat
/// left stays a while ([linger]) so going back is instant, and longer while a
/// message of it is still on its way. Then it is parked: the [maxParked] left
/// most recently stay in memory, without updates from the computer.
class ChatSyncHub {
  ChatSyncHub({
    required this.store,
    required this.linkOf,
    this.linger = const Duration(seconds: 60),
    this.maxParked = 0,
    this.clock = const SyncClock(),
  });

  static const offGrace = Duration(seconds: 30);

  final Future<ChatStore> store;
  final ChatLink Function(String computer) linkOf;
  final Duration linger;
  final int maxParked;
  final SyncClock clock;

  /// Parked ones are in the order they were left.
  final Map<ChatRef, _HubEntry> _entries = {};

  ChatSync acquire(ChatRef ref) {
    final e = _entries[ref];
    if (e != null && !e.sync.closed) {
      e.refs++;
      e.timer?.cancel();
      e.timer = null;
      e.sync
        ..seen()
        ..resume();
      return e.sync;
    }
    return _open(ref);
  }

  ChatSync _open(ChatRef ref, {bool unseen = false}) {
    final sync = ChatSync(
      link: linkOf(ref.computer),
      store: store,
      computer: ref.computer,
      rowId: ref.rowId,
      clock: clock,
      unseen: unseen,
    );
    _entries[ref] = _HubEntry(sync);
    unawaited(sync.open());
    return sync;
  }

  /// Brings the newest turns of a chat to this device without showing it, and
  /// lets go of it again: nothing stays in memory. True once they are here.
  Future<bool> preload(ChatRef ref, {Duration limit = const Duration(seconds: 25)}) async {
    if (holds(ref)) return true;
    final e = _entries[ref];
    final ChatSync sync;
    if (e != null && !e.sync.closed) {
      e.refs++;
      e.timer?.cancel();
      e.timer = null;
      sync = e.sync..resume();
    } else {
      sync = _open(ref, unseen: true);
    }
    final ok = await sync.whenSettled(limit);
    final now = _entries[ref];
    if (now == null || !identical(now.sync, sync)) return ok;
    if (!sync.unseen || now.refs > 1) {
      release(ref); // opened meanwhile, or kept from before
    } else {
      _entries.remove(ref);
      await sync.close();
    }
    return ok;
  }

  /// True while an engine for [ref] follows its chat (held by a screen, or
  /// lingering after its screen closed). A pending peek must not detach such
  /// a chat.
  bool holds(ChatRef ref) {
    final e = _entries[ref];
    return e != null && !e.sync.closed && !e.sync.parked;
  }

  /// Store keys of every chat in memory.
  Set<String> get chatKeys => {for (final e in _entries.values) e.sync.chatKey};

  Timer? _off;

  /// The app is off screen ([on]) or back. After [offGrace] the computer stops
  /// sending the chats still open: nobody reads them, and every line wakes the
  /// phone's radio. Back in front they catch up at once.
  void background(bool on) {
    _off?.cancel();
    _off = null;
    if (on) {
      _off = clock.timer(offGrace, _sleep);
      return;
    }
    for (final e in _entries.values) {
      if (!e.asleep) continue;
      e.asleep = false;
      if (e.refs > 0) e.sync.resume();
    }
  }

  void _sleep() {
    _off = null;
    var again = false;
    for (final e in _entries.values) {
      if (e.sync.closed || e.sync.parked) continue;
      if (e.sync.hasUnsent) {
        again = true;
        continue;
      }
      e.asleep = true;
      e.sync.park(trim: false);
    }
    if (again) _off = clock.timer(offGrace, _sleep);
  }

  /// Closes parked chats, the ones left longest ago first, until [keep] are
  /// left. False when there was none to close.
  bool closeParked(int keep) {
    final parked = [
      for (final e in _entries.entries)
        if (e.value.refs <= 0 && e.value.sync.parked) e.key,
    ];
    if (parked.length <= keep) return false;
    for (final ref in parked.take(parked.length - keep)) {
      unawaited(_entries.remove(ref)!.sync.close());
    }
    return true;
  }

  /// Every chat on screen or lingering keeps only its newest turns, when its
  /// list can lose the others ([ChatSync.onTight]).
  bool tighten() {
    var any = false;
    for (final e in _entries.values) {
      if (e.sync.closed || e.sync.parked) continue;
      if (e.refs <= 0 ? e.sync.letGo(keep: ChatSync.window) : (e.sync.onTight?.call() ?? false)) any = true;
    }
    return any;
  }

  /// The kept engine for [ref], or null (see [holds]).
  ChatSync? held(ChatRef ref) => holds(ref) ? _entries[ref]!.sync : null;

  void release(ChatRef ref) {
    final e = _entries[ref];
    if (e == null || --e.refs > 0) return;
    e.timer?.cancel();
    e.timer = clock.timer(linger, () => _expire(ref));
  }

  void _expire(ChatRef ref) {
    final e = _entries[ref];
    if (e == null || e.refs > 0) return;
    if (e.sync.hasUnsent) {
      e.timer = clock.timer(linger, () => _expire(ref));
      return;
    }
    _entries.remove(ref);
    if (maxParked <= 0) {
      unawaited(e.sync.close());
      return;
    }
    e.sync.park();
    _entries[ref] = e; // left last
    closeParked(maxParked);
  }

  Future<void> dispose() async {
    _off?.cancel();
    for (final e in _entries.values) {
      e.timer?.cancel();
      await e.sync.close();
    }
    _entries.clear();
  }
}

class _HubEntry {
  _HubEntry(this.sync);

  final ChatSync sync;
  int refs = 1;
  Timer? timer;

  /// Parked because the app is off screen.
  bool asleep = false;
}

/// Picture types the phone shows (`ui_pic` `mime`).
final RegExp picMime = RegExp(r'^image/(jpeg|png|gif|webp)$');

/// A full picture that could not be loaded: `timeout`, `offline`, `type`
/// (not a picture) or `closed`.
class PictureError implements Exception {
  const PictureError(this.code);

  final String code;

  @override
  String toString() => 'PictureError($code)';
}

class _WholeAsk {
  final done = Completer<bool>();
  Timer? timeout;
}

class _PicAsk {
  _PicAsk(this.k, this.n);

  final String k;
  final int n;
  final done = Completer<Uint8List>();
  int tries = 0;
  Timer? retry;
  Timer? timeout;

  String get key => '$k:$n';

  void ok(Uint8List bytes) {
    retry?.cancel();
    timeout?.cancel();
    if (!done.isCompleted) done.complete(bytes);
  }

  void fail(PictureError e) {
    retry?.cancel();
    timeout?.cancel();
    if (!done.isCompleted) done.completeError(e);
  }
}

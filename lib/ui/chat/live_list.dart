// The live chat transcript (chat sync v2, docs/CHAT_SYNC.md 5): a [ChatView]
// drawn as a bottom-anchored list that never moves what is on screen.
//
// Layout: a CustomScrollView with two lists that meet at the bottom of the
// screen when the chat opens (anchor 1.0, `center` = the lower list):
//   - older turns grow upward from that line: turns loaded later (scrolling
//     up) are added at the far end, so nothing on screen moves;
//   - newer turns, then the messages still on their way, then permission
//     cards grow downward: a new turn never pushes what you read.
// A turn stays in the list it was first drawn in.
//
// Following the bottom (as the desktop and the Tauri app): while the view is
// at the bottom, new and growing turns keep it there (corrected during
// layout, so in the same frame); scrolled up, nothing moves and a "Latest"
// button offers the jump down.
//
// Your last message that scrolled out at the top stays pinned there until the
// next one of yours comes up and pushes it out (desktop ClaudeView.svelte
// `updatePin`); a tap goes to it.
//
// Rows: only the visible ones are built. A turn with many rows (Claude can use
// 100+ tools in one) is several list rows, its pieces, of [pieceRows] each, so
// what is off screen of it costs nothing. Each piece's blocks (markdown parsed)
// are made once, and again only for the rows in it that changed; the row widget
// is reused as long as its blocks, the margin above it and its day divider are
// the same, so an event that changes nothing on a row does not build it again. Both caches
// keep the most recently built rows only ([cacheMax]), however long the chat.
//
// Day dividers ("Today", "Yesterday", "Mon, 22 Dec") go above the first turn
// of each day (Turn.svelte). Cards that open (tool rows, workflows, agents)
// keep their state in the chat's [ChatUiState], given to them through
// [ChatScope]; the steps of workflow agents through [ChatStepsScope].

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/sync/debug.dart';
import '../../data/sync/models.dart';
import 'blocks.dart';
import 'chat_list.dart';
import 'chat_scope.dart';
import 'live_format.dart';
import 'look.dart';
import 'markdown.dart';
import 'turns.dart';

/// Lets the screen around the list move it to the bottom (after Send).
class LiveChatController {
  _LiveChatListState? _state;

  /// The view follows the bottom (new turns keep it there).
  bool get following => _state?._scroll.following ?? true;

  /// Go to the bottom and follow it.
  void follow() => _state?._follow();

  /// Lets go of turns far above the end, when the view is there. False when
  /// nothing was.
  bool letGo() => _state?._letGo() ?? false;

  /// Scrolls until turn [ix] is near the top of the screen (rows are built
  /// lazily, so it may take a few frames). False when the turn is not held.
  /// [glide]: the last part of the way is seen ([ChatLook.glides]).
  Future<bool> revealTurn(int ix, {bool glide = false}) =>
      _state?._reveal(ix, glide: glide && ChatLook.glides) ?? Future.value(false);
}

class LiveChatList extends StatefulWidget {
  const LiveChatList({
    super.key,
    required this.view,
    this.controller,
    this.onLoadOlder,
    this.onLetGo,
    this.onRetry,
    this.onCancel,
    this.extra = const [],
    this.padding = ChatList.phonePadding,
    this.maxWidth,
    this.contentPadding = EdgeInsets.zero,
    this.markdownStyle = MdStyle.chat,
    this.onTapLink,
    this.physics,
    this.ui,
    this.now,
  });

  /// Tablet single panel: `.chat` padding 12 0, a centred column of
  /// [maxWidth] with side padding 20 (as [ChatList.centered]).
  const LiveChatList.centered({
    super.key,
    required this.view,
    this.controller,
    this.onLoadOlder,
    this.onLetGo,
    this.onRetry,
    this.onCancel,
    this.extra = const [],
    this.maxWidth = 740,
    this.markdownStyle = MdStyle.chat,
    this.onTapLink,
    this.physics,
    this.ui,
    this.now,
  }) : padding = const EdgeInsets.symmetric(vertical: 12),
       contentPadding = const EdgeInsets.symmetric(horizontal: 20);

  final ChatView view;
  final LiveChatController? controller;

  /// Near the top (about 1.5 screens) while older turns exist.
  final VoidCallback? onLoadOlder;

  /// The view is at the bottom and holds more than [manyTurns]: the turns
  /// before the given ix may leave memory. They load again when scrolled to.
  final bool Function(int ix)? onLetGo;

  /// "Retry" under a message that was not sent.
  final ValueChanged<String>? onRetry;

  /// "Cancel" under a message that waits for Claude to finish.
  final ValueChanged<String>? onCancel;

  /// Blocks after the turns and pending messages (permission cards). Give
  /// each a key.
  final List<ChatBlock> extra;
  final EdgeInsets padding;
  final double? maxWidth;
  final EdgeInsets contentPadding;
  final MdStyle markdownStyle;
  final MdLinkTap? onTapLink;
  final ScrollPhysics? physics;

  /// The chat's open cards, picks, copy mark… (the list makes its own when
  /// not given).
  final ChatUiState? ui;

  /// Today's date for the day dividers (tests pass a fixed one).
  final DateTime Function()? now;

  /// Within this distance of the bottom the view follows it (the Tauri
  /// app's `nearBottom`).
  static const followSlop = 90.0;

  /// Older turns are asked for this many screens before the top.
  static const olderAhead = 1.5;

  /// Parsed turns and built rows kept (least recently built go first).
  static const cacheMax = 160;

  static const manyTurns = 150;

  /// Turns that stay when others are let go.
  static const keptTurns = 60;

  /// Rows of a turn in one list row (see the file comment).
  static const pieceRows = 8;

  /// Entries in the bigger of the two caches after the last build's trim.
  @visibleForTesting
  static int cachedForTest = 0;

  @override
  State<LiveChatList> createState() => _LiveChatListState();
}

/// Pieces are numbered through the whole chat: `ix * _span + piece`.
const _span = 1 << 16;

class _Blocks {
  _Blocks(this.turn, this.rows, this.blocks);

  /// The turn version these blocks were last found good for.
  SyncTurn turn;

  /// The blocks of each row, by the row's own object ([ChatSync] keeps the
  /// object of a row that did not change).
  final Map<Json, List<ChatBlock>> rows;
  final List<ChatBlock> blocks;
}

class _Row {
  _Row(this.blocks, this.gap, this.day, this.widget);
  final List<ChatBlock> blocks;
  final double gap;
  final String? day;
  final Widget widget;
}

class _SendRow {
  _SendRow(this.send, this.gap, this.widget);
  final PendingSend send;
  final double gap;
  final Widget widget;
}

class _LiveChatListState extends State<LiveChatList> {
  final _scroll = _FollowController();
  final _centerKey = const ValueKey('live-chat-newer');
  final _showLatest = ValueNotifier(false);
  final _pinned = ValueNotifier<({int ix, String text, double shift})?>(null);
  final _pinKey = GlobalKey();
  bool _pinDue = false;

  /// Pieces below this ([_span]) are in the older list, the rest in the newer.
  int? _split;
  int? _lastLowest;

  final _blocks = <int, _Blocks>{};
  final _rows = <int, _Row>{};
  final _sendRows = <String, _SendRow>{};

  /// A page request ended without bringing anything: ask again only when the
  /// user scrolls, not on every rebuild.
  bool _stalled = false;

  /// Asked for older turns for the view on screen: not again until it changes.
  bool _asked = false;

  bool _contentLogged = false;

  ChatUiState? _ownUi;
  ChatUiState get _ui => widget.ui ?? (_ownUi ??= ChatUiState());

  /// The pieces on screen (or in the cache area).
  final _hosts = <int, BuildContext>{};

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
    _logView(widget.view);
    SchedulerBinding.instance.addPostFrameCallback((_) => _checkTop(user: false));
    _schedulePin();
  }

  /// Debug builds: what the list holds after each change, and whether every
  /// turn is there once, in order (`ok`).
  void _logView(ChatView v) {
    syncLog(() {
      final t = v.turns;
      var ok = true;
      for (var i = 1; i < t.length; i++) {
        if (t[i].ix != t[i - 1].ix + 1) ok = false;
      }
      final cids = <String>{for (final x in t) ?x.cid};
      final dup = v.sends.where((s) => cids.contains(s.cid)).length;
      return 'view ${t.isEmpty ? 'empty' : '${t.first.ix}..${t.last.ix}'} len=${t.length} sends=${v.sends.length} '
          'ok=${ok && dup == 0} atTop=${v.atTop} loading=${v.loadingOlder}';
    });
    if (!_contentLogged && v.turns.isNotEmpty) {
      _contentLogged = true;
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => syncLog(() => 'first-content turns=${v.turns.length} tap+${syncSince('tap')}ms'),
      );
    }
  }

  @override
  void didUpdateWidget(LiveChatList old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      if (old.controller?._state == this) old.controller!._state = null;
      widget.controller?._state = this;
    }
    if (old.markdownStyle != widget.markdownStyle || old.onTapLink != widget.onTapLink) _blocks.clear();
    if (old.maxWidth != widget.maxWidth ||
        old.contentPadding != widget.contentPadding ||
        old.markdownStyle != widget.markdownStyle ||
        old.onTapLink != widget.onTapLink) {
      _rows.clear();
      _sendRows.clear();
    }
    _schedulePin();
    final o = old.view, v = widget.view;
    if (!identical(o.turns, v.turns) || !identical(o.sends, v.sends)) _logView(v);
    if (!identical(o.turns, v.turns) || o.loadingOlder != v.loadingOlder) _asked = false;
    if (o.lowestIx != v.lowestIx) _stalled = false;
    if (o.loadingOlder && !v.loadingOlder && o.lowestIx == v.lowestIx) _stalled = true;
    if (!identical(o.turns, v.turns) || o.loadingOlder != v.loadingOlder || o.olderAvailable != v.olderAvailable) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _checkTop(user: false));
    }
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) widget.controller!._state = null;
    _scroll.dispose();
    _showLatest.dispose();
    _pinned.dispose();
    _ownUi?.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ scrolling

  void _follow() {
    _gliding = null;
    _scroll.following = true;
    _showLatest.value = false;
    if (_scroll.hasClients) {
      final p = _scroll.position;
      if (p.pixels != p.maxScrollExtent) p.jumpTo(p.maxScrollExtent);
    }
  }

  /// The number of the glide that goes on.
  int? _gliding;
  int _glides = 0;

  /// To the bottom, as seen by the eye: of a long way only its last screens.
  Future<void> _glide() async {
    if (!ChatLook.glides || !_scroll.hasClients || MediaQuery.disableAnimationsOf(context)) return _follow();
    final mine = _gliding = ++_glides, p = _scroll.position;
    // Following would be there at once.
    _scroll.following = false;
    _showLatest.value = false;
    final far = 2 * p.viewportDimension;
    if (p.maxScrollExtent - p.pixels > far) {
      p.jumpTo(p.maxScrollExtent - far);
      // What is there is known, and with it how long the rest is.
      await SchedulerBinding.instance.endOfFrame;
    }
    // Its rows are measured on the way: the end can move.
    for (var i = 0; i < 4; i++) {
      if (!mounted || _gliding != mine || !_scroll.hasClients) return;
      final p = _scroll.position, to = p.maxScrollExtent;
      if (to - p.pixels <= 1) break;
      await p.animateTo(
        to,
        duration: Duration(milliseconds: i == 0 ? 420 : 120),
        curve: i == 0 ? Curves.easeOutCubic : Curves.easeOut,
      );
      // Someone scrolls.
      if (!mounted || !_scroll.hasClients || (_scroll.position.pixels - to).abs() > 1) break;
    }
    if (!mounted || _gliding != mine) return;
    _gliding = null;
    if (!_scroll.hasClients) return;
    final q = _scroll.position;
    _scroll.following = q.maxScrollExtent - q.pixels <= LiveChatList.followSlop;
    if (_scroll.following) _follow();
    _updateLatest(q);
  }

  /// [ChatUiState.keepTop]: [change] makes the message at [row] longer or
  /// shorter. Its top stays; [show]: comes into view if it is above it.
  void _keepTop(BuildContext row, VoidCallback change, {required bool show}) {
    double? top() {
      final box = row.mounted ? row.findRenderObject() : null, port = mounted ? context.findRenderObject() : null;
      return box is RenderBox && box.attached && port != null ? box.localToGlobal(Offset.zero, ancestor: port).dy : null;
    }

    final was = top();
    _scroll.following = false;
    change();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final now = top();
      if (was == null || now == null || !_scroll.hasClients) return;
      final p = _scroll.position;
      final to = (p.pixels + now - (show ? math.max(was, 8) : was)).clamp(p.minScrollExtent, p.maxScrollExtent);
      if ((to - p.pixels).abs() > .5) p.jumpTo(to);
      _scroll.following = p.maxScrollExtent - p.pixels <= 1;
      _updateLatest(p);
    });
  }

  /// Lets go of turns far above, if the view is at the bottom. Never one of
  /// the newer list: what is on screen would move.
  bool _letGo() {
    final turns = widget.view.turns, split = _split;
    if (!mounted || !_scroll.following || turns.isEmpty || split == null) return false;
    final ix = math.min(turns.last.ix - LiveChatList.keptTurns + 1, split ~/ _span);
    return ix > turns.first.ix && (widget.onLetGo?.call(ix) ?? false);
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    _schedulePin();
    final m = n.metrics;
    if (n is ScrollUpdateNotification) {
      final left = m.maxScrollExtent - m.pixels;
      // Up, even a little: what grows below must not pull the view back down.
      if ((n.scrollDelta ?? 0) < 0) {
        if (left > 1) _scroll.following = false;
        _gliding = null;
      } else if (_gliding == null) {
        _scroll.following = left <= LiveChatList.followSlop;
      }
    }
    if (n is ScrollUpdateNotification || n is ScrollEndNotification) _checkTop(user: true);
    if (n is ScrollEndNotification && widget.view.turns.length > LiveChatList.manyTurns) {
      // Scrolling can end during layout.
      SchedulerBinding.instance.addPostFrameCallback((_) => _letGo());
    }
    _updateLatest(m);
    return false;
  }

  bool _onMetrics(ScrollMetricsNotification n) {
    if (n.depth != 0) return false;
    _schedulePin();
    _updateLatest(n.metrics);
    _checkTop(user: false);
    return false;
  }

  /// Looks for the message to pin once this frame is laid out.
  void _schedulePin() {
    if (_pinDue) return;
    _pinDue = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _pinDue = false;
      if (mounted) _updatePin();
    });
  }

  void _updatePin() {
    final turns = widget.view.turns;
    final port = context.findRenderObject();
    if (turns.isEmpty || port is! RenderBox || !port.hasSize) {
      _pinned.value = null;
      return;
    }
    RenderBox? boxOf(BuildContext? c) {
      final b = c != null && c.mounted ? c.findRenderObject() : null;
      return b is RenderBox && b.attached && b.hasSize ? b : null;
    }

    double topOf(RenderBox b) => b.localToGlobal(Offset.zero, ancestor: port).dy;

    // The turn at the top edge: rows above the ones built are out of view.
    int? first;
    for (final e in _hosts.entries) {
      if (first != null && e.key >= first) continue;
      final b = boxOf(e.value);
      if (b != null && topOf(b) + b.size.height > 2) first = e.key;
    }
    final at = first == null ? null : first ~/ _span;
    final lo = turns.first.ix;
    if (at == null || at < lo || at > turns.last.ix) {
      _pinned.value = null;
      return;
    }
    // Its own message, once out of view; else the one before it.
    final own = boxOf(_ui.bubbles['$at']);
    var cur = own != null && topOf(own) + own.size.height > 2 ? at - 1 : at;
    String? text;
    while (cur >= lo && (text = pinText(turns[cur - lo].json)) == null) {
      cur--;
    }
    if (text == null) {
      _pinned.value = null;
      return;
    }
    // The next one of yours pushes it out.
    var gap = double.infinity;
    for (var ix = cur + 1; ix <= turns.last.ix; ix++) {
      final b = boxOf(_ui.bubbles['$ix']);
      if (b == null || pinText(turns[ix - lo].json) == null) continue;
      gap = topOf(b);
      break;
    }
    final h = (_pinKey.currentContext?.findRenderObject() as RenderBox?)?.size.height;
    // Its height is known only after it is drawn: place it again then.
    if (h == null || _pinned.value?.text != text) _schedulePin();
    _pinned.value = (ix: cur, text: text, shift: math.min(0, gap - (h ?? 40) - 8));
  }

  Future<bool> _reveal(int ix, {bool glide = false}) async {
    final turns = widget.view.turns;
    if (turns.isEmpty || ix < turns.first.ix || ix > turns.last.ix) return false;
    final piece = ix * _span;
    for (var step = 0; step < 60 && mounted; step++) {
      final ctx = _hosts[piece];
      if (ctx != null && ctx.mounted) {
        _scroll.following = false;
        if (glide && mounted && !MediaQuery.disableAnimationsOf(context)) {
          await _glideTo(ctx);
          return true;
        }
        await Scrollable.ensureVisible(ctx, alignment: 0.05);
        // Measure after the jump is laid out.
        await SchedulerBinding.instance.endOfFrame;
        // Turns before the list's centre grow upwards, and ensureVisible
        // mirrors the alignment for them (the turn lands near the bottom,
        // under the composer). Put the turn's top 5% below the top either way.
        if (!ctx.mounted) return true;
        if (_scroll.hasClients) {
          final box = ctx.findRenderObject() as RenderBox?;
          final port = box == null ? null : RenderAbstractViewport.maybeOf(box) as RenderBox?;
          if (box != null && port != null && box.attached && port.attached) {
            final p = _scroll.position;
            final top = box.localToGlobal(Offset.zero).dy - port.localToGlobal(Offset.zero).dy;
            final delta = top - 0.05 * p.viewportDimension;
            final to = (p.pixels + delta).clamp(p.minScrollExtent, p.maxScrollExtent);
            if ((to - p.pixels).abs() > 1) p.jumpTo(to);
          }
        }
        if (mounted && _scroll.hasClients) _updateLatest(_scroll.position);
        return true;
      }
      if (!_scroll.hasClients) return false;
      final built = _hosts.keys.where((k) => _hosts[k]!.mounted);
      if (built.isEmpty) return false;
      final up = piece < built.reduce(math.min);
      final p = _scroll.position;
      final to = (p.pixels + (up ? -1 : 1) * p.viewportDimension * 0.8).clamp(p.minScrollExtent, p.maxScrollExtent);
      _scroll.following = false;
      if (to != p.pixels) p.jumpTo(to);
      await SchedulerBinding.instance.endOfFrame;
    }
    return false;
  }

  /// Scrolls the turn at [row], which is built, to the top as the eye follows.
  /// What was scrolled past to find it went by fast; this is where it slows down.
  Future<void> _glideTo(BuildContext row) async {
    final mine = _gliding = ++_glides;
    // Rows are measured on the way, and it can move.
    for (var i = 0; i < 4; i++) {
      final box = row.mounted ? row.findRenderObject() : null, port = mounted ? context.findRenderObject() : null;
      if (box is! RenderBox || !box.attached || port == null || !_scroll.hasClients) break;
      final p = _scroll.position, top = box.localToGlobal(Offset.zero, ancestor: port).dy;
      final to = (p.pixels + top - .05 * p.viewportDimension).clamp(p.minScrollExtent, p.maxScrollExtent);
      if ((to - p.pixels).abs() <= 1) break;
      await p.animateTo(
        to,
        duration: Duration(milliseconds: i == 0 ? 420 : 120),
        curve: i == 0 ? Curves.easeOutCubic : Curves.easeOut,
      );
      // Someone scrolls, or goes somewhere else.
      if (!mounted || !_scroll.hasClients || _glides != mine || (_scroll.position.pixels - to).abs() > 1) break;
    }
    if (!mounted || _glides != mine) return;
    _gliding = null;
    if (_scroll.hasClients) _updateLatest(_scroll.position);
  }

  void _updateLatest(ScrollMetrics m) {
    final show = !_scroll.following && _gliding == null && m.maxScrollExtent - m.pixels > LiveChatList.followSlop;
    if (show == _showLatest.value) return;
    // Scrolling can start or end during layout.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _updateLatest(_scroll.position);
      });
      return;
    }
    _showLatest.value = show;
  }

  void _checkTop({required bool user}) {
    if (!mounted || !_scroll.hasClients) return;
    final v = widget.view;
    if (widget.onLoadOlder == null || !v.olderAvailable || v.loadingOlder || v.turns.isEmpty) return;
    if (_asked || (_stalled && !user)) return;
    final p = _scroll.position;
    if (!p.hasContentDimensions || !p.hasViewportDimension) return;
    if (p.pixels - p.minScrollExtent < LiveChatList.olderAhead * p.viewportDimension) {
      _stalled = false;
      _asked = true;
      widget.onLoadOlder!();
    }
  }

  // ------------------------------------------------------------ rows

  /// Keeps every row in the list it was drawn in (see the file comment).
  void _place(List<SyncTurn> turns) {
    if (turns.isEmpty) {
      _lastLowest = null;
      return;
    }
    final lo = turns.first.ix, hi = turns.last.ix;
    final split = _split;
    if (split == null) {
      // A turn still being written grows downward, in the newer list.
      // (Its last piece: what is above it is drawn only when scrolled to.)
      _split = turns.last.done ? (hi + 1) * _span : hi * _span + _pieces(turns.last) - 1;
    } else {
      // The older list was empty: turns from now on below the lowest go there.
      final last = _lastLowest;
      if (last != null && last * _span >= split) _split = last * _span;
      // Rewound below the line: everything left is older.
      if ((hi + 1) * _span < _split!) _split = (hi + 1) * _span;
    }
    _lastLowest = lo;
  }

  static int _pieces(SyncTurn t) {
    final rows = t.json['rows'];
    // Rows left out of a very long turn have their (empty) pieces too, so
    // nothing moves to another piece when they come.
    final n = rows is List ? t.cut + rows.length : 0;
    if (n <= LiveChatList.pieceRows || t.json['div'] is String) return 1;
    return (n / LiveChatList.pieceRows).ceil();
  }

  List<ChatBlock> _blocksOf(SyncTurn t, int piece) {
    final id = t.ix * _span + piece;
    final c = _blocks.remove(id);
    if (c != null && ((c.turn.h == t.h && c.turn.cut == t.cut) || _samePiece(c.turn, t, piece))) {
      c.turn = t;
      _blocks[id] = c; // most recent last
      return c.blocks;
    }
    final rows = Map<Json, List<ChatBlock>>.identity();
    final last = piece == _pieces(t) - 1;
    final b = turnBlocks(
      t.json,
      style: widget.markdownStyle,
      onTapLink: widget.onTapLink,
      key: '${t.ix}',
      from: piece * LiveChatList.pieceRows,
      to: last ? null : (piece + 1) * LiveChatList.pieceRows,
      rowBlocks: (r, key) =>
          rows[r] = c?.rows[r] ?? liveRowBlocks(r, key, widget.markdownStyle, widget.onTapLink),
    );
    _blocks[id] = _Blocks(t, rows, b);
    return b;
  }

  /// Nothing drawn in this piece differs between two versions of its turn.
  /// (The last piece is made again: the line under the reply is on it.)
  static bool _samePiece(SyncTurn a, SyncTurn b, int piece) {
    if (piece >= _pieces(a) - 1 || piece >= _pieces(b) - 1) return false;
    final was = a.json['rows'] as List, now = b.json['rows'] as List;
    for (var i = piece * LiveChatList.pieceRows; i < (piece + 1) * LiveChatList.pieceRows; i++) {
      final x = i < a.cut ? null : was[i - a.cut], y = i < b.cut ? null : now[i - b.cut];
      if (!identical(x, y)) return false;
    }
    if (piece > 0) return true;
    if (a.cut != b.cut) return false;
    // Your message is on the first piece.
    for (final k in const ['k', 'u', 'c', 'fl', 'i', 'ims', 'ts']) {
      final x = a.json[k], y = b.json[k];
      if (x is List && y is List ? !listEquals(x, y) : x != y) return false;
    }
    return true;
  }

  /// The margin under the last block of [t] before [piece] (null = at its end).
  double _bottomOf(SyncTurn t, [int? piece]) {
    for (var c = (piece ?? _pieces(t)) - 1; c >= 0; c--) {
      final b = _blocksOf(t, c);
      if (b.isNotEmpty) return b.last.bottom;
    }
    return 0;
  }

  static double _gap(double? above, List<ChatBlock> blocks) {
    if (blocks.isEmpty) return 0;
    return above == null ? blocks.first.top : math.max(above, blocks.first.top);
  }

  Widget _wrap(Widget child) {
    final w = widget;
    if (w.contentPadding != EdgeInsets.zero) child = Padding(padding: w.contentPadding, child: child);
    if (w.maxWidth != null) {
      child = Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: w.maxWidth!),
          child: SizedBox(width: double.infinity, child: child),
        ),
      );
    }
    return child;
  }

  /// The day divider above turn [p] ([dayBreak]), or null.
  String? _dayOf(List<SyncTurn> turns, int p) {
    final ms = turnTime(turns[p].json);
    if (ms == null) return null;
    int? prev;
    for (var i = p - 1; i >= 0 && prev == null; i--) {
      prev = turnTime(turns[i].json);
    }
    // The first turn held is only "first" when nothing older exists.
    if (prev == null && p > 0) return null;
    if (prev == null && !widget.view.atTop) return null;
    return dayBreak(prev, ms, now: (widget.now ?? DateTime.now)());
  }

  Widget _turnRow(List<SyncTurn> turns, int p, int piece) {
    final t = turns[p];
    final id = t.ix * _span + piece;
    final day = piece == 0 ? _dayOf(turns, p) : null;
    final own = _blocksOf(t, piece);
    final blocks = day == null ? own : [ChatDivider(day, key: const ValueKey('day')).dayBlock(), ...own];
    final gap = _gap(piece > 0 ? _bottomOf(t, piece) : (p == 0 ? null : _bottomOf(turns[p - 1])), blocks);
    final c = _rows.remove(id);
    if (c != null && identical(c.blocks, own) && c.gap == gap && c.day == day) {
      _rows[id] = c; // most recent last
      return c.widget;
    }
    final row = KeyedSubtree(
      key: ValueKey(piece == 0 ? 't${t.ix}' : 't${t.ix}.$piece'),
      child: _RowHost(
        id: id,
        hosts: _hosts,
        child: _holdable(t.ix, _wrap(TurnView(blocks: blocks, gapTop: gap))),
      ),
    );
    _rows[id] = _Row(own, gap, day, row);
    return row;
  }

  /// Holding Claude's reply opens its menu (your bubble takes its own).
  Widget _holdable(int ix, Widget row) => Listener(
    onPointerDown: (_) => _ui.pressedLink = null,
    child: !ChatLook.holdForMenu ? row : GestureDetector(
      onLongPressStart: (d) {
        final open = _ui.onPress;
        final turns = widget.view.turns;
        if (turns.isEmpty || ix < turns.first.ix || ix > turns.last.ix) return;
        final text = replyText(turns[ix - turns.first.ix].json), link = _ui.pressedLink;
        if (open == null || (text.isEmpty && link == null)) return;
        open(context, ChatPress(at: d.globalPosition, text: text, link: link, copyKey: '$ix:r'));
      },
      child: row,
    ),
  );

  void _retry(String cid) => widget.onRetry?.call(cid);

  Widget _sendRow(PendingSend s, double? above) {
    final blocks = pendingBlocks(s, onRetry: () => _retry(s.cid), onCancel: () => widget.onCancel?.call(s.cid));
    final gap = _gap(above, blocks);
    final c = _sendRows[s.cid];
    if (c != null && identical(c.send, s) && c.gap == gap) return c.widget;
    if (c == null) {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => syncLog(() => 'bubble cid=${s.cid} send-tap+${syncSince('send-tap')}ms'),
      );
    }
    final row = KeyedSubtree(
      key: ValueKey('s:${s.cid}'),
      child: _wrap(TurnView(blocks: blocks, gapTop: gap)),
    );
    _sendRows[s.cid] = _SendRow(s, gap, row);
    return row;
  }

  void _trim(List<SyncTurn> turns, List<PendingSend> sends) {
    // Least recently built first (the maps keep insertion order and a hit
    // moves its entry to the end).
    void cap<V>(Map<int, V> m) {
      if (m.length <= LiveChatList.cacheMax) return;
      final drop = m.keys.take(m.length - LiveChatList.cacheMax).toList();
      for (final k in drop) {
        m.remove(k);
      }
    }

    cap(_blocks);
    cap(_rows);
    LiveChatList.cachedForTest = math.max(_blocks.length, _rows.length);
    if (_sendRows.length > sends.length) {
      final live = {for (final s in sends) s.cid};
      _sendRows.removeWhere((cid, _) => !live.contains(cid));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final v = w.view;
    final turns = v.turns;
    final sends = v.sends;
    final extra = w.extra;
    _ui.keepTop = _keepTop;
    _place(turns);
    _trim(turns, sends);

    final lo = turns.isEmpty ? 0 : turns.first.ix;
    // starts[p]: pieces of the turns before turn p.
    final starts = List<int>.filled(turns.length + 1, 0);
    for (var p = 0; p < turns.length; p++) {
      starts[p + 1] = starts[p] + _pieces(turns[p]);
    }
    final pieces = starts.last;
    int? place(int ix, int piece) {
      final p = ix - lo;
      if (p < 0 || p >= turns.length || piece >= starts[p + 1] - starts[p]) return null;
      return starts[p] + piece;
    }

    Widget row(int i) {
      var a = 0, b = turns.length - 1;
      while (a < b) {
        final mid = (a + b + 1) >> 1;
        starts[mid] <= i ? a = mid : b = mid - 1;
      }
      return _turnRow(turns, a, i - starts[a]);
    }

    int? placeOf(String key) {
      final dot = key.indexOf('.');
      final ix = int.tryParse(key.substring(1, dot < 0 ? null : dot));
      final piece = dot < 0 ? 0 : int.tryParse(key.substring(dot + 1));
      return ix == null || piece == null ? null : place(ix, piece);
    }

    // Pieces in the older list.
    var k = 0;
    if (turns.isNotEmpty) {
      final p = _split! ~/ _span - lo;
      if (p >= turns.length) {
        k = pieces;
      } else if (p >= 0) {
        k = math.min(starts[p] + _split! % _span, starts[p + 1]);
      }
    }
    final spinner = v.loadingOlder && turns.isNotEmpty;
    final olderCount = k + (spinner ? 1 : 0);
    final newerTurns = pieces - k;
    final newerCount = newerTurns + sends.length + extra.length;

    double? lastTurnBottom() => turns.isEmpty ? null : _bottomOf(turns.last);

    // Older list: index 0 sits on the line, higher indices go up.
    Widget olderItem(BuildContext context, int i) {
      if (i == k) return const _OlderSpinner(key: ValueKey('older-spinner'));
      return row(k - 1 - i);
    }

    int? olderIndex(Key key) {
      if (key is! ValueKey<String>) return null;
      final s = key.value;
      if (s == 'older-spinner') return spinner ? k : null;
      if (!s.startsWith('t')) return null;
      final at = placeOf(s);
      return at != null && at < k ? k - 1 - at : null;
    }

    final sendIndex = {for (var i = 0; i < sends.length; i++) sends[i].cid: i};
    final extraIndex = {for (var i = 0; i < extra.length; i++) ?extra[i].key: i};

    Widget newerItem(BuildContext context, int j) {
      if (j < newerTurns) return row(k + j);
      j -= newerTurns;
      if (j < sends.length) {
        return _sendRow(sends[j], j == 0 ? lastTurnBottom() : TimeRow.bottom);
      }
      j -= sends.length;
      final b = extra[j];
      final above = j > 0 ? extra[j - 1].bottom : (sends.isNotEmpty ? TimeRow.bottom : lastTurnBottom());
      return KeyedSubtree(
        key: b.key,
        child: _wrap(TurnView(blocks: [b], gapTop: _gap(above, [b]))),
      );
    }

    int? newerIndex(Key key) {
      final e = extraIndex[key];
      if (e != null) return newerTurns + sends.length + e;
      if (key is! ValueKey<String>) return null;
      final s = key.value;
      if (s.startsWith('s:')) {
        final i = sendIndex[s.substring(2)];
        return i == null ? null : newerTurns + i;
      }
      if (!s.startsWith('t')) return null;
      final at = placeOf(s);
      return at != null && at >= k ? at - k : null;
    }

    final trailing = extra.isNotEmpty
        ? extra.last.bottom
        : sends.isNotEmpty
        ? TimeRow.bottom
        : (lastTurnBottom() ?? 0);
    final side = EdgeInsets.only(left: w.padding.left, right: w.padding.right);

    return ChatScope(
      ui: _ui,
      child: ChatStepsScope(
        steps: v.steps,
        asks: v.stepAsks,
        child: _stack(olderItem, olderCount, olderIndex, newerItem, newerCount, newerIndex, trailing, side),
      ),
    );
  }

  Widget _stack(
    NullableIndexedWidgetBuilder olderItem,
    int olderCount,
    ChildIndexGetter olderIndex,
    NullableIndexedWidgetBuilder newerItem,
    int newerCount,
    ChildIndexGetter newerIndex,
    double trailing,
    EdgeInsets side,
  ) {
    final w = widget;
    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: _onMetrics,
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: ChatLook.scrolling(CustomScrollView(
              controller: _scroll,
              physics: w.physics,
              center: _centerKey,
              anchor: 1,
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: w.padding.top)),
                SliverPadding(
                  padding: side,
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      olderItem,
                      childCount: olderCount,
                      findChildIndexCallback: olderIndex,
                      addAutomaticKeepAlives: false,
                      // No per-row layers: SnapBox needs absolute paint offsets.
                      addRepaintBoundaries: false,
                    ),
                  ),
                ),
                SliverPadding(
                  key: _centerKey,
                  padding: side,
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      newerItem,
                      childCount: newerCount,
                      findChildIndexCallback: newerIndex,
                      addAutomaticKeepAlives: false,
                      addRepaintBoundaries: false,
                    ),
                  ),
                ),
                SliverToBoxAdapter(child: SizedBox(height: w.padding.bottom + trailing)),
              ],
            )),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: _pinned,
          builder: (context, pin, _) => Positioned(
            left: 0,
            right: 0,
            top: pin?.shift ?? 0,
            child: pin == null
                ? const SizedBox.shrink()
                : PinnedMessage(
                    pin.text,
                    bubbleKey: _pinKey,
                    maxWidth: w.maxWidth == null ? null : w.maxWidth! + side.horizontal,
                    side: side.horizontal / 2 + w.contentPadding.horizontal / 2,
                    onTap: () => unawaited(_reveal(pin.ix, glide: ChatLook.glides)),
                  ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 10,
          child: ValueListenableBuilder<bool>(
            valueListenable: _showLatest,
            builder: (context, show, _) =>
                show ? Center(child: LatestButton(onTap: () => unawaited(_glide()))) : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

/// Keeps the context of a turn row while it is built (for [LiveChatController.revealTurn]).
class _RowHost extends StatefulWidget {
  const _RowHost({required this.id, required this.hosts, required this.child});

  final int id;
  final Map<int, BuildContext> hosts;
  final Widget child;

  @override
  State<_RowHost> createState() => _RowHostState();
}

class _RowHostState extends State<_RowHost> {
  @override
  void initState() {
    super.initState();
    widget.hosts[widget.id] = context;
  }

  @override
  void dispose() {
    if (widget.hosts[widget.id] == context) widget.hosts.remove(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// One turn (or pending message) of the live list: its blocks with their
/// margins collapsed, and the collapsed gap to the row above.
class TurnView extends StatelessWidget {
  const TurnView({super.key, required this.blocks, required this.gapTop});

  final List<ChatBlock> blocks;
  final double gapTop;

  /// Builds so far (tests check that unchanged rows are not built again).
  @visibleForTesting
  static int builds = 0;

  @override
  Widget build(BuildContext context) {
    builds++;
    final column = BlockColumn(blocks, keepOuter: false);
    return gapTop > 0 ? Padding(padding: EdgeInsets.only(top: gapTop), child: column) : column;
  }
}

/// The row at the top while older turns are on their way.
class _OlderSpinner extends StatelessWidget {
  const _OlderSpinner({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 40,
    child: Center(
      child: SizedBox.square(
        dimension: 16,
        child: CircularProgressIndicator(strokeWidth: 2, color: PdColors.muted),
      ),
    ),
  );
}

/// Your message pinned at the top (desktop `.cu-pinned`): one line, "…" when
/// there is more, on the right, over a fade so what scrolls under it stays readable.
class PinnedMessage extends StatelessWidget {
  const PinnedMessage(this.text, {super.key, this.bubbleKey, this.maxWidth, this.side = 16, this.onTap});

  final String text;

  /// On the bubble itself (its height places the pin).
  final Key? bubbleKey;
  final double? maxWidth;

  /// Room left and right of the messages.
  final double side;
  final VoidCallback? onTap;

  /// The message on one line; only its start is ever seen.
  static String oneLine(String t) =>
      (t.length > 600 ? t.substring(0, 600) : t).trim().replaceAll(RegExp(r'\s+'), ' ');

  @override
  Widget build(BuildContext context) {
    final main = ChatLook.accentOf(context).main;
    final bubble = Semantics(
      button: true,
      label: 'Go to this message',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          key: bubbleKey,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Color.lerp(PdColors.bg, main, .14),
            border: Border.all(color: Color.lerp(PdColors.border, main, .35)!),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(12),
              topRight: Radius.circular(12),
              bottomRight: Radius.circular(3),
              bottomLeft: Radius.circular(12),
            ),
            boxShadow: const [BoxShadow(color: PdColors.shadow50, blurRadius: 14, offset: Offset(0, 4))],
          ),
          child: Text.rich(
            ChatLook.span(oneLine(text), MdStyle.chat.text(size: PdFontSize.s13_5)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MdStyle.chat.text(size: PdFontSize.s13_5),
          ),
        ),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [.55, 1],
                  colors: [PdColors.bg, PdColors.bg.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.topCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth ?? double.infinity),
            child: Padding(
              padding: EdgeInsets.fromLTRB(side, 6, side, 12),
              child: LayoutBuilder(
                builder: (context, c) => Align(
                  alignment: Alignment.centerRight,
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: math.min(c.maxWidth * .85, 700)),
                    child: bubble,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// "↓ Latest", centred 10 px above the composer: the same pill as
/// [BackgroundPill], which can be right under it.
class LatestButton extends StatelessWidget {
  const LatestButton({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Jump to the latest message',
    child: Material(
      color: PdColors.elev,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PdRadius.r16),
        side: const BorderSide(color: PdColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.fromLTRB(11, 0, 14, 0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(PdIcons.arrowDown, size: 14, color: PdColors.softText),
              const SizedBox(width: 5),
              Text(
                'Latest',
                style: MdStyle.chat.text(size: PdFontSize.s13, color: PdColors.softText).copyWith(height: 1.35),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Scroll controller whose position follows the bottom while [following].
class _FollowController extends ScrollController {
  bool following = true;
  int _fixes = 0;

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) =>
      _FollowPosition(this, physics: physics, context: context, oldPosition: oldPosition);
}

class _FollowPosition extends ScrollPositionWithSingleContext {
  _FollowPosition(this.owner, {required super.physics, required super.context, super.oldPosition});

  final _FollowController owner;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final o = owner;
    // At the bottom: content that grew (a new or longer turn) is followed in
    // this layout, so no frame shows the old position. Not while the user
    // drags or flings, and a bounded number of times per frame (lazy rows
    // estimate their extent, which can settle over a few passes).
    if (o.following &&
        hasPixels &&
        (pixels - maxScrollExtent).abs() > 0.01 &&
        !(activity?.isScrolling ?? false) &&
        o._fixes < 6) {
      if (o._fixes++ == 0) SchedulerBinding.instance.addPostFrameCallback((_) => o._fixes = 0);
      correctPixels(maxScrollExtent);
      return false;
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}

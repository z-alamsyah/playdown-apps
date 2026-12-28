// One terminal session of a computer, mirrored on this device (TERM-1).
// Ported from the Tauri app (`PhoneTerminal.svelte`, `RemoteTerminal.svelte`)
// over the companion's v1 terminal ops:
//
//   attach {id}            → scrollback {id, data:b64}: the 64 KiB ring plus a
//                            DEC-mode restore suffix. EVERY scrollback is a full
//                            replacement: a fresh screen, then the replay.
//   output {id, data:b64}  live bytes (decoded with one chunked UTF-8 decoder,
//                            so a character split across frames stays whole)
//   input  {id, data:b64}  what this device types (never when view-only)
//   resize {id, cols, rows} 250 ms after the size settles, and after every
//                            attach (its SIGWINCH makes a TUI redraw at this
//                            width); never when view-only
//   detach {id}            when the last view closes (S-C8 / S-D8; an older
//                            companion ignores the op)
//
// Re-attached when the link (re)opens and when the app comes back to the
// front. The bell vibrates (when the pref says so) except while a replay is
// written, so old bells in the scrollback stay quiet.
//
// A terminal just made may be listed before its shell runs on the computer:
// its replay is empty and whatever is typed or resized is lost there. Until
// the first byte arrives the app asks again now and then, and says so
// ([PdTerminal.wait]); the size is sent again once the shell is there.
//
// Owner: W3-C (terminal).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:xterm/xterm.dart';


import '../../data/sync/models.dart' show Json;
import 'term_link.dart';

/// The modifier keys of the key row: armed by a tap, used by the next key.
enum TermModifier { ctrl, alt }

/// Whether the terminal has shown anything yet: [starting] right after an
/// empty replay, [silent] when nothing came for a while.
enum TermWait { none, starting, silent }

class PdTerminal extends ChangeNotifier {
  PdTerminal({
    required this.link,
    required this.id,
    this.maxLines = 5000,
    this.resizeDelay = const Duration(milliseconds: 250),
    this.askAgain = const Duration(seconds: 2),
    this.silentAfter = const Duration(seconds: 6),
    this.vibrate,
  }) {
    _terminal = _make(null);
    link.attachments.hold(id);
    _offs.addAll([
      link.on('scrollback', _onScrollback),
      link.on('output', _onOutput),
      link.on('open', (_) {
        _attach();
        notifyListeners();
      }),
      link.on('close', (_) {
        _stopWaiting();
        notifyListeners();
      }),
      // Access may change with a new hello (view-only on / off).
      link.on('hello', (_) => notifyListeners()),
    ]);
    _attach();
  }

  final TermLink link;

  /// The terminal session id on the computer (`t1`).
  final String id;
  final int maxLines;
  final Duration resizeDelay;

  /// While the terminal is still empty: how often it is attached again (five
  /// times less often once it is [TermWait.silent]), and when it is silent.
  final Duration askAgain;
  final Duration silentAfter;

  /// Called for a bell outside a replay when [vibrateOnBell] is on.
  final void Function()? vibrate;

  /// "Vibrate on bell" (TERM-2): set by the view from the prefs.
  bool vibrateOnBell = true;

  late Terminal _terminal;
  final _offs = <void Function()>[];
  _Utf8Chunks _decoder = _Utf8Chunks();
  Timer? _resizeTimer;
  bool _forceResize = false;
  (int, int)? _sentSize;
  bool _replaying = false;
  bool _keyRow = false;
  bool _disposed = false;
  final _armed = <TermModifier>{};

  /// The screen. It is replaced by a fresh one on every `scrollback`.
  Terminal get terminal => _terminal;

  bool get online => link.online;

  /// This device may only look: no typing, no resize.
  bool get viewOnly => link.viewOnly;

  /// May type now (connected, not view-only).
  bool get canType => online && !viewOnly;

  bool isArmed(TermModifier m) => _armed.contains(m);

  /// How many replays (scrollbacks) have been written.
  int get replays => _replays;
  int _replays = 0;

  // -------------------------------------------------------------- waiting
  /// Nothing has come from the terminal yet.
  TermWait get wait => _wait;
  TermWait _wait = TermWait.none;
  bool _alive = false;
  Timer? _again;
  Timer? _silent;

  /// An empty replay: the shell may not run yet.
  void _nothingYet() {
    if (_alive || _disposed || _asleep || !link.online) return;
    if (_wait == TermWait.none) _wait = TermWait.starting;
    _silent ??= Timer(silentAfter, () {
      _wait = TermWait.silent;
      notifyListeners();
    });
    _again?.cancel();
    _again = Timer(_wait == TermWait.silent ? askAgain * 5 : askAgain, _attach);
  }

  void _stopWaiting() {
    _again?.cancel();
    _silent?.cancel();
    _again = _silent = null;
    _wait = TermWait.none;
  }

  /// The first bytes. The size sent before them went nowhere.
  void _cameAlive() {
    if (_alive) return;
    _alive = true;
    if (_wait == TermWait.none) return;
    _stopWaiting();
    _forceResize = true;
    _scheduleResize();
    notifyListeners();
  }

  // ------------------------------------------------------------- terminal
  Terminal _make((int, int)? size) {
    final t = PdXterm(maxLines: maxLines);
    if (size != null) t.resize(size.$1, size.$2);
    t.onOutput = _typed;
    t.onBell = _bell;
    t.onResize = (w, h, _, _) => _scheduleResize();
    return t;
  }

  void _retire(Terminal t) {
    t.onOutput = null;
    t.onBell = null;
    t.onResize = null;
  }

  // --------------------------------------------------------------- events
  void _onScrollback(Json ev) {
    if (ev['id'] != id) return;
    final bytes = _bytes(ev['data']);
    if (bytes == null) return;
    if (bytes.isEmpty) {
      _nothingYet();
      // Asked again and still empty: the empty screen stays as it is.
      if (!_alive && _replays > 0) return;
    } else {
      _cameAlive();
    }
    final old = _terminal;
    final fresh = _make((old.viewWidth, old.viewHeight));
    _decoder = _Utf8Chunks();
    _replaying = true;
    try {
      fresh.write(_decoder.add(bytes));
    } finally {
      _replaying = false;
    }
    _retire(old);
    _terminal = fresh;
    _replays++;
    if (!_disposed) notifyListeners();
  }

  void _onOutput(Json ev) {
    if (ev['id'] != id) return;
    final bytes = _bytes(ev['data']);
    if (bytes == null) return;
    if (bytes.isNotEmpty) _cameAlive();
    _terminal.write(_decoder.add(bytes));
  }

  static List<int>? _bytes(Object? data) {
    if (data is! String) return null;
    try {
      return base64Decode(data);
    } on FormatException {
      return null;
    }
  }

  void _bell() {
    if (_replaying || !vibrateOnBell) return;
    vibrate?.call();
  }

  // --------------------------------------------------------- attach/resize
  void _attach() {
    if (_disposed || _asleep || !link.online) return;
    link.send({'op': 'attach', 'id': id});
    // The resize after the replay makes a TUI redraw at this width.
    _forceResize = true;
    _scheduleResize();
  }

  /// The app is in front again: start over from a fresh replay.
  void resumed() {
    if (_asleep) link.attachments.hold(id);
    _asleep = false;
    _attach();
  }

  bool _asleep = false;

  /// The app is off screen for a while: no output until [resumed].
  void sleep() {
    if (_disposed || _asleep) return;
    _asleep = true;
    _stopWaiting();
    if (link.attachments.release(id) == 0 && link.online) link.send({'op': 'detach', 'id': id});
  }

  void _scheduleResize() {
    if (_disposed || link.viewOnly) return;
    _resizeTimer?.cancel();
    _resizeTimer = Timer(resizeDelay, _sendResize);
  }

  void _sendResize() {
    _resizeTimer = null;
    if (_disposed || link.viewOnly || !link.online) return;
    final size = (_terminal.viewWidth.clamp(1, 500), _terminal.viewHeight.clamp(1, 300));
    if (!_forceResize && size == _sentSize) return;
    if (link.send({'op': 'resize', 'id': id, 'cols': size.$1, 'rows': size.$2})) {
      _sentSize = size;
      _forceResize = false;
    }
  }

  // ---------------------------------------------------------------- input
  /// Everything the screen emits (keyboard, paste, mouse reports, the key
  /// row) goes here. Keyboard text takes an armed Ctrl / Alt.
  void _typed(String data) {
    // Answers the screen gives to queries inside an old replay (cursor
    // position, device attributes) would reach the program as typed text.
    if (_replaying || !canType) return;
    var d = data;
    if (!_keyRow && _armed.isNotEmpty) {
      d = applyModifiers(d, ctrl: _armed.contains(TermModifier.ctrl), alt: _armed.contains(TermModifier.alt));
      _release();
    }
    _send(d);
  }

  void _send(String d) {
    if (d.isEmpty) return;
    link.send({'op': 'input', 'id': id, 'data': base64Encode(utf8.encode(d))});
  }

  /// Sticky Ctrl / Alt: a tap arms it for the next key, a second tap disarms.
  void toggle(TermModifier m) {
    if (!_armed.remove(m)) _armed.add(m);
    notifyListeners();
  }

  void _release() {
    if (_armed.isEmpty) return;
    _armed.clear();
    notifyListeners();
  }

  /// A key of the key row ([termKeyLabels]). Ctrl / Alt toggle; the others
  /// are sent with the armed modifiers, which then release.
  void key(String label) {
    switch (label) {
      case 'ctrl':
        return toggle(TermModifier.ctrl);
      case 'alt':
        return toggle(TermModifier.alt);
    }
    if (!canType) return;
    final ctrl = _armed.contains(TermModifier.ctrl);
    final alt = _armed.contains(TermModifier.alt);
    final raw = switch (label) {
      '^C' => '\x03',
      '^D' => '\x04',
      '^Z' => '\x1a',
      _ => null,
    };
    final seq = raw != null ? (alt ? '\x1b$raw' : raw) : keySequence(label, ctrl: ctrl, alt: alt, appCursor: _terminal.cursorKeysMode);
    if (seq != null) _send(seq);
    _release();
  }

  /// Pastes [text] (wrapped when the program asked for bracketed paste).
  void paste(String text) {
    if (!canType || text.isEmpty) return;
    _keyRow = true;
    try {
      _terminal.paste(text);
    } finally {
      _keyRow = false;
    }
  }

  /// Types [text] as if keyed in, then Enter a beat later when [enter].
  void typeText(String text, {bool enter = false}) {
    if (!canType) return;
    if (text.contains(RegExp('[\r\n]'))) {
      paste(text);
    } else {
      _send(text);
    }
    if (enter) {
      Timer(const Duration(milliseconds: 120), () {
        if (!_disposed && canType) _send('\r');
      });
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _stopWaiting();
    _resizeTimer?.cancel();
    for (final off in _offs) {
      off();
    }
    _offs.clear();
    _retire(_terminal);
    // The last view of this terminal on this device: stop its output here
    // and give the desktop its size back (S-C8 / S-D8).
    if (!_asleep && link.attachments.release(id) == 0 && link.online) link.send({'op': 'detach', 'id': id});
    super.dispose();
  }
}

/// Ctrl / Alt applied to keyboard text: Ctrl turns a letter (and @ [ \ ] ^ _
/// ? space) into its control character; Alt puts ESC in front.
String applyModifiers(String data, {required bool ctrl, required bool alt}) {
  var d = data;
  if (ctrl && d.length == 1) {
    final c = d.codeUnitAt(0);
    if (c >= 0x61 && c <= 0x7a) {
      d = String.fromCharCode(c - 0x60); // a–z
    } else if (c >= 0x40 && c <= 0x5f) {
      d = String.fromCharCode(c - 0x40); // @ A–Z [ \ ] ^ _
    } else if (c == 0x20) {
      d = '\x00';
    } else if (c == 0x3f) {
      d = '\x7f';
    }
  }
  if (alt) d = '\x1b$d';
  return d;
}

/// One UTF-8 decoder across chunks: a character split between two frames
/// is held until its last byte arrives; bad bytes become U+FFFD.
class _Utf8Chunks {
  _Utf8Chunks() {
    _sink = const Utf8Decoder(allowMalformed: true).startChunkedConversion(StringConversionSink.fromStringSink(_out));
  }

  final _out = StringBuffer();
  late final ByteConversionSink _sink;

  String add(List<int> bytes) {
    _sink.add(bytes);
    final s = _out.toString();
    _out.clear();
    return s;
  }
}

/// The bytes of a key-row key ([label]) with Ctrl / Alt, xterm style:
/// arrows / Home / End are `ESC [ X` (`ESC O X` in application cursor mode,
/// `ESC [ 1 ; m X` with a modifier), PgUp / PgDn `ESC [ 5 ~` / `ESC [ 6 ~`
/// (`ESC [ 5 ; m ~`); Esc, Tab and Enter take Alt as an ESC in front.
String? keySequence(String label, {bool ctrl = false, bool alt = false, bool appCursor = false}) {
  final m = ctrl && alt ? 7 : (ctrl ? 5 : (alt ? 3 : 0));
  final cursor = const {'↑': 'A', '↓': 'B', '→': 'C', '←': 'D', 'home': 'H', 'end': 'F'}[label];
  if (cursor != null) {
    if (m != 0) return '\x1b[1;$m$cursor';
    return appCursor ? '\x1bO$cursor' : '\x1b[$cursor';
  }
  final tilde = const {'pgup': '5', 'pgdn': '6'}[label];
  if (tilde != null) return m != 0 ? '\x1b[$tilde;$m~' : '\x1b[$tilde~';
  final plain = const {'esc': '\x1b', 'tab': '\t', '↵': '\r'}[label];
  if (plain == null) return null;
  return alt ? '\x1b$plain' : plain;
}

/// The xterm [Terminal] with one change: typed text sends Enter as CR.
///
/// The iOS keyboard's Return reaches the terminal as the text "\n" (xterm's
/// text input uses the newline action), while a terminal's Enter is "\r"
/// (a hardware Enter and the key row already send it). Programs in raw mode
/// (Claude Code, vim, the fake's shell) read "\n" as Ctrl+J, so on iPhone
/// and iPad Return did nothing. Only text input is mapped: a hardware Ctrl+J
/// arrives through key input and stays "\n". Pastes without bracketed paste
/// also go through here and get CR line ends, as in xterm.
class PdXterm extends Terminal {
  PdXterm({super.maxLines});

  @override
  void textInput(String text) => super.textInput(text.replaceAll('\r\n', '\r').replaceAll('\n', '\r'));
}

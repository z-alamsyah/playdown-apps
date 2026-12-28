// Voice input (CHAT-4, P4e): on-device speech to text into the composer.
//
// P4e: tap the mic = voice on (red border, "● 0:07" timer, waveform,
// "Listening…", the words appear as you speak, words not settled yet in
// grey). ■ = voice off, the text stays in the composer to edit and Send.
// ✕ = cancel and discard. Send while recording = stop and send at once.
// When the phone cannot record in the app: "Use the microphone on your
// keyboard to dictate." (the Tauri app's text). When the recognizer ends by
// itself (a long silence) the text stays, as ■ (Tauri `onend`). The language
// is a button in the voice row: a tap goes on in the other one.
//
// The engine is `speech_to_text` behind [VoiceEngine] so the session logic is
// tested without a device.
//
// Owner: W3-B (composer).

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../app/di/di.dart';
import '../../data/mock/fixtures.dart' show Mock;
import '../../data/sync/clock.dart';
import '../../ui/chat/composer.dart' show ComposerVoice;
import '../prefs/prefs_store.dart';
import 'composer_texts.dart';

/// A language voice input can listen for.
enum VoiceLanguage {
  indonesian('id-ID', 'Indonesia'),
  english('en-US', 'English');

  const VoiceLanguage(this.id, this.label);

  /// BCP 47, as the recognizer takes it.
  final String id;
  final String label;

  VoiceLanguage get next => values[(index + 1) % values.length];
}

/// The language picked in the voice row; unset = [voiceLanguageGuess].
final voiceLanguagePref = PrefKey<VoiceLanguage?>.custom(
  'voice.language',
  null,
  (j) => VoiceLanguage.values.where((l) => l.id == j).firstOrNull,
);

/// Until one is picked: Indonesian when the phone is used in Indonesian or in
/// Indonesia, whatever language its menus are in. The recognizer itself would
/// take the language of the menus, and write Indonesian speech as English.
VoiceLanguage voiceLanguageGuess(List<Locale> phone, String timeZone) =>
    phone.any((l) => l.languageCode == 'id' || l.countryCode == 'ID') || const {'WIB', 'WITA', 'WIT'}.contains(timeZone)
    ? VoiceLanguage.indonesian
    : VoiceLanguage.english;

/// A speech recognizer. [start] reports every result as the whole text heard
/// since then ([onWords]; `isFinal`: these words are settled, more may
/// follow), the input level ([onLevel], any scale), an error that ended it,
/// and the end of listening ([onDone]).
abstract class VoiceEngine {
  /// false: the phone cannot record here (no recognizer, or no permission).
  Future<bool> start({
    required String language,
    required void Function(String words, bool isFinal) onWords,
    required void Function(double level) onLevel,
    required void Function(String error, bool permanent) onError,
    required void Function() onDone,
  });

  /// Goes on in another language; what was heard so far stays.
  Future<void> setLanguage(String language);

  /// Stops listening (a last result may follow).
  Future<void> stop();

  /// Stops and drops what was heard.
  Future<void> cancel();
}

/// `speech_to_text`: dictation mode, partial results, up to 5 minutes.
///
/// Android's recognizer ends at the first pause, and the plugin tells only
/// [pause] later, with the microphone already off. So every final result
/// starts the next listen at once and the texts are joined: to the person it
/// is one recording, until nothing is said for [idle].
///
/// Within one listen a recognizer may also forget its text at a pause and go
/// on with only the new words (iOS does since 18, and the plugin does not
/// catch it every time): [joinHeard] keeps what was there.
class SpeechToTextEngine implements VoiceEngine {
  SpeechToTextEngine({SpeechToText? stt, this.gap = const Duration(milliseconds: 100), DateTime Function()? now})
    : _stt = stt ?? SpeechToText(),
      _now = now ?? DateTime.now;

  static const pause = Duration(seconds: 10);
  static const idle = Duration(seconds: 30);
  static const longest = Duration(minutes: 5);

  /// Tries in a row while the recognizer is busy.
  static const _tries = 3;

  final SpeechToText _stt;

  /// The recognizer needs a moment between two listens.
  final Duration gap;
  final DateTime Function() _now;

  bool _ready = false;

  /// Recording, as the person sees it.
  bool _on = false;

  /// This listen may still end by itself; false between two listens.
  bool _live = false;

  /// Counts the listens: callbacks of an older one are ignored.
  int _run = 0;
  int _failed = 0;
  String _language = '';

  /// The finished listens' words; this listen's from before the recognizer
  /// started its text again, and those it reports now.
  String _before = '';
  String _kept = '';
  String _words = '';
  DateTime _began = DateTime(0), _heardAt = DateTime(0), _changedAt = DateTime(0);

  void Function(String, bool)? _onWords;
  void Function(double)? _onLevel;
  void Function(String, bool)? _onError;
  void Function()? _onDone;

  String get _all => [_before, _kept, _words].where((s) => s.isNotEmpty).join(' ');

  @override
  Future<bool> start({
    required String language,
    required void Function(String words, bool isFinal) onWords,
    required void Function(double level) onLevel,
    required void Function(String error, bool permanent) onError,
    required void Function() onDone,
  }) async {
    _onWords = onWords;
    _onLevel = onLevel;
    _onError = onError;
    _onDone = onDone;
    _language = language;
    _before = _kept = _words = '';
    _failed = 0;
    _on = true;
    final run = ++_run;
    try {
      _ready = _ready || await _stt.initialize(onError: (e) => _error(e.errorMsg), onStatus: _status);
    } catch (_) {
      _ready = false;
    }
    if (run != _run) return false;
    _began = _heardAt = _now();
    if (!_ready || !await _listen()) {
      _on = false;
      return false;
    }
    return true;
  }

  /// false: the recognizer did not start.
  Future<bool> _listen() async {
    final run = ++_run;
    _live = true;
    try {
      await _stt.listen(
        onResult: (r) {
          if (run != _run || !_on) return;
          _failed = 0;
          final words = r.recognizedWords.trim();
          if (words.isNotEmpty) {
            final now = _heardAt = _now();
            if (words != _words) {
              final j = joinHeard(_kept, _words, words, now.difference(_changedAt));
              _kept = j.kept;
              _words = j.words;
              _changedAt = now;
            }
          }
          _onWords?.call(_all, r.finalResult);
          if (r.finalResult) unawaited(_next());
        },
        onSoundLevelChange: (l) {
          if (run == _run) _onLevel?.call(l);
        },
        listenOptions: SpeechListenOptions(
          localeId: _language,
          partialResults: true,
          listenMode: ListenMode.dictation,
          pauseFor: pause,
          autoPunctuation: true,
        ),
      );
    } catch (_) {
      return false;
    }
    // Ended already: that was dealt with.
    return run != _run || _stt.isListening;
  }

  /// Keeps this listen's words and starts the next one. [wait]: the reason it
  /// ended may still come ([_error]).
  Future<void> _next({bool wait = false}) async {
    if (!_on) return;
    _live = false;
    final run = ++_run;
    _before = _all;
    _kept = _words = '';
    final now = _now();
    if (now.difference(_heardAt) >= idle || now.difference(_began) >= longest) return _end();
    if (wait) await Future<void>.delayed(gap);
    if (run != _run) return;
    await _quiet(_stt.cancel);
    await Future<void>.delayed(gap);
    if (run != _run || !_on) return;
    if (await _listen()) return;
    if (++_failed < _tries) return _next();
    _end('error_busy');
  }

  void _status(String s) {
    if (s == SpeechToText.doneStatus && _live) unawaited(_next(wait: true));
  }

  void _error(String error) {
    if (!_on) return;
    switch (error) {
      // Nothing was said.
      case 'error_no_match' || 'error_speech_timeout':
        if (_live) unawaited(_next());
      case 'error_busy' || 'error_client' || 'error_server_disconnected' when ++_failed < _tries:
        if (_live) unawaited(_next());
      default:
        _end(error);
    }
  }

  void _end([String? error]) {
    if (!_on) return;
    _off();
    unawaited(_quiet(_stt.cancel));
    error == null ? _onDone?.call() : _onError?.call(error, true);
  }

  void _off() {
    _on = _live = false;
    _run++;
  }

  @override
  Future<void> setLanguage(String language) async {
    if (!_on || language == _language) return;
    _language = language;
    _heardAt = _now();
    await _next();
  }

  @override
  Future<void> stop() {
    _off();
    return _quiet(_stt.stop);
  }

  @override
  Future<void> cancel() {
    _off();
    return _quiet(_stt.cancel);
  }

  static Future<void> _quiet(Future<void> Function() f) async {
    try {
      await f();
    } catch (_) {}
  }
}

/// Takes in a result of a listen, [next], after [words] (the last one) and
/// [kept] (from before the recognizer started its text again). Mostly [next]
/// is [words] with more or better words, and replaces it. When it is a new
/// text instead, [words] is kept: [next] does not begin as [words] did, or is
/// much shorter, and comes after a pause ([since] the last change) or is too
/// short to be a correction. A [next] with all of it again replaces all.
({String kept, String words}) joinHeard(String kept, String words, String next, Duration since) {
  final was = _plain(words), now = _plain(next), all = [..._plain(kept), ...was];
  if (kept.isNotEmpty && all.length > 1 && now.length >= all.length * .7 && _inOrder(all, now) >= all.length * .7) {
    return (kept: '', words: next);
  }
  if (was.isEmpty || now.isEmpty) return (kept: kept, words: next);
  final paused = since >= const Duration(seconds: 1);
  final shrunk = now.length * 2 <= was.length;
  final same = _inOrder(was.take(now.length + 1).toList(), now) * 2 >= now.length;
  final again = shrunk ? paused || (!same && was.length > 2) : paused && !same;
  return again ? (kept: kept.isEmpty ? words : '$kept $words', words: next) : (kept: kept, words: next);
}

/// The words without capitals and punctuation: those change as it listens.
List<String> _plain(String s) => [
  for (final w in s.toLowerCase().split(RegExp(r'\s+')))
    if (w.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '') case final p when p.isNotEmpty) p,
];

/// How many words [a] and [b] have in common, in the same order.
int _inOrder(List<String> a, List<String> b) {
  var row = List.filled(b.length + 1, 0);
  for (final w in a) {
    final next = List.filled(b.length + 1, 0);
    for (var j = 0; j < b.length; j++) {
      next[j + 1] = w == b[j] ? row[j] + 1 : math.max(row[j + 1], next[j]);
    }
    row = next;
  }
  return row.last;
}

/// Splits a partial result into words that held since the last result and
/// words that may still change: the words both results share from the start
/// are settled, the rest are tentative. The last word of a partial result is
/// always tentative. A final result is settled whole.
({String settled, String tentative}) splitTentative(String previous, String current, {required bool isFinal}) {
  final cur = current.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (isFinal || cur.isEmpty) return (settled: cur.join(' '), tentative: '');
  final prev = previous.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  var same = 0;
  while (same < prev.length && same < cur.length && prev[same] == cur[same]) {
    same++;
  }
  same = math.min(same, cur.length - 1);
  return (settled: cur.take(same).join(' '), tentative: cur.skip(same).join(' '));
}

/// "● 0:07".
String voiceTimer(Duration d) {
  final s = d.inSeconds;
  return '● ${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// How a listen ended by itself.
class VoiceEnd {
  const VoiceEnd({required this.text, this.error});

  /// Everything in the composer now (what was there before + what was heard).
  final String text;

  /// The message to show (the recognizer failed), or null.
  final String? error;
}

/// One recording: what was typed before, the words heard, the timer and the
/// waveform. The composer shows [view] while [active].
class VoiceSession extends ChangeNotifier {
  VoiceSession({
    required this.engine,
    String before = '',
    VoiceLanguage language = VoiceLanguage.english,
    this.onLanguage,
    this.clock = const SyncClock(),
    this.onEnded,
  }) : _language = language,
       before = before.trim().isEmpty ? '' : '${before.trimRight()} ';

  final VoiceEngine engine;

  /// Text that was in the field when recording started (with a space after).
  final String before;
  final SyncClock clock;

  VoiceLanguage _language;

  /// The language button was tapped (null = no button).
  final VoidCallback? onLanguage;

  /// The recognizer stopped by itself (silence, error): the composer keeps
  /// [VoiceEnd.text] and turns voice off.
  final void Function(VoiceEnd end)? onEnded;

  /// Bars kept for the waveform (the newest that fit are drawn).
  static const maxBars = 48;
  static const tick = Duration(milliseconds: 100);

  bool _active = false;
  bool _over = false;
  int _ticks = 0;
  Duration _elapsed = Duration.zero;
  Timer? _ticker;
  String _lastPartial = '';
  String _settled = '';
  String _tentative = '';
  final List<double> _wave = [];
  double? _level, _lo, _hi;
  bool _heard = false;

  bool get active => _active;
  VoiceLanguage get language => _language;

  /// Goes on in [l]; what was heard so far stays.
  void setLanguage(VoiceLanguage l) {
    if (!_active || l == _language) return;
    _language = l;
    unawaited(engine.setLanguage(l.id));
    notifyListeners();
  }

  Duration get elapsed => _elapsed;
  List<double> get wave => List.unmodifiable(_wave);

  /// What was heard (settled + tentative), without [before].
  String get heard => [_settled, _tentative].where((s) => s.isNotEmpty).join(' ');

  /// The whole text: [before] + what was heard.
  String get text => '$before$heard';

  ComposerVoice get view {
    final head = _tentative.isEmpty || _settled.isEmpty ? _settled : '$_settled ';
    return ComposerVoice(
      timer: voiceTimer(_elapsed),
      wave: List.unmodifiable(_wave),
      listeningLabel: Mock.voiceListening,
      transcript: '$before$head',
      tentative: _tentative,
      live: true,
      language: onLanguage == null ? null : _language.label,
      onLanguage: onLanguage,
    );
  }

  /// Starts listening. false: the phone cannot record here (show
  /// [ComposerTexts.useKeyboardMic]).
  Future<bool> start() async {
    if (_active || _over) return _active;
    final ok = await engine.start(
      language: _language.id,
      onWords: _onWords,
      onLevel: _onLevel,
      onError: _onError,
      onDone: _onDone,
    );
    if (_over) return false;
    if (!ok) {
      _over = true;
      return false;
    }
    _active = true;
    _ticker = clock.periodic(tick, _onTick);
    notifyListeners();
    return true;
  }

  void _onTick() {
    if (!_active) return;
    // Counted in ticks (periodic timers keep their pace), so the timer also
    // runs under a test's fake time.
    _ticks++;
    _elapsed = tick * _ticks;
    _wave.add(_barHeight());
    if (_wave.length > maxBars) _wave.removeRange(0, _wave.length - maxBars);
    notifyListeners();
  }

  /// Bar height in px (4…26), from the level scaled to the levels seen so far.
  double _barHeight() {
    final l = _level;
    if (l == null) return 4;
    final lo = _lo!, hi = math.max(_hi!, lo + 1);
    return 4 + 22 * ((l - lo) / (hi - lo)).clamp(0.0, 1.0);
  }

  void _onLevel(double level) {
    if (!_active || level.isNaN) return;
    _level = level;
    _lo = _lo == null ? level : math.min(_lo!, level);
    _hi = _hi == null ? level + 1 : math.max(_hi!, level);
  }

  void _onWords(String words, bool isFinal) {
    if (_over) return;
    final s = splitTentative(_lastPartial, words, isFinal: isFinal);
    _lastPartial = words;
    _settled = s.settled;
    _tentative = s.tentative;
    if (heard.isNotEmpty) _heard = true;
    notifyListeners();
  }

  void _onError(String error, bool permanent) {
    if (_over) return;
    final denied = error.contains('permission');
    final why = error.replaceFirst(RegExp('^error_'), '').replaceAll('_', ' ');
    _end(denied && !_heard ? ComposerTexts.useKeyboardMic : ComposerTexts.voiceStopped(why));
  }

  void _onDone() {
    if (_over) return;
    _end(null);
  }

  void _end(String? error) {
    final out = VoiceEnd(text: text, error: error);
    _finish();
    unawaited(engine.cancel());
    onEnded?.call(out);
  }

  void _finish() {
    _over = true;
    _active = false;
    _ticker?.cancel();
    _ticker = null;
    notifyListeners();
  }

  /// ■: stops and returns the whole text, to keep in the field for editing.
  String stop() {
    final t = text;
    if (!_over) {
      _finish();
      unawaited(engine.stop());
    }
    return t;
  }

  /// Send while recording: stops and returns the whole text to send now.
  String finish() {
    final t = text;
    if (!_over) {
      _finish();
      unawaited(engine.cancel());
    }
    return t;
  }

  /// ✕: stops and drops what was heard.
  void cancel() {
    if (_over) return;
    _finish();
    unawaited(engine.cancel());
  }

  @override
  void dispose() {
    if (!_over) {
      _over = true;
      _active = false;
      _ticker?.cancel();
      unawaited(engine.cancel());
    }
    super.dispose();
  }
}

void registerComposerVoice(Deps deps) {
  // The recognizer of the composer (tests override it with a fake).
  deps.lazy<VoiceEngine>((deps) => SpeechToTextEngine());
}

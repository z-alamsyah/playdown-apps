// Annotations (FILE-6 data): notes on lines of files, kept per computer and
// path on this phone (never in the user's repo), sent to a session as one
// message. A port of `PD/src/lib/stores/annotations.svelte.ts`; the prompt
// text of [formatNotesPrompt] is the desktop's `formatPrompt`, word for word.
//
// Stored in the app's preferences (sqflite, D-1), one key per computer:
// `files.notes.<computerId>` = `{path: [{id, line, quote, text, at}]}`.
//
// Sending ([sendNotes]): the prompt goes through the chat's own send
// (`ui_send` with a `cid`, ≤ 64 KB). The notes that went out are cleared only
// once the turn with that `cid` arrives (or an older desktop's matching user
// turn); a refused send (busy, view-only, too big) keeps them.
//
// Owner: W4-A (files data).

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../data/sync/chat_sync.dart' show ChatSync;
import '../../../data/sync/clock.dart';
import '../../../data/sync/models.dart' show ChatView, PendingSend, SendState;
import '../../prefs/prefs_store.dart';
import 'errors.dart';
import 'paths.dart';

/// One note on a line of a file.
@immutable
class Note {
  const Note({required this.id, required this.path, required this.line, required this.quote, required this.text, required this.createdAt});

  static Note? fromJson(String path, Object? j) {
    if (j is! Map || j['id'] is! String || j['line'] is! num) return null;
    return Note(
      id: j['id'] as String,
      path: path,
      line: (j['line'] as num).toInt(),
      quote: j['quote'] is String ? j['quote'] as String : '',
      text: j['text'] is String ? j['text'] as String : '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(j['at'] is num ? (j['at'] as num).toInt() : 0),
    );
  }

  Map<String, Object?> toJson() => {'id': id, 'line': line, 'quote': quote, 'text': text, 'at': createdAt.millisecondsSinceEpoch};

  final String id;

  /// Absolute path of the file on the computer.
  final String path;

  /// 0-based line (shown as `line + 1`: "Note · line 59").
  final int line;

  /// The line's text (or the selection) the note is about.
  final String quote;

  /// The comment.
  final String text;
  final DateTime createdAt;

  /// 1-based, as shown.
  int get lineNumber => line + 1;

  Note copyWith({String? path, int? line, String? text}) =>
      Note(id: id, path: path ?? this.path, line: line ?? this.line, quote: quote, text: text ?? this.text, createdAt: createdAt);
}

/// Every note of one computer, by path (each list sorted by line, then age).
@immutable
class NotesSnapshot {
  const NotesSnapshot(this.byFile);

  static const empty = NotesSnapshot({});

  final Map<String, List<Note>> byFile;

  List<Note> listFor(String path) => byFile[trimSep(path)] ?? const [];

  /// Files with notes, optionally only those inside [under] (a project).
  List<String> files({String? under}) => [
    for (final e in byFile.entries)
      if (e.value.isNotEmpty && (under == null || isInside(e.key, under))) e.key,
  ];

  int count({String? under}) => files(under: under).fold(0, (n, f) => n + byFile[f]!.length);

  bool get isEmpty => byFile.values.every((l) => l.isEmpty);

  /// The send bar: "2 notes in 1 file".
  String summary({String? under}) => notesSummary(count(under: under), files(under: under).length);
}

/// "2 notes in 1 file" (T3b send bar).
String notesSummary(int notes, int files) =>
    '$notes ${notes == 1 ? 'note' : 'notes'} in $files ${files == 1 ? 'file' : 'files'}';

int _byLine(Note a, Note b) => a.line != b.line ? a.line.compareTo(b.line) : a.createdAt.compareTo(b.createdAt);

/// The desktop's review prompt for [byFile] (files in the order given, notes
/// by line). Empty when there are no notes.
String formatNotesPrompt(Map<String, List<Note>> byFile, String Function(String path) relativeOf) {
  final files = [for (final e in byFile.entries) if (e.value.isNotEmpty) e.key];
  if (files.isEmpty) return '';
  final parts = <String>[
    'Apply the following review feedback. For each item, locate the quoted text near the given line and revise it according to the comment.',
  ];
  for (final f in files) {
    parts.add('\n## ${relativeOf(f)}');
    final list = [...byFile[f]!]..sort(_byLine);
    for (var i = 0; i < list.length; i++) {
      final a = list[i];
      final quote = a.quote.replaceAll(RegExp(r'\s+'), ' ').trim();
      final comment = a.text.trim().replaceAll('\n', '\n   ');
      parts.add('${i + 1}. Line ${a.line + 1} — "$quote"\n   $comment');
    }
  }
  return parts.join('\n');
}

/// The notes of one computer, saved in the app's preferences.
class NotesStore {
  NotesStore(this.prefs, this.computer, {this.clock = const SyncClock(), Random? random}) : _random = random ?? Random() {
    _snap = _read();
  }

  final PrefsStore prefs;
  final String computer;
  final SyncClock clock;
  final Random _random;
  late NotesSnapshot _snap;
  final _changes = StreamController<NotesSnapshot>.broadcast(sync: true);

  PrefKey<Map<String, Object?>> get key => PrefKeys.json('files.notes.$computer');

  NotesSnapshot get snapshot => _snap;

  /// Every change.
  Stream<NotesSnapshot> get changes => _changes.stream;

  NotesSnapshot _read() {
    final raw = prefs.get(key);
    final out = <String, List<Note>>{};
    raw.forEach((path, list) {
      if (list is! List) return;
      final notes = [for (final j in list) ?Note.fromJson(path, j)]..sort(_byLine);
      if (notes.isNotEmpty) out[path] = List.unmodifiable(notes);
    });
    return NotesSnapshot(Map.unmodifiable(out));
  }

  Future<void> _write(Map<String, List<Note>> next) {
    final clean = <String, List<Note>>{
      for (final e in next.entries)
        if (e.value.isNotEmpty) e.key: List<Note>.unmodifiable(<Note>[...e.value]..sort(_byLine)),
    };
    _snap = NotesSnapshot(Map.unmodifiable(clean));
    if (!_changes.isClosed) _changes.add(_snap);
    if (clean.isEmpty) return prefs.remove(key);
    return prefs.set(key, {
      for (final e in clean.entries) e.key: [for (final n in e.value) n.toJson()],
    });
  }

  Map<String, List<Note>> get _mutable => {for (final e in _snap.byFile.entries) e.key: [...e.value]};

  String _newId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return String.fromCharCodes(List.generate(16, (_) => chars.codeUnitAt(_random.nextInt(chars.length))));
  }

  /// Adds a note on 0-based [line] of [path].
  Future<Note> add(String path, int line, String quote, String text) async {
    final p = trimSep(path);
    final n = Note(id: _newId(), path: p, line: line, quote: quote, text: text, createdAt: clock.now());
    final m = _mutable;
    (m[p] ??= []).add(n);
    await _write(m);
    return n;
  }

  /// Changes a note's comment.
  Future<void> update(String path, String id, String text) {
    final p = trimSep(path);
    final m = _mutable;
    final list = m[p];
    if (list == null) return Future.value();
    m[p] = [for (final n in list) n.id == id ? n.copyWith(text: text) : n];
    return _write(m);
  }

  Future<void> remove(String path, String id) {
    final p = trimSep(path);
    final m = _mutable;
    m[p]?.removeWhere((n) => n.id == id);
    return _write(m);
  }

  /// Removes the notes with these ids (the ones that were sent).
  Future<void> removeIds(Set<String> ids) {
    if (ids.isEmpty) return Future.value();
    final m = _mutable;
    for (final l in m.values) {
      l.removeWhere((n) => ids.contains(n.id));
    }
    return _write(m);
  }

  /// Clears one file's notes.
  Future<void> clear(String path) {
    final m = _mutable..remove(trimSep(path));
    return _write(m);
  }

  /// Clears every note, or only those inside [under].
  Future<void> clearAll({String? under}) {
    if (under == null) return _write({});
    final m = _mutable..removeWhere((p, _) => isInside(p, under));
    return _write(m);
  }

  /// [from] was renamed or moved to [to]: its notes go along.
  Future<void> renamed(String from, String to) {
    final f = trimSep(from), t = trimSep(to);
    final m = <String, List<Note>>{};
    for (final e in _snap.byFile.entries) {
      final nk = isInside(e.key, f) ? (e.key == f ? t : '$t${e.key.substring(f.length)}') : e.key;
      (m[nk] ??= []).addAll([for (final n in e.value) n.copyWith(path: nk)]);
    }
    return _write(m);
  }

  /// The prompt for the notes inside [under] (all when null), paths shown
  /// relative to [under] (or by [relativeOf]).
  String formatPrompt({String? under, String Function(String path)? relativeOf}) {
    final files = _snap.files(under: under);
    return formatNotesPrompt(
      {for (final f in files) f: _snap.byFile[f]!},
      relativeOf ?? (p) => under == null ? p : relativeTo(under, p),
    );
  }

  void dispose() {
    unawaited(_changes.close());
  }
}

// ------------------------------------------------------------------ sending

/// Where notes go: a chat's send and what it shows. [ChatSyncNoteTarget]
/// wraps the app's ChatSync (`chatSyncProvider(ChatRef(...))`).
abstract interface class NoteSendTarget {
  /// Sends [text] as a user message; null when it cannot (view-only, closed).
  PendingSend? send(String text);

  ChatView get view;
  Stream<ChatView> get views;
}

/// A chat engine as a [NoteSendTarget].
class ChatSyncNoteTarget implements NoteSendTarget {
  ChatSyncNoteTarget(this.sync);

  final ChatSync sync;

  @override
  PendingSend? send(String text) => sync.send(text);

  @override
  ChatView get view => sync.view;

  @override
  Stream<ChatView> get views => sync.views;
}

/// The longest message `ui_send` takes.
const maxNotesPromptBytes = 64 * 1024;

enum NoteSendState {
  /// The turn with the message's `cid` arrived; the notes were cleared.
  sent,

  /// The chat refused it ([NoteSendResult.why]); the notes stay. A Retry in
  /// the chat that goes through still clears them.
  failed,

  /// Nothing to send.
  empty,
}

@immutable
class NoteSendResult {
  const NoteSendResult(this.state, {this.why, this.text, this.cid});

  final NoteSendState state;

  /// The chat's reason: `busy`, `starting`, `gone`, `readonly`, `big`,
  /// `timeout`, `offline`, `viewonly`, `toolarge`.
  final String? why;

  /// What a screen shows for a failure.
  final String? text;
  final String? cid;
}

/// Texts for a refused send.
String noteSendWhyText(String? why) => switch (why) {
  'busy' => 'The session is busy: the notes are kept. Send them when it is done.',
  'starting' => 'The session is starting: the notes are kept. Try again in a moment.',
  'gone' => 'That session is closed: the notes are kept.',
  'readonly' || 'viewonly' => FilesErrorTexts.viewOnly,
  'big' || 'toolarge' => 'The notes are over 64 KB: send fewer at a time.',
  'offline' => FilesErrorTexts.offline,
  'timeout' => FilesErrorTexts.timeout,
  _ => 'The notes were not sent: they are kept.',
};

/// Sends the notes inside [under] (all when null) to [target]. The future
/// completes with the first outcome; the notes that went out are cleared
/// only when the turn with the message's `cid` shows (a refused message that
/// the user retries in the chat and that then goes through clears them too,
/// as long as [watchFor] has not passed).
Future<NoteSendResult> sendNotes(
  NotesStore store,
  NoteSendTarget target, {
  String? under,
  String Function(String path)? relativeOf,
  Duration watchFor = const Duration(minutes: 30),
}) {
  final files = store.snapshot.files(under: under);
  final ids = <String>{
    for (final f in files)
      for (final n in store.snapshot.byFile[f]!) n.id,
  };
  final prompt = store.formatPrompt(under: under, relativeOf: relativeOf);
  if (prompt.isEmpty) return Future.value(const NoteSendResult(NoteSendState.empty));
  if (utf8.encode(prompt).length > maxNotesPromptBytes) {
    return Future.value(NoteSendResult(NoteSendState.failed, why: 'toolarge', text: noteSendWhyText('toolarge')));
  }
  final p = target.send(prompt);
  if (p == null) {
    return Future.value(NoteSendResult(NoteSendState.failed, why: 'viewonly', text: noteSendWhyText('viewonly')));
  }
  final cid = p.cid;
  final done = Completer<NoteSendResult>();
  StreamSubscription<ChatView>? sub;
  Timer? stop;
  var last = p.state;
  var seen = false; // the message showed in the chat's sends at least once

  void finish() {
    stop?.cancel();
    unawaited(sub?.cancel());
  }

  void check(ChatView v) {
    final arrived = v.turns.any((t) => t.cid == cid);
    PendingSend? mine;
    for (final s in v.sends) {
      if (s.cid == cid) mine = s;
    }
    if (mine != null) seen = true;
    if (arrived || (mine == null && seen && last != SendState.failed)) {
      // Confirmed (the engine drops a message once its turn shows).
      unawaited(store.removeIds(ids));
      if (!done.isCompleted) done.complete(NoteSendResult(NoteSendState.sent, cid: cid));
      finish();
      return;
    }
    if (mine == null) {
      // Discarded after a failure: the notes stay.
      if (seen) finish();
      return;
    }
    if (mine.state == SendState.failed && last != SendState.failed && !done.isCompleted) {
      done.complete(NoteSendResult(NoteSendState.failed, why: mine.why, text: noteSendWhyText(mine.why), cid: cid));
    }
    last = mine.state;
  }

  sub = target.views.listen(check);
  stop = store.clock.timer(watchFor, () {
    unawaited(sub?.cancel());
    if (!done.isCompleted) {
      done.complete(NoteSendResult(NoteSendState.failed, why: 'timeout', text: noteSendWhyText('timeout'), cid: cid));
    }
  });
  if (p.state == SendState.failed) {
    last = SendState.failed;
    done.complete(NoteSendResult(NoteSendState.failed, why: p.why, text: noteSendWhyText(p.why), cid: cid));
  }
  // The view may already hold the outcome.
  check(target.view);
  return done.future;
}

// Annotate → send to a session (FILE-6). Notes are kept per computer and
// file on this device (PrefsStore key `editor.notes`, on sqflite), like the
// desktop keeps them app-side (`PD/src/lib/stores/annotations.svelte.ts`).
// "Send to <session>" sends every file's notes of that computer as one
// message, in the desktop's prompt format ([formatNotesPrompt], kept
// identical), through the chat's `ui_send` (chat sync, with a `cid`). The
// notes are cleared only once the turn with that `cid` arrived; a busy
// session (`ui_ack why:"busy"`) keeps them.
//
// Owner: W4-C (editor). The integrator may swap the storage for W4-A's
// annotation store (same shape: computer + path → notes).

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/sync/chat_sync.dart' show ChatSync;
import '../../../data/sync/models.dart' show SendState;
import '../../prefs/prefs_store.dart';
import 'editor_texts.dart';

/// One note on a line.
@immutable
class EditorNote {
  const EditorNote({
    required this.id,
    required this.line,
    required this.quote,
    required this.text,
    required this.created,
  });

  factory EditorNote.fromJson(Map<String, dynamic> j) => EditorNote(
    id: j['id'] as String,
    line: (j['line'] as num).toInt(),
    quote: (j['quote'] as String?) ?? '',
    text: (j['text'] as String?) ?? '',
    created: (j['created'] as num?)?.toInt() ?? 0,
  );

  final String id;

  /// The source line, from 0 (the desktop's `line`).
  final int line;

  /// The line's text when the note was made.
  final String quote;

  /// The comment.
  final String text;

  /// Milliseconds since the epoch.
  final int created;

  /// "Note · line 59".
  String get label => EditorTexts.noteLabel(line + 1);

  EditorNote copyWith({String? text, int? line}) =>
      EditorNote(id: id, line: line ?? this.line, quote: quote, text: text ?? this.text, created: created);

  Map<String, Object?> toJson() => {'id': id, 'line': line, 'quote': quote, 'text': text, 'created': created};
}

/// The desktop's `formatPrompt`, word for word: every file with notes,
/// [relativeOf] turns a path into the one shown.
String formatNotesPrompt(Map<String, List<EditorNote>> byFile, String Function(String path) relativeOf) {
  final files = [for (final e in byFile.entries) if (e.value.isNotEmpty) e.key];
  if (files.isEmpty) return '';
  final parts = <String>[EditorTexts.promptIntro];
  for (final f in files) {
    parts.add('\n## ${relativeOf(f)}');
    final list = sortNotes(byFile[f]!);
    for (var i = 0; i < list.length; i++) {
      final a = list[i];
      final quote = a.quote.replaceAll(RegExp(r'\s+'), ' ').trim();
      final comment = a.text.trim().replaceAll('\n', '\n   ');
      parts.add('${i + 1}. Line ${a.line + 1} — "$quote"\n   $comment');
    }
  }
  return parts.join('\n');
}

List<EditorNote> sortNotes(Iterable<EditorNote> notes) =>
    notes.toList()..sort((a, b) => a.line != b.line ? a.line - b.line : a.created - b.created);

/// Notes of every computer, persisted on the PrefsStore.
class NotesStore extends ChangeNotifier {
  NotesStore(this.prefs, {DateTime Function()? now, Random? random})
    : _now = now ?? DateTime.now,
      _random = random ?? Random() {
    _load();
  }

  static final key = PrefKeys.json('editor.notes');

  final PrefsStore prefs;
  final DateTime Function() _now;
  final Random _random;

  /// computer → path → notes.
  final Map<String, Map<String, List<EditorNote>>> _all = {};

  void _load() {
    final j = prefs.get(key);
    for (final c in j.entries) {
      final files = c.value;
      if (files is! Map) continue;
      final m = <String, List<EditorNote>>{};
      for (final f in files.entries) {
        final list = f.value;
        if (f.key is! String || list is! List) continue;
        final notes = <EditorNote>[];
        for (final n in list) {
          if (n is Map) {
            try {
              notes.add(EditorNote.fromJson(Map<String, dynamic>.from(n)));
            } catch (_) {}
          }
        }
        if (notes.isNotEmpty) m[f.key as String] = notes;
      }
      if (m.isNotEmpty) _all[c.key] = m;
    }
  }

  Future<void> _persist() {
    notifyListeners();
    return prefs.set(key, {
      for (final c in _all.entries)
        c.key: {
          for (final f in c.value.entries) f.key: [for (final n in f.value) n.toJson()],
        },
    });
  }

  /// The notes of one file, by line.
  List<EditorNote> listFor(String computer, String path) => sortNotes(_all[computer]?[path] ?? const []);

  /// Every file with notes on [computer].
  Map<String, List<EditorNote>> byFile(String computer) => {
    for (final e in (_all[computer] ?? const <String, List<EditorNote>>{}).entries)
      if (e.value.isNotEmpty) e.key: sortNotes(e.value),
  };

  int count(String computer) => byFile(computer).values.fold(0, (n, l) => n + l.length);
  int fileCount(String computer) => byFile(computer).length;

  String _id() => '${_now().microsecondsSinceEpoch.toRadixString(36)}${_random.nextInt(1 << 30).toRadixString(36)}';

  Future<EditorNote> add(String computer, String path, {required int line, required String quote, required String text}) async {
    final n = EditorNote(id: _id(), line: line, quote: quote, text: text, created: _now().millisecondsSinceEpoch);
    final files = _all.putIfAbsent(computer, () => {});
    files[path] = [...(files[path] ?? const []), n];
    await _persist();
    return n;
  }

  Future<void> update(String computer, String path, String id, String text) {
    final list = _all[computer]?[path];
    if (list == null) return Future.value();
    _all[computer]![path] = [for (final n in list) n.id == id ? n.copyWith(text: text) : n];
    return _persist();
  }

  Future<void> remove(String computer, String path, String id) {
    final files = _all[computer];
    final list = files?[path];
    if (files == null || list == null) return Future.value();
    final next = list.where((n) => n.id != id).toList();
    if (next.isEmpty) {
      files.remove(path);
    } else {
      files[path] = next;
    }
    if (files.isEmpty) _all.remove(computer);
    return _persist();
  }

  /// "Clear" on the send bar: every note of [computer].
  Future<void> clearAll(String computer) {
    if (_all.remove(computer) == null) return Future.value();
    return _persist();
  }

  /// Drops the notes with these ids (the ones a sent message carried; notes
  /// added while it was on its way stay).
  Future<void> clearIds(String computer, Set<String> ids) {
    final files = _all[computer];
    if (files == null || ids.isEmpty) return Future.value();
    for (final p in files.keys.toList()) {
      final next = files[p]!.where((n) => !ids.contains(n.id)).toList();
      if (next.isEmpty) {
        files.remove(p);
      } else {
        files[p] = next;
      }
    }
    if (files.isEmpty) _all.remove(computer);
    return _persist();
  }

  /// A file was renamed on the computer: its notes follow it.
  Future<void> movePath(String computer, String from, String to) {
    final files = _all[computer];
    final list = files?.remove(from);
    if (files == null || list == null) return Future.value();
    files[to] = [...(files[to] ?? const []), ...list];
    return _persist();
  }
}

final notesStoreProvider = Provider<NotesStore>((ref) {
  final s = NotesStore(ref.watch(prefsStoreProvider));
  ref.onDispose(s.dispose);
  return s;
});

// ---------------------------------------------------------------- sending

/// The chat the notes go to: send a text, then learn what became of it.
abstract class NotesChat {
  /// Sends [text]; its `cid`, or null when it cannot be sent (view-only,
  /// closed).
  String? send(String text);

  /// Completes with null once the turn with [cid] arrived, or with why it
  /// was not sent (`busy`, `timeout`, `readonly`, …).
  Future<String?> outcome(String cid);
}

/// [NotesChat] over a chat's sync engine.
class ChatSyncNotesChat implements NotesChat {
  ChatSyncNotesChat(this.sync);
  final ChatSync sync;

  @override
  String? send(String text) => sync.send(text)?.cid;

  @override
  Future<String?> outcome(String cid) {
    final done = Completer<String?>();
    StreamSubscription<Object?>? sub;
    void check() {
      if (done.isCompleted) return;
      final view = sync.view;
      final p = view.sends.where((s) => s.cid == cid).firstOrNull;
      if (p == null) {
        done.complete(null); // its turn arrived (the engine dropped the send)
      } else if (p.state == SendState.failed) {
        done.complete(p.why ?? 'failed');
      }
    }

    sub = sync.views.listen((_) => check());
    check();
    return done.future.whenComplete(() => sub?.cancel());
  }
}

/// What sending the notes did.
sealed class NotesSendResult {
  const NotesSendResult();
}

class NotesSent extends NotesSendResult {
  const NotesSent(this.count);
  final int count;
}

class NotesNotSent extends NotesSendResult {
  const NotesNotSent(this.why);

  /// `busy`, `timeout`, `nothing`, `cannot`, …
  final String why;
}

/// Sends every note of [computer] to [chat] as one message; clears the sent
/// notes once the turn arrived. [relativeOf] gives the path shown per file.
Future<NotesSendResult> sendNotes({
  required NotesStore store,
  required String computer,
  required NotesChat chat,
  required String Function(String path) relativeOf,
}) async {
  final byFile = store.byFile(computer);
  final prompt = formatNotesPrompt(byFile, relativeOf);
  if (prompt.isEmpty) return const NotesNotSent('nothing');
  final ids = {for (final l in byFile.values) for (final n in l) n.id};
  final cid = chat.send(prompt);
  if (cid == null) return const NotesNotSent('cannot');
  final why = await chat.outcome(cid);
  if (why != null) return NotesNotSent(why);
  await store.clearIds(computer, ids);
  return NotesSent(ids.length);
}

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/features/files/data/notes.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';

import 'fakes.dart';

/// A chat that takes messages like ChatSync: a pending send, then its turn.
class FakeChat implements NoteSendTarget {
  ChatView _view = const ChatView(chat: 'c1');
  final _views = StreamController<ChatView>.broadcast(sync: true);
  final List<String> sent = [];
  bool viewOnly = false;
  int _n = 0;

  @override
  ChatView get view => _view;

  @override
  Stream<ChatView> get views => _views.stream;

  void _set(ChatView v) {
    _view = v;
    _views.add(v);
  }

  @override
  PendingSend? send(String text) {
    if (viewOnly) return null;
    sent.add(text);
    final p = PendingSend(cid: 'cid${++_n}', text: text, files: const [], state: SendState.sending, baseN: 0, created: DateTime(2026));
    _set(ChatView(chat: 'c1', turns: _view.turns, sends: [..._view.sends, p]));
    return p;
  }

  void refuse(String cid, String why) => _set(ChatView(
    chat: 'c1',
    turns: _view.turns,
    sends: [for (final s in _view.sends) s.cid == cid ? s.copyWith(state: SendState.failed, why: why) : s],
  ));

  void retry(String cid) => _set(ChatView(
    chat: 'c1',
    turns: _view.turns,
    sends: [for (final s in _view.sends) s.cid == cid ? s.copyWith(state: SendState.sending, clearWhy: true) : s],
  ));

  void turnArrives(String cid) => _set(ChatView(
    chat: 'c1',
    turns: [..._view.turns, SyncTurn(ix: _view.turns.length, h: 'h', json: {'u': 'x', 'cid': cid})],
    sends: [for (final s in _view.sends) if (s.cid != cid) s],
  ));

  void discard(String cid) => _set(ChatView(chat: 'c1', turns: _view.turns, sends: [for (final s in _view.sends) if (s.cid != cid) s]));
}

void main() {
  late MemoryPrefsStore prefs;
  late NotesStore notes;

  setUp(() {
    prefs = MemoryPrefsStore();
    notes = NotesStore(prefs, 'A');
  });

  test('add, list by line, persist per computer, summary', () async {
    await notes.add('/p/web/a.ts', 58, 'filter(rows)', 'Also drop chats the user left');
    await notes.add('/p/web/a.ts', 3, 'import', 'Sort imports');
    await notes.add('/p/web/b.md', 0, '# B', 'Title case');
    expect([for (final n in notes.snapshot.listFor('/p/web/a.ts')) n.lineNumber], [4, 59]);
    expect(notes.snapshot.summary(), '3 notes in 2 files');
    expect(notesSummary(2, 1), '2 notes in 1 file');
    expect(notesSummary(1, 1), '1 note in 1 file');
    final again = NotesStore(prefs, 'A');
    expect(again.snapshot.count(), 3);
    expect(NotesStore(prefs, 'B').snapshot.isEmpty, isTrue);
  });

  test('the prompt is the desktop formatPrompt, word for word', () async {
    await notes.add('/p/web/src/list.ts', 58, '  rows.filter(\n  canRead)  ', 'Also drop chats the user left;\nthey still show up.');
    await notes.add('/p/web/src/list.ts', 3, 'import { db }', 'Use the shared db');
    await notes.add('/p/web/README.md', 0, '# Web', 'Rename');
    expect(
      notes.formatPrompt(under: '/p/web'),
      'Apply the following review feedback. For each item, locate the quoted text near the given line and revise it according to the comment.\n'
      '\n## src/list.ts\n'
      '1. Line 4 — "import { db }"\n   Use the shared db\n'
      '2. Line 59 — "rows.filter( canRead)"\n   Also drop chats the user left;\n   they still show up.\n'
      '\n## README.md\n'
      '1. Line 1 — "# Web"\n   Rename',
    );
    expect(notes.formatPrompt(under: '/q'), '');
  });

  test('remove, update, clear, rename', () async {
    final a = await notes.add('/p/a.ts', 1, 'q', 'one');
    await notes.add('/p/a.ts', 2, 'q', 'two');
    await notes.add('/x/b.ts', 2, 'q', 'three');
    await notes.update('/p/a.ts', a.id, 'ONE');
    expect(notes.snapshot.listFor('/p/a.ts').first.text, 'ONE');
    await notes.remove('/p/a.ts', a.id);
    expect(notes.snapshot.count(), 2);
    await notes.renamed('/p', '/q');
    expect(notes.snapshot.files(), unorderedEquals(['/q/a.ts', '/x/b.ts']));
    await notes.clearAll(under: '/q');
    expect(notes.snapshot.files(), ['/x/b.ts']);
    await notes.clear('/x/b.ts');
    expect(notes.snapshot.isEmpty, isTrue);
    expect(prefs.has(notes.key), isFalse);
  });

  group('send', () {
    late FakeChat chat;

    setUp(() async {
      chat = FakeChat();
      await notes.add('/p/web/a.ts', 1, 'q', 'one');
      await notes.add('/p/web/b.ts', 1, 'q', 'two');
      await notes.add('/other/c.ts', 1, 'q', 'elsewhere');
    });

    test('cleared only when the turn with its cid arrives', () async {
      final f = sendNotes(notes, chat, under: '/p/web');
      await settle();
      expect(chat.sent.single, startsWith('Apply the following review feedback.'));
      expect(chat.sent.single, contains('## a.ts'));
      expect(notes.snapshot.count(under: '/p/web'), 2, reason: 'not before the turn');
      chat.turnArrives('cid1');
      final r = await f;
      expect(r.state, NoteSendState.sent);
      await settle();
      expect(notes.snapshot.files(), ['/other/c.ts'], reason: 'only the notes that were sent');
    });

    test('busy keeps them; a retry that goes through clears them', () async {
      final f = sendNotes(notes, chat, under: '/p/web');
      chat.refuse('cid1', 'busy');
      final r = await f;
      expect(r.state, NoteSendState.failed);
      expect(r.text, 'The session is busy: the notes are kept. Send them when it is done.');
      expect(notes.snapshot.count(under: '/p/web'), 2);
      chat.retry('cid1');
      chat.turnArrives('cid1');
      await settle();
      expect(notes.snapshot.count(under: '/p/web'), 0);
    });

    test('a failed message the user discards keeps the notes', () async {
      final f = sendNotes(notes, chat, under: '/p/web');
      chat.refuse('cid1', 'gone');
      await f;
      chat.discard('cid1');
      await settle();
      expect(notes.snapshot.count(under: '/p/web'), 2);
    });

    test('an older desktop (no cid echo): the engine drops the send when its turn shows', () async {
      final f = sendNotes(notes, chat, under: '/p/web');
      chat.discard('cid1'); // the engine resolved it by text
      expect((await f).state, NoteSendState.sent);
    });

    test('view-only, too big, nothing', () async {
      chat.viewOnly = true;
      expect((await sendNotes(notes, chat, under: '/p/web')).why, 'viewonly');
      chat.viewOnly = false;
      await notes.add('/p/web/a.ts', 9, 'q', 'x' * (70 * 1024));
      expect((await sendNotes(notes, chat, under: '/p/web')).why, 'toolarge');
      expect((await sendNotes(notes, chat, under: '/none')).state, NoteSendState.empty);
      expect(chat.sent, isEmpty);
    });
  });
}

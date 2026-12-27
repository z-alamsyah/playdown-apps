// EditorDocs against a fake computer: open with stat guard, save with
// version, conflict choices, ordered saves, reload when clean, autosave,
// HEAD refresh on a commit. NotesStore persistence and sending.
// Owner: W4-C (editor).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/offline/offline_store.dart';
import 'package:playdown_mobile/features/editor/data/doc_store.dart';
import 'package:playdown_mobile/features/editor/data/editor_texts.dart';
import 'package:playdown_mobile/features/editor/data/notes.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';

import 'fixtures.dart';

Future<void> settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late FakeEditorLink pc;
  late EditorDocs docs;

  setUp(() {
    pc = FakeEditorLink()
      ..files[listPath] = listTs
      ..heads[listPath] = listTs;
    docs = EditorDocs(pc);
  });

  tearDown(() => docs.dispose());

  test('open reads text, version and HEAD', () async {
    final d = docs.open(listPath, root: root);
    expect(d.state, DocState.loading);
    await settle();
    expect(d.state, DocState.ready);
    expect(d.content, listTs);
    expect(d.stamp, pc.stampOf(listPath));
    expect(d.head, listTs);
    expect(pc.count('stat'), 1);
    // A second open shares the document.
    expect(identical(docs.open(listPath, root: root), d), isTrue);
    expect(pc.count('fs_read_stamped'), 1);
  });

  test('offline: the text read before, from this device; read again when back', () async {
    final kept = MemoryOfflineStore();
    final a = EditorDocs(pc, kept: kept, computer: 'A')..open(listPath, root: root);
    await settle();
    a.dispose();

    // A new run, the computer away.
    final away = FakeEditorLink(online: false);
    final b = EditorDocs(away, kept: kept, computer: 'A');
    addTearDown(b.dispose);
    final d = b.open(listPath, root: root);
    final never = b.open('$root/never.ts', root: root);
    await settle();
    expect(d.state, DocState.ready);
    expect(d.content, listTs);
    expect(d.keptAt, isNotNull);
    expect(never.state, DocState.failed);
    expect(never.error, EditorTexts.notKept);

    away
      ..files[listPath] = '// new\n$listTs'
      ..files['$root/never.ts'] = 'let a;'
      ..online = true
      ..emit('hello', {});
    await settle();
    expect(b[listPath]!.content, startsWith('// new'));
    expect(b[listPath]!.keptAt, isNull);
    expect(b['$root/never.ts']!.content, 'let a;');
  });

  test('going offline keeps unsaved edits; a file gone from the computer is not kept', () async {
    final kept = MemoryOfflineStore();
    final a = EditorDocs(pc, kept: kept, computer: 'A');
    addTearDown(a.dispose);
    final d = a.open(listPath, root: root);
    await settle();
    a.setContent(listPath, 'mine');
    pc.online = false;
    pc.emit('close', {});
    await settle();
    expect(d.content, 'mine');
    expect(d.dirty, isTrue);
    expect(((await kept.get('A', OfflineKeys.text(listPath)))!.value as Map)['text'], listTs);

    pc
      ..online = true
      ..files.clear();
    final b = EditorDocs(pc, kept: kept, computer: 'A')..open(listPath, root: root);
    addTearDown(b.dispose);
    await settle();
    expect(await kept.get('A', OfflineKeys.text(listPath)), isNull);
  });

  test('unsaved edits come back after a restart, and go when saved or closed', () async {
    final kept = MemoryOfflineStore();
    final a = EditorDocs(pc, kept: kept, computer: 'A')..open(listPath, root: root);
    await settle();
    a.setContent(listPath, 'mine');
    a.dispose(); // writes what was typed in the last moment
    await settle();
    expect(await kept.pinned('A'), {OfflineKeys.edits(listPath)});

    final b = EditorDocs(pc, kept: kept, computer: 'A');
    addTearDown(b.dispose);
    await settle();
    expect(b.isDirty(listPath), isTrue, reason: 'the tab shows it before the file is opened');
    // Saving a tab that was not shown yet.
    await b.settled(listPath, root: root);
    expect(b[listPath]!.content, 'mine');
    expect(b[listPath]!.saved, listTs);
    expect(await b.save(listPath), isA<SaveDone>());
    await settle();
    expect(pc.files[listPath], 'mine');
    expect(await kept.pinned('A'), isEmpty);

    b.setContent(listPath, 'again');
    b.keepEditsNow();
    await settle();
    expect(await kept.pinned('A'), isNotEmpty);
    b.close(listPath);
    await settle();
    expect(await kept.pinned('A'), isEmpty);
    expect(await kept.get('A', OfflineKeys.text(listPath)), isNull, reason: 'a closed file is not kept');
  });

  test('edits of an earlier run: a file changed meanwhile is a conflict, a file gone keeps them', () async {
    final kept = MemoryOfflineStore();
    final a = EditorDocs(pc, kept: kept, computer: 'A')..open(listPath, root: root);
    await settle();
    a
      ..setContent(listPath, 'mine')
      ..dispose();
    pc.editOnComputer(listPath, 'theirs');
    final b = EditorDocs(pc, kept: kept, computer: 'A')..open(listPath, root: root);
    addTearDown(b.dispose);
    await settle();
    expect(b[listPath]!.content, 'mine');
    expect(await b.save(listPath), isA<SaveConflict>());
    expect(pc.files[listPath], 'theirs');

    pc.files.clear();
    final c = EditorDocs(pc, kept: kept, computer: 'A')..open(listPath, root: root);
    addTearDown(c.dispose);
    await settle();
    expect(c[listPath]!.content, 'mine');
    expect(c[listPath]!.gone, isTrue);
    expect(await c.save(listPath), isA<SaveConflict>());
  });

  test('letGo: only files not shown and without edits', () async {
    pc.files.addAll({'$root/a': 'a' * 10, '$root/b': 'b' * 10, '$root/c': 'c' * 10});
    for (final f in ['a', 'b', 'c']) {
      docs.open('$root/$f', root: root);
    }
    await settle();
    docs
      ..retain('$root/a')
      ..setContent('$root/b', 'edited');
    expect(docs.letGo(), isTrue);
    expect([for (final d in docs.all) d.path], ['$root/a', '$root/b']);
    expect(docs.letGo(), isFalse);
  });

  test('stat refuses big and binary files; no stat = plain read', () async {
    pc.files['$root/big.bin'] = 'x' * (3 * 1024 * 1024);
    pc.files['$root/blob'] = 'a\u0000b';
    final big = docs.open('$root/big.bin', root: root);
    final blob = docs.open('$root/blob', root: root);
    await settle();
    expect(big.state, DocState.failed);
    expect(big.error, EditorTexts.tooLarge('3.0 MB'));
    expect(blob.error, EditorTexts.notText);

    final old = FakeEditorLink(hasStat: false)..files[listPath] = listTs;
    final d2 = EditorDocs(old);
    final d = d2.open(listPath, root: root);
    await settle();
    expect(d.state, DocState.ready);
    d2.open('$root/other', root: root);
    await settle();
    expect(old.count('stat'), 1); // asked once, then remembered
    d2.dispose();
  });

  test('a missing file reads as gone', () async {
    final d = docs.open('$root/nope.ts', root: root);
    await settle();
    expect(d.error, EditorTexts.gone);
  });

  test('save sends the version; dirty clears', () async {
    final d = docs.open(listPath, root: root);
    await settle();
    docs.setContent(listPath, '$listTs\n// x');
    expect(d.dirty, isTrue);
    final r = await docs.save(listPath);
    expect(r, isA<SaveDone>());
    expect(d.dirty, isFalse);
    expect(pc.files[listPath], '$listTs\n// x');
    final call = pc.calls.lastWhere((c) => c.$1 == 'fs_write_stamped');
    expect(call.$2['expect'], isNotNull);
    expect(d.stamp, pc.stampOf(listPath));
    expect(await docs.save(listPath), isA<SaveNothing>());
  });

  test('conflict: Replace, Use the server\'s, Compare first', () async {
    final d = docs.open(listPath, root: root);
    await settle();
    docs.setContent(listPath, 'mine');
    pc.editOnComputer(listPath, 'theirs');
    expect(await docs.save(listPath), isA<SaveConflict>());
    expect(pc.files[listPath], 'theirs');

    // Compare first: keeps the edits, loads the computer's text.
    expect(await docs.resolveConflict(listPath, ConflictChoice.compare), isA<SaveConflict>());
    expect(d.theirs, 'theirs');
    expect(d.content, 'mine');
    docs.endCompare(listPath);
    expect(d.theirs, isNull);

    // Replace: overwrite (expect null).
    expect(await docs.resolveConflict(listPath, ConflictChoice.replace), isA<SaveDone>());
    expect(pc.files[listPath], 'mine');
    expect(pc.calls.lastWhere((c) => c.$1 == 'fs_write_stamped').$2['expect'], isNull);

    // Use the server's: drop the edits.
    docs.setContent(listPath, 'mine 2');
    pc.editOnComputer(listPath, 'theirs 2');
    expect(await docs.save(listPath), isA<SaveConflict>());
    await docs.resolveConflict(listPath, ConflictChoice.theirs);
    expect(d.content, 'theirs 2');
    expect(d.dirty, isFalse);
  });

  test('saves of one path run in order; typing during a save stays unsaved', () async {
    final d = docs.open(listPath, root: root);
    await settle();
    pc.gate = Completer<void>();
    docs.setContent(listPath, 'one');
    final a = docs.save(listPath);
    await settle();
    docs.setContent(listPath, 'two');
    final b = docs.save(listPath);
    await settle();
    // The first save is in its "still there?" check (stat, W4-DEV-1); the
    // second waits: no second check, no write yet.
    expect(pc.count('stat'), 2); // open + the first save
    expect(pc.count('fs_write_stamped'), 0);
    pc.gate!.complete();
    pc.gate = null;
    expect(await a, isA<SaveDone>());
    expect(await b, isA<SaveDone>());
    expect(pc.files[listPath], 'two');
    expect(d.dirty, isFalse);
  });

  test('fs_change reloads a clean file only; .git change reloads HEAD', () async {
    final d = docs.open(listPath, root: root);
    await settle();
    pc.editOnComputer(listPath, 'new text');
    pc.emit('fs_change', {'paths': [listPath]});
    await settle();
    expect(d.content, 'new text');
    final rev = d.revision;

    docs.setContent(listPath, 'my edit');
    pc.editOnComputer(listPath, 'newer');
    pc.emit('fs_change', {'paths': [listPath]});
    await settle();
    expect(d.content, 'my edit'); // never clobber
    expect(d.revision, rev);

    pc.heads[listPath] = 'committed';
    pc.emit('fs_change', {'paths': ['$root/.git/index']});
    await settle();
    expect(d.head, 'committed');
  });

  test('reconnect reads clean files again', () async {
    final d = docs.open(listPath, root: root);
    await settle();
    pc.editOnComputer(listPath, 'while away');
    pc.emit('hello', {});
    await settle();
    expect(d.content, 'while away');
  });

  test('autosave after the last edit (1 s in the app); a conflict is flagged', () async {
    const delay = Duration(milliseconds: 60);
    final link = FakeEditorLink()..files[listPath] = listTs;
    final s = EditorDocs(link, autosaveDelay: delay)..autosave = true;
    final d = s.open(listPath, root: root);
    await settle();
    s.setContent(listPath, 'a');
    await Future<void>.delayed(const Duration(milliseconds: 35));
    s.setContent(listPath, 'ab');
    await Future<void>.delayed(const Duration(milliseconds: 35));
    expect(link.count('fs_write_stamped'), 0); // restarted by the second edit
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await settle();
    expect(link.files[listPath], 'ab');
    expect(d.dirty, isFalse);

    s.setContent(listPath, 'abc');
    link.editOnComputer(listPath, 'zzz');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await settle();
    expect(d.conflictPending, isTrue);
    s.dispose();
  });

  test('view-only devices never write', () async {
    pc.viewOnly = true;
    docs.open(listPath, root: root);
    await settle();
    docs.setContent(listPath, 'x');
    final msgs = <String>[];
    final sub = docs.messages.listen((m) => msgs.add(m.$2));
    expect(await docs.save(listPath), isA<SaveFailed>());
    await settle();
    expect(pc.count('fs_write_stamped'), 0);
    expect(msgs, [EditorTexts.viewOnlyNoSave]);
    await sub.cancel();
  });

  group('notes', () {
    test('kept per computer and file, persisted', () async {
      final prefs = MemoryPrefsStore();
      final n = NotesStore(prefs);
      await n.add('c1', listPath, line: 58, quote: 'q', text: 'one');
      await n.add('c1', '$root/README.md', line: 0, quote: '# web-app', text: 'two');
      await n.add('c2', listPath, line: 1, quote: 'x', text: 'other computer');
      expect(n.count('c1'), 2);
      expect(n.fileCount('c1'), 2);
      final again = NotesStore(prefs);
      expect(again.listFor('c1', listPath).single.text, 'one');
      expect(again.listFor('c1', listPath).single.label, 'Note · line 59');
      await again.clearAll('c1');
      expect(again.count('c1'), 0);
      expect(again.count('c2'), 1);
    });

    test('send clears after the turn; busy keeps them', () async {
      final n = NotesStore(MemoryPrefsStore());
      await n.add('c1', listPath, line: 58, quote: 'export function filterPrivate', text: 'drop left chats');
      final busy = _FakeChat('busy');
      final r1 = await sendNotes(store: n, computer: 'c1', chat: busy, relativeOf: (p) => p.substring(root.length + 1));
      expect(r1, isA<NotesNotSent>());
      expect((r1 as NotesNotSent).why, 'busy');
      expect(n.count('c1'), 1);
      expect(busy.sent.single, contains('## src/chats/list.ts'));

      final ok = _FakeChat(null);
      final r2 = await sendNotes(store: n, computer: 'c1', chat: ok, relativeOf: (p) => p);
      expect(r2, isA<NotesSent>());
      expect(n.count('c1'), 0);
      expect(await sendNotes(store: n, computer: 'c1', chat: ok, relativeOf: (p) => p), isA<NotesNotSent>());
    });
  });
}

class _FakeChat implements NotesChat {
  _FakeChat(this.why);
  final String? why;
  final sent = <String>[];

  @override
  String? send(String text) {
    sent.add(text);
    return 'cid${sent.length}';
  }

  @override
  Future<String?> outcome(String cid) async => why;
}

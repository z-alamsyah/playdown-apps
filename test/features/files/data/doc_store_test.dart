import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/files/data/doc_store.dart';
import 'package:playdown_mobile/features/files/data/errors.dart';
import 'package:playdown_mobile/features/files/data/files_repo.dart';

import 'fakes.dart';

const list = '/p/web/src/chats/list.ts';

void main() {
  late FakeFilesLink link;
  late FilesRepo repo;
  late DocStore docs;

  setUp(() {
    link = project();
    repo = FilesRepo.over(link);
    docs = DocStore(repo);
  });

  tearDown(() {
    docs.dispose();
    repo.dispose();
  });

  test('open reads once; concurrent opens share the read', () async {
    final a = docs.open(list), b = docs.open(list);
    expect(identical(await a, await b), isTrue);
    expect((await a).content, 'export function listChats() {}\n// chats\n');
    expect((await a).stamp, isNotNull);
    await docs.open(list);
    expect(link.ops('fs_read_stamped'), [list]);
  });

  test('a failed open leaves the reason', () async {
    await expectLater(docs.open('/p/web/nope.ts'), throwsA(isA<FilesError>()));
    expect(docs.doc('/p/web/nope.ts')!.error!.kind, FilesErrorKind.notFound);
    expect(docs.doc('/p/web/nope.ts')!.loaded, isFalse);
  });

  test('edit, save, clean again', () async {
    await docs.open(list);
    docs.edit(list, 'v2');
    expect(docs.doc(list)!.dirty, isTrue);
    expect(docs.anyDirty, isTrue);
    final r = await docs.save(list);
    expect(r, isA<SaveDone>());
    expect(link.fs!.files[list], 'v2');
    expect(docs.doc(list)!.dirty, isFalse);
    expect(await docs.save(list), isA<SaveNothing>());
  });

  test('saves of one path run in order, each with the version of the last', () async {
    await docs.open(list);
    final gate = link.gates['fs_write_stamped'] = Completer<void>();
    docs.edit(list, 'one');
    final first = docs.save(list);
    await settle();
    docs.edit(list, 'two');
    final second = docs.save(list);
    await settle();
    expect(link.args('fs_write_stamped').length, 1, reason: 'the second waits');
    expect(docs.doc(list)!.dirty, isTrue, reason: 'typing during the save stays unsaved');
    gate.complete();
    link.gates.remove('fs_write_stamped');
    expect(await first, isA<SaveDone>());
    expect(await second, isA<SaveDone>(), reason: 'no conflict with our own first save');
    expect(link.fs!.files[list], 'two');
    expect(docs.doc(list)!.dirty, isFalse);
  });

  test('conflict: the three choices', () async {
    await docs.open(list);
    docs.edit(list, 'mine');
    link.fs!.file(list, 'theirs');
    final r = await docs.save(list);
    expect(r, isA<SaveConflict>());
    expect(docs.doc(list)!.dirty, isTrue);
    // Compare first: the computer's text, edits kept, version not taken.
    expect(await docs.readServer(list), 'theirs');
    expect(await docs.save(list), isA<SaveConflict>(), reason: 'still checks the old version');
    // Use the server's.
    expect(await docs.reload(list, force: true), ReloadOutcome.reloaded);
    expect(docs.doc(list)!.content, 'theirs');
    expect(docs.doc(list)!.dirty, isFalse);
    // Replace.
    docs.edit(list, 'mine again');
    link.fs!.file(list, 'theirs again');
    expect(await docs.save(list), isA<SaveConflict>());
    expect(await docs.save(list, force: true), isA<SaveDone>());
    expect(link.fs!.files[list], 'mine again');
  });

  test('a failed save says why', () async {
    await docs.open(list);
    docs.edit(list, 'x');
    link.down();
    final r = await docs.save(list);
    expect(r, isA<SaveFailed>());
    expect((r as SaveFailed).text, "Couldn't save list.ts: Not connected to the computer");
    expect(docs.doc(list)!.saving, isFalse);
    expect(docs.doc(list)!.dirty, isTrue);
  });

  test('fs_change reloads a clean file, never one with edits', () async {
    await docs.open(list);
    await docs.open('/p/web/README.md');
    docs.edit('/p/web/README.md', 'my edit');
    link.fs!.file(list, 'agent wrote this');
    link.fs!.file('/p/web/README.md', 'agent too');
    link.change([list, '/p/web/README.md']);
    await settle(10);
    expect(docs.doc(list)!.content, 'agent wrote this');
    expect(docs.doc('/p/web/README.md')!.content, 'my edit');
  });

  test('a reload skips when a save lands meanwhile', () async {
    await docs.open(list);
    final gate = link.gates['fs_read_stamped'] = Completer<void>();
    final reload = docs.reload(list);
    await settle();
    link.gates.remove('fs_read_stamped');
    docs.edit(list, 'typed');
    gate.complete();
    expect(await reload, ReloadOutcome.skipped);
    expect(docs.doc(list)!.content, 'typed');
  });

  test('a file removed on the computer is marked missing, buffer kept', () async {
    await docs.open(list);
    link.fs!.files.remove(list);
    link.change([list]);
    await settle(10);
    expect(docs.doc(list)!.missing, isTrue);
    expect(docs.doc(list)!.content, isNotEmpty);
  });

  test('after a reconnect clean files are read again', () async {
    await docs.open(list);
    link.down();
    link.fs!.file(list, 'changed while away');
    link.up();
    await settle(10);
    expect(docs.doc(list)!.content, 'changed while away');
  });

  test('rename moves docs under a folder; drop forgets them', () async {
    await docs.open(list);
    docs.edit(list, 'dirty');
    docs.renamed('/p/web/src/chats', '/p/web/src/talks');
    expect(docs.doc(list), isNull);
    expect(docs.doc('/p/web/src/talks/list.ts')!.content, 'dirty');
    docs.dropUnder('/p/web/src');
    expect(docs.docs, isEmpty);
  });

  test('watch emits the doc and its changes; saveAll', () async {
    final seen = <String?>[];
    final sub = docs.watch(list).listen((d) => seen.add(d?.content));
    await docs.open(list);
    docs.edit(list, 'a');
    await settle();
    expect(seen.first, isNull);
    expect(seen.last, 'a');
    final all = await docs.saveAll();
    expect(all[list], isA<SaveDone>());
    await sub.cancel();
  });

  test('a new file created here needs no read', () async {
    docs.adoptNew('/p/web/new.md');
    expect(docs.doc('/p/web/new.md')!.loaded, isTrue);
    docs.edit('/p/web/new.md', '# hi');
    expect(await docs.save('/p/web/new.md'), isA<SaveDone>());
    expect(link.fs!.files['/p/web/new.md'], '# hi');
  });
}

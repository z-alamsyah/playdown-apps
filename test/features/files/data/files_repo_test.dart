import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/files/data/errors.dart';
import 'package:playdown_mobile/features/files/data/files_repo.dart';
import 'package:playdown_mobile/features/files/data/models.dart';

import 'fakes.dart';

void main() {
  late FakeFilesLink link;
  late FilesRepo repo;

  setUp(() {
    link = project();
    repo = FilesRepo.over(link);
  });

  tearDown(() => repo.dispose());

  group('list', () {
    test('list_dir (S-D6a): sorted, sizes, times, item counts', () async {
      final l = await repo.list('/p/web/src/chats');
      expect(l.detailed, isTrue);
      expect([for (final e in l.entries) e.name], ['components', 'api.ts', 'list.ts', 'new.ts']);
      expect(l.entries.first.items, 1);
      expect(l.entries[1].size, utf8.encode('export const api = 1;\n').length);
      expect(l.entries[1].modified, DateTime.fromMillisecondsSinceEpoch(1766671260000));
      expect(repo.supports('list_dir'), isTrue);
    });

    test('an older desktop: list_dir_tree, counts from children, asked once', () async {
      link.missing.add('list_dir');
      final l = await repo.list('/p/web/src/chats');
      expect(l.detailed, isFalse);
      expect([for (final e in l.entries) e.name], ['components', 'api.ts', 'list.ts', 'new.ts']);
      expect(l.entries.first.items, 1);
      expect(l.entries[1].size, isNull);
      await repo.list('/p/web');
      expect(link.ops('list_dir'), ['/p/web/src/chats'], reason: 'not asked again until a reconnect');
      link.down();
      link.up();
      await settle();
      await repo.list('/p/web');
      expect(link.ops('list_dir'), ['/p/web/src/chats', '/p/web']);
    });

    test('a view-only device outside the open folders gets the text, not an empty list', () async {
      link.answers['list_dir'] = (_) => throw const LinkError('outside the folders open in Playdown');
      await expectLater(
        repo.list('/etc'),
        throwsA(isA<FilesError>().having((e) => e.kind, 'kind', FilesErrorKind.outside).having((e) => e.text, 'text', 'Outside the folders open in Playdown.')),
      );
    });

    test('offline: the link text', () async {
      link.down();
      await expectLater(repo.list('/p/web'), throwsA(isA<FilesError>().having((e) => e.kind, 'kind', FilesErrorKind.offline)));
    });

    test('tree for quick open', () async {
      final t = await repo.tree('/p/web');
      expect(t.files.map((f) => f.name), containsAll(['list.ts', 'a.tsx', 'README.md']));
    });
  });

  group('git, stat, open check', () {
    test('git_status marks and branch', () async {
      link.branch = 'feat/chats';
      final g = (await repo.gitStatus('/p/web'))!;
      expect(g.branch, 'feat/chats');
      expect(g.markOf('/p/web/src/chats/new.ts'), FileMark.untracked);
      expect(g.markOf('/p/web/src/chats/list.ts'), FileMark.modified);
      expect(g.markOf('/p/web/src/chats/api.ts'), isNull);
    });

    test('no git_status: null and the branch from workspaces (S-D2)', () async {
      link.missing.add('git_status');
      link.up(workspaces: const [Workspace(ws: 'main', root: '/p/web', name: 'web', open: true, sessions: 0, blocked: 0, branch: 'dev')]);
      expect(await repo.gitStatus('/p/web'), isNull);
      expect(repo.branchOf('/p/web/'), 'dev');
    });

    test('not a repository', () async {
      link.gitRepo = false;
      expect((await repo.gitStatus('/p/web'))!.repo, isFalse);
    });

    test('stat refuses big and binary files before reading', () async {
      link.fs!.file('/p/web/big.log', 'x' * (maxOpenTextBytes + 1));
      link.fs!.file('/p/web/bin.dat', 'a\u0000b');
      link.fs!.file('/p/web/logo.png', 'png');
      expect(await repo.checkOpen('/p/web/src/chats/list.ts'), OpenCheck.text);
      expect(await repo.checkOpen('/p/web/big.log'), OpenCheck.tooBig);
      expect(await repo.checkOpen('/p/web/bin.dat'), OpenCheck.binary);
      expect(await repo.checkOpen('/p/web/src'), OpenCheck.folder);
      expect(await repo.checkOpen('/p/web/logo.png'), OpenCheck.image);
      expect(link.ops('fs_read_stamped'), isEmpty);
    });

    test('no stat: unknown, and pictures still go to the viewer', () async {
      link.missing.add('stat');
      expect(await repo.checkOpen('/p/web/README.md'), OpenCheck.unknown);
      expect(await repo.checkOpen('/p/web/x.png'), OpenCheck.image);
      expect(await repo.stat('/p/web/README.md'), isNull);
    });
  });

  group('read and write', () {
    test('stamped read and save; a newer file is a conflict, force overwrites', () async {
      final f = await repo.read('/p/web/README.md');
      expect(f.text, '# Web\n');
      final saved = await repo.write('/p/web/README.md', '# Web 2\n', expect: f.stamp);
      expect(saved, isA<WriteSaved>());
      link.fs!.file('/p/web/README.md', '# theirs\n'); // edited on the computer
      final c = await repo.write('/p/web/README.md', '# mine\n', expect: (saved as WriteSaved).stamp);
      expect(c, isA<WriteConflict>());
      expect(link.fs!.files['/p/web/README.md'], '# theirs\n');
      final forced = await repo.write('/p/web/README.md', '# mine\n', expect: saved.stamp, force: true);
      expect(forced, isA<WriteSaved>());
      expect(link.args('fs_write_stamped').last['expect'], isNull);
      expect(link.fs!.files['/p/web/README.md'], '# mine\n');
    });

    test('an old desktop: read_file / write_file, no version', () async {
      link.missing.addAll({'fs_read_stamped', 'fs_write_stamped'});
      final f = await repo.read('/p/web/README.md');
      expect(f.stamp, isNull);
      expect(await repo.write('/p/web/README.md', 'x'), isA<WriteSaved>());
      expect(link.fs!.files['/p/web/README.md'], 'x');
    });

    test('writes from a view-only device are refused without asking', () async {
      link.up(viewOnly: true);
      final n = link.calls.length;
      await expectLater(repo.write('/p/web/README.md', 'x'), throwsA(isA<FilesError>().having((e) => e.kind, 'kind', FilesErrorKind.viewOnly)));
      await expectLater(repo.createFile('/p/web/x'), throwsA(isA<FilesError>()));
      expect(link.calls.where((c) => c.$1 != 'fs_watch').length, n);
    });

    test('a binary file: not text', () async {
      link.fs!.file('/p/web/bin.dat', 'a\u0000b');
      await expectLater(repo.read('/p/web/bin.dat'), throwsA(isA<FilesError>().having((e) => e.kind, 'kind', FilesErrorKind.notText)));
    });

    test('pictures', () async {
      final img = await repo.readImage('/p/web/logo.png');
      expect(img.mime, 'image/png');
      expect(img.bytes, [137, 80, 78, 71]);
    });

    test('a save over 10 MB is refused here', () async {
      await expectLater(
        repo.write('/p/web/huge.txt', 'x' * (maxUploadBytes + 1)),
        throwsA(isA<FilesError>().having((e) => e.text, 'text', 'huge.txt is over 10 MB: not saved.')),
      );
    });
  });

  group('actions', () {
    test('create file with parents, folder, taken name', () async {
      final p = await repo.createIn('/p/web', 'a/b.ts', folder: false);
      expect(p, '/p/web/a/b.ts');
      expect(link.fs!.files.containsKey('/p/web/a/b.ts'), isTrue);
      await repo.createIn('/p/web', 'docs', folder: true);
      expect(link.fs!.dirs.contains('/p/web/docs'), isTrue);
      await expectLater(repo.createIn('/p/web', 'a/b.ts', folder: false),
          throwsA(isA<FilesError>().having((e) => e.kind, 'kind', FilesErrorKind.exists)));
      await expectLater(repo.createIn('/p/web', '../x', folder: false),
          throwsA(isA<FilesError>().having((e) => e.kind, 'kind', FilesErrorKind.invalidName)));
    });

    test('rename in place; unchanged name is a no-op', () async {
      expect(await repo.renameTo('/p/web/README.md', 'INDEX.md'), '/p/web/INDEX.md');
      expect(link.fs!.files.containsKey('/p/web/INDEX.md'), isTrue);
      expect(await repo.renameTo('/p/web/INDEX.md', 'INDEX.md'), '/p/web/INDEX.md');
      expect(link.ops('rename_path').length, 1);
    });

    test('move several: nested ones go along, into itself skipped, failures listed', () async {
      link.fs!.dir('/p/web/docs');
      link.fs!.file('/p/web/docs/api.ts', 'taken');
      final r = await repo.moveInto(
        ['/p/web/src/chats/components', '/p/web/src/chats/components/a.tsx', '/p/web/src/chats/api.ts', '/p/web/docs'],
        '/p/web/docs',
      );
      expect(r.moved, {'/p/web/src/chats/components': '/p/web/docs/components'});
      expect(r.failed.keys, ['/p/web/src/chats/api.ts']);
      expect(r.failureText, "Couldn't move api.ts: A file or folder with that name already exists");
    });

    test('typed move folder: inside the project only, must exist', () async {
      expect(await repo.resolveMoveFolder('/p/web', 'src/chats/'), '/p/web/src/chats');
      expect(await repo.resolveMoveFolder('/p/web', '.'), '/p/web');
      await expectLater(repo.resolveMoveFolder('/p/web', '../x'),
          throwsA(isA<FilesError>().having((e) => e.text, 'text', 'Use a folder inside the project.')));
      await expectLater(repo.resolveMoveFolder('/p/web', 'nope'),
          throwsA(isA<FilesError>().having((e) => e.text, 'text', 'There is no folder nope in this project.')));
    });

    test('trash several', () async {
      final r = await repo.trashMany(['/p/web/src/chats', '/p/web/src/chats/list.ts', '/p/web/missing']);
      expect(r.removed, ['/p/web/src/chats']);
      expect(link.fs!.trash, ['/p/web/src/chats']);
      expect(r.failureText, "Couldn't delete missing: Not found on this computer");
    });

    test('upload: name taken gets (1); over 10 MB refused with the desktop text; bad names refused', () async {
      expect(await repo.importBytes('/p/web', 'photo.png', [1, 2]), '/p/web/photo.png');
      expect(await repo.importBytes('/p/web', 'photo.png', [1, 2]), '/p/web/photo (1).png');
      await expectLater(
        repo.importBytes('/p/web', 'clip.mov', List.filled(maxUploadBytes + 1, 0)),
        throwsA(isA<FilesError>().having((e) => e.text, 'text', 'clip.mov is over 10 MB: not uploaded.')),
      );
      await expectLater(repo.importBytes('/p/web', 'a/b', [1]), throwsA(isA<FilesError>().having((e) => e.kind, 'kind', FilesErrorKind.invalidName)));
      expect(link.ops('import_file').length, 2);
    });

    test('upload a local file by path', () async {
      final dir = await Directory.systemTemp.createTemp('w4a');
      final f = File('${dir.path}/note.txt')..writeAsStringSync('hello');
      expect(await repo.importLocalFile('/p/web', f.path), '/p/web/note.txt');
      expect(link.fs!.files['/p/web/note.txt'], 'hello');
      await dir.delete(recursive: true);
    });

    test('search: hits with 0-based lines; empty query asks nothing', () async {
      final hits = await repo.search('/p/web', 'CHATS');
      expect(hits.map((h) => (h.path, h.lineNumber)), containsAll([('/p/web/src/chats/list.ts', 1), ('/p/web/src/chats/list.ts', 2)]));
      expect(await repo.search('/p/web', '  '), isEmpty);
      expect(link.ops('search_in_files').length, 1);
    });

    test('HEAD content; a new file has none', () async {
      expect(await repo.head('/p/web', '/p/web/src/chats/list.ts'), 'export function listChats() {}\n');
      expect(await repo.head('/p/web', '/p/web/src/chats/new.ts'), isNull);
    });
  });

  group('watching', () {
    test('fs_change bursts reach the stream and the folder filter', () async {
      final all = <FsChange>[], web = <FsChange>[];
      repo.changes.listen(all.add);
      repo.changesUnder('/p/web/src').listen(web.add);
      link.change(['/p/web/src/chats/list.ts']);
      link.change(['/q/other.ts']);
      await settle();
      expect(all.length, 2);
      expect(web.single.paths, ['/p/web/src/chats/list.ts']);
    });

    test('several folders (S-D7): each watched, one released alone', () async {
      final a = repo.watch('/p/web');
      final b = repo.watch('/p/api');
      await settle();
      expect(await a.ready, isNull);
      expect(link.watching, ['/p/web', '/p/api']);
      b.cancel();
      await settle();
      expect(link.watching, ['/p/web']);
      expect(repo.watched, ['/p/web']);
    });

    test('an older desktop keeps one watch: the newest wins, and comes back after a release', () async {
      link.multiWatch = false;
      final a = repo.watch('/p/web');
      final b = repo.watch('/p/api');
      await settle();
      expect(link.watching, ['/p/api']);
      b.cancel();
      await settle();
      expect(link.watching, ['/p/web'], reason: 'fs_unwatch dropped all; the remaining folder is sent again');
      a.cancel();
      await settle();
      expect(link.watching, isEmpty);
    });

    test('two screens on one folder share a watch', () async {
      final a = repo.watch('/p/web');
      final b = repo.watch('/p/web/');
      await settle();
      a.cancel();
      await settle();
      expect(link.watching, ['/p/web']);
      b.cancel();
      await settle();
      expect(link.watching, isEmpty);
      expect(link.ops('fs_unwatch'), ['/p/web']);
    });

    test('re-sent after a reconnect and when Playdown starts again', () async {
      repo.watch('/p/web');
      await settle();
      link.down();
      expect(link.watching, isEmpty);
      link.up();
      await settle();
      expect(link.watching, ['/p/web']);
      link.watching.clear();
      await settle(250);
      link.emit({'ev': 'playdown', 'up': true});
      await settle();
      expect(link.watching, ['/p/web']);
    });

    test('a watch asked while offline goes out on connect', () async {
      link.down();
      final w = repo.watch('/p/web');
      await settle();
      expect(link.watching, isEmpty);
      link.up();
      expect(await w.ready, isNull);
      expect(link.watching, ['/p/web']);
    });

    test('a refused watch reports why', () async {
      link.up(viewOnly: true);
      await settle(250);
      final w = repo.watch('/outside/x');
      final e = await w.ready;
      expect(e?.kind, FilesErrorKind.outside);
      expect(w.error?.text, 'Outside the folders open in Playdown.');
    });

    test('a replaced link: handlers and watches move to the new one', () async {
      var current = link;
      final r = FilesRepo(linkOf: () => current);
      r.watch('/p/web');
      await settle();
      final next = project();
      current = next;
      await r.list('/p/web'); // any call notices the new link
      await settle();
      expect(next.watching, ['/p/web']);
      expect(link.handlerCount('fs_change'), 1, reason: 'only the first repo is still on the old link');
      expect(next.handlerCount('fs_change'), 1);
      r.dispose();
      expect(next.handlerCount('fs_change'), 0);
    });

    test('dispose unwatches and stops listening', () async {
      repo.watch('/p/web');
      await settle();
      repo.dispose();
      await settle();
      expect(link.watching, isEmpty);
      expect(link.handlerCount('fs_change'), 0);
    });
  });

  test('a call that never comes back times out with the link text', () async {
    link.gates['list_dir'] = Completer<void>();
    final r = FilesRepo.over(_SlowLink(link));
    await expectLater(r.list('/p/web'), throwsA(isA<FilesError>().having((e) => e.kind, 'kind', FilesErrorKind.timeout)));
    r.dispose();
  });
}

/// A link whose rpc times out like PdLink's.
class _SlowLink extends FakeFilesLink {
  _SlowLink(this.inner) : super(fs: inner.fs);

  final FakeFilesLink inner;

  @override
  Future<Object?> rpc(String cmd, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 30)}) =>
      Future<Object?>.error(LinkError('$cmd: the computer did not answer'));
}

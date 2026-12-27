import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/data/models.dart' show GitMark;
import 'package:playdown_mobile/features/files/data/errors.dart';
import 'package:playdown_mobile/features/files/data/files_repo.dart' show FilesTexts;
import 'package:playdown_mobile/features/files/data/folder_view.dart';
import 'package:playdown_mobile/features/files/data/mock.dart';
import 'package:playdown_mobile/features/files/data/models.dart';
import 'package:playdown_mobile/features/files/data/paths.dart';

void main() {
  group('paths', () {
    test('base, parent, join, inside, relative', () {
      expect(baseName('/a/b/list.ts'), 'list.ts');
      expect(baseName('/a/b/'), 'b');
      expect(parentOf('/a/b/list.ts'), '/a/b');
      expect(parentOf('/a'), '/');
      expect(joinPath('/a/b/', 'c.ts'), '/a/b/c.ts');
      expect(joinPath(r'C:\work', 'x.md'), r'C:\work\x.md');
      expect(isInside('/a/b/c', '/a/b'), isTrue);
      expect(isInside('/a/bc', '/a/b'), isFalse, reason: 'a sibling that only shares the prefix');
      expect(relativeTo('/a/web', '/a/web/src/list.ts'), 'src/list.ts');
      expect(relativeTo('/a/web', '/a/web'), '');
      expect(relativeTo('/a/web', '/b/x'), '/b/x');
    });

    test('topLevel drops entries inside another selected folder', () {
      expect(topLevel(['/p/a', '/p/a/b.ts', '/p/c.ts', '/p/a/']), ['/p/a', '/p/c.ts']);
    });

    test('file names follow the desktop upload_name rules', () {
      expect(badFileName('photo.png'), isNull);
      for (final bad in ['../escape.txt', 'a/b.txt', r'..\x', '..', '', 'bad\nname', 'x' * 256]) {
        expect(badFileName(bad), isNotNull, reason: bad);
      }
      expect(badRelativePath('a/b.ts'), isNull);
      expect(badRelativePath('a/../b.ts'), isNotNull);
    });

    test('images by extension', () {
      expect(isImagePath('/a/x.PNG'), isTrue);
      expect(isImagePath('/a/x.ts'), isFalse);
      expect(imageMime('/a/x.jpeg'), 'image/jpeg');
      expect(imageMime('/a/x.svg'), 'image/svg+xml');
    });
  });

  group('errors', () {
    FilesErrorKind kind(String m) => filesError(LinkError(m)).kind;

    test('the computer messages the app tells apart', () {
      expect(kind('this device is view-only'), FilesErrorKind.viewOnly);
      expect(kind('outside the folders open in Playdown'), FilesErrorKind.outside);
      expect(kind('not available remotely: git_status'), FilesErrorKind.unsupported);
      expect(kind('not available remotely'), FilesErrorKind.unsupported);
      expect(kind('Playdown is not running'), FilesErrorKind.playdownClosed);
      expect(kind('not available on this connection'), FilesErrorKind.wrongConnection);
      expect(kind('not connected to the computer'), FilesErrorKind.offline);
      expect(kind('connection lost'), FilesErrorKind.offline);
      expect(kind('list_dir: the computer did not answer'), FilesErrorKind.timeout);
      expect(kind('request too large'), FilesErrorKind.tooLarge);
      expect(kind('A file with that name already exists'), FilesErrorKind.exists);
      expect(kind('No such file or directory (os error 2)'), FilesErrorKind.notFound);
      expect(kind('Permission denied (os error 13)'), FilesErrorKind.denied);
      expect(kind('stream did not contain valid UTF-8'), FilesErrorKind.notText);
      expect(kind('Not a directory: /x'), FilesErrorKind.notADirectory);
      expect(kind('something odd'), FilesErrorKind.other);
    });

    test('texts are sentences; other messages keep their words', () {
      expect(filesErrorText(const LinkError('outside the folders open in Playdown')), 'Outside the folders open in Playdown.');
      expect(filesErrorText(const LinkError('A file with that name already exists')), 'A file with that name already exists.');
      expect(filesErrorText(const LinkError('something odd')), 'Something odd.');
      expect(couldNot('save', 'list.ts', const LinkError('not connected to the computer')),
          "Couldn't save list.ts: Not connected to the computer");
    });
  });

  group('models', () {
    test('list_dir rows: seconds or ms, missing fields', () {
      final a = FsEntry.fromListDir({'name': 'a.ts', 'path': '/p/a.ts', 'is_dir': false, 'size': 10, 'mtime': 1766671260})!;
      final b = FsEntry.fromListDir({'path': '/p/b', 'is_dir': true, 'mtime': 1766671260000, 'items': 3})!;
      expect(a.modified, b.modified);
      expect(b.name, 'b');
      expect(b.items, 3);
      expect(FsEntry.fromListDir({'name': 'x'}), isNull);
    });

    test('tree: files, find, top entries with counts', () {
      final t = FileTree.fromJson('/p', {
        'nodes': [
          {'name': 'src', 'path': '/p/src', 'is_dir': true, 'children': [
            {'name': 'a.ts', 'path': '/p/src/a.ts', 'is_dir': false},
          ]},
          {'name': 'empty', 'path': '/p/empty', 'is_dir': true, 'children': []},
          {'name': 'README.md', 'path': '/p/README.md', 'is_dir': false},
        ],
        'truncated': true,
      });
      expect([for (final f in t.files) f.path], ['/p/src/a.ts', '/p/README.md']);
      expect(t.find('/p/src/a.ts')?.name, 'a.ts');
      final top = t.topEntries;
      expect([for (final e in top) e.name], ['empty', 'src', 'README.md']);
      expect(top.firstWhere((e) => e.name == 'src').items, 1);
      expect(top.firstWhere((e) => e.name == 'empty').items, isNull, reason: 'cut or empty: unknown in a truncated tree');
    });

    test('git status: relative and absolute paths, marks, design marks', () {
      final g = GitStatus.fromJson('/p', {
        'branch': 'feat/chats',
        'files': [
          {'path': 'src/a.ts', 'mark': 'M'},
          {'path': '/p/src/b.ts', 'mark': 'U'},
          {'path': 'c.ts', 'mark': 'A'},
          {'path': 'd.ts', 'mark': '?'},
        ],
      });
      expect(g.branch, 'feat/chats');
      expect(g.markOf('/p/src/a.ts'), FileMark.modified);
      expect(g.markOf('/p/src/b.ts'), FileMark.untracked);
      expect(g.markOf('/p/c.ts')!.gitMark, GitMark.untracked);
      expect(g.markOf('/p/d.ts'), FileMark.untracked);
      expect(g.hasChangesUnder('/p/src'), isTrue);
      expect(g.hasChangesUnder('/p/docs'), isFalse);
    });

    test('sizes and times as P7c shows them', () {
      expect(formatSize(4198), '4.1 KB');
      expect(formatSize(922), '0.9 KB');
      expect(formatSize(10), '0.1 KB');
      expect(formatSize(3 * 1024 * 1024), '3.0 MB');
      final now = DateTime(2026, 12, 25, 14, 5); // Friday
      expect(formatModified(DateTime(2026, 12, 25, 14, 1), now), '14:01');
      expect(formatModified(DateTime(2026, 12, 21, 9), now), 'Mon');
      expect(formatModified(DateTime(2026, 12, 19, 9), now), 'Dec 19');
      expect(formatModified(DateTime(2025, 12, 19, 9), now), 'Dec 19, 2025');
      expect(entryMeta(const FsEntry(name: 'c', path: '/c', isDir: true, items: 6), now), '6 items');
      expect(entryMeta(const FsEntry(name: 'c', path: '/c', isDir: true, items: 1), now), '1 item');
      expect(entryMeta(const FsEntry(name: 'c', path: '/c', isDir: true), now), isNull);
    });

    test('data URL pictures', () {
      final img = ImageData.fromDataUrl('data:image/png;base64,iVBORw==', (s) => Uri.parse('data:;base64,$s').data!.contentAsBytes());
      expect(img!.mime, 'image/png');
      expect(img.bytes, [137, 80, 78, 71]);
      expect(ImageData.fromDataUrl('nope', (_) => throw StateError('x')), isNull);
    });

    test('fs_change touches and hits', () {
      const c = FsChange(['/p/src/a.ts']);
      expect(c.touches('/p'), isTrue);
      expect(c.touches('/q'), isFalse);
      expect(c.hits('/p/src/a.ts'), isTrue);
      expect(const FsChange(['/p/src']).hits('/p/src/a.ts'), isTrue, reason: 'a removed folder takes its files');
      expect(const FsChange([], root: '/p').touches('/p'), isTrue);
    });
  });

  group('design fixture', () {
    test('gives back every P7c meta text and mark', () {
      final f = FilesFixture.design();
      final v = designFolderView(f.now);
      expect([for (final e in v.entries) e.name], [for (final e in Mock.filesInChats) e.name]);
      for (var i = 0; i < v.entries.length; i++) {
        final e = v.entries[i];
        expect(entryMeta(e, f.now), Mock.filesInChats[i].meta, reason: e.name);
        expect(v.markOf(e)?.gitMark ?? GitMark.none, Mock.filesInChats[i].git, reason: e.name);
      }
      expect(v.branch, Mock.filesBranch);
      expect([for (final c in v.crumbs) c.name], Mock.crumbs);
      expect(f.doc('$designRoot/src/chats/list.ts')!.content.split('\n').first, 'import { db } from "../db";');
    });

    test('texts ported from the desktop', () {
      expect(FilesTexts.deleteQuestion(['/p/a.ts']), 'Move "a.ts" to Trash?');
      expect(FilesTexts.deleteQuestion(['/p/a', '/p/b', '/p/c', '/p/d', '/p/e', '/p/a/x']),
          'Move 5 items (a, b, c, d, ...) to Trash?');
      expect(FilesTexts.uploadTooBig('clip.mov'), 'clip.mov is over 10 MB: not uploaded.');
      expect(FilesTexts.moveTitle(['/p/a.ts']), 'Move a.ts to folder');
    });
  });

  test('crumbs from the root down', () {
    const v = FolderView(root: '/u/web-app', path: '/u/web-app/src/chats');
    expect([for (final c in v.crumbs) (c.name, c.path)], [
      ('web-app', '/u/web-app'),
      ('src', '/u/web-app/src'),
      ('chats', '/u/web-app/src/chats'),
    ]);
  });
}

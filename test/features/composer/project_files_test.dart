// "@path" (CHAT-4): reading list_dir_tree, searching, and putting the
// mention into the text.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/offline/offline_store.dart';
import 'package:playdown_mobile/features/composer/project_files.dart';
import 'package:playdown_mobile/features/files/ui/files_providers.dart' show FilesRoot, folderFromNames;

// As the desktop answers (lib.rs FileNode: folders first, by name).
final _answer = {
  'nodes': [
    {
      'name': 'src',
      'path': '/proj/src',
      'is_dir': true,
      'children': [
        {
          'name': 'chats',
          'path': '/proj/src/chats',
          'is_dir': true,
          'children': [
            {'name': 'list.ts', 'path': '/proj/src/chats/list.ts', 'is_dir': false},
          ],
        },
        {'name': 'main.ts', 'path': '/proj/src/main.ts', 'is_dir': false},
      ],
    },
    {'name': 'empty', 'path': '/proj/empty', 'is_dir': true},
    {'name': 'README.md', 'path': '/proj/README.md', 'is_dir': false},
    {'name': 'my notes.md', 'path': '/proj/my notes.md', 'is_dir': false},
  ],
  'truncated': true,
};

TextEditingValue _at(String text, [int? cursor]) =>
    TextEditingValue(text: text, selection: TextSelection.collapsed(offset: cursor ?? text.length));

void main() {
  test('the tree becomes files with paths relative to the project', () {
    final t = parseProjectTree('/proj', _answer);
    expect(t.truncated, isTrue);
    expect(t.files.map((f) => f.rel), ['README.md', 'my notes.md', 'src/main.ts', 'src/chats/list.ts']);
    final list = t.files.last;
    expect(list.name, 'list.ts');
    expect(list.dir, 'src/chats');
    expect(list.path, '/proj/src/chats/list.ts');
    expect(t.files.first.dir, '');
  });

  test('a root with a trailing slash, and junk in the answer, are fine', () {
    final t = parseProjectTree('/proj/', {
      'nodes': [
        {'name': 'a', 'path': '/proj/a', 'is_dir': false},
        'junk',
        {'name': 'b'},
      ],
    });
    expect(t.files.map((f) => f.rel), ['a']);
    expect(t.truncated, isFalse);
    expect(parseProjectTree('/x', null).files, isEmpty);
    expect(relativeTo('/proj', '/elsewhere/f'), '/elsewhere/f');
  });

  test('the names are kept packed, and come back as they were', () async {
    final store = MemoryOfflineStore();
    const at = FilesRoot('mac', '/proj/');
    for (final n in [3, 5000]) {
      final tree = ProjectTree.of('/proj/', [for (var i = 0; i < n; i++) 'packages/p$i/src/ä b.ts'], truncated: n == 3);
      await keepIndex(store, at, tree);
      final (got, _) = (await readIndex(store, const FilesRoot('mac', '/proj')))!;
      expect(got.files.length, n);
      expect(got.truncated, n == 3);
      expect(got.files.last.rel, tree.files.last.rel);
      expect(got.files.last.path, '/proj/${tree.files.last.rel}');
      final size = '${((await store.get('mac', OfflineKeys.index('/proj')))!.value as Map)['z']}'.length;
      expect(size, lessThan(n * 12 + 200));
    }
    expect(await readIndex(store, const FilesRoot('mac', '/other')), isNull);
  });

  test('a folder that was never listed is put together from the names, with size and time', () async {
    final store = MemoryOfflineStore();
    const at = FilesRoot('mac', '/proj');
    final day = DateTime(2026, 12, 27, 9);
    await keepIndex(
      store,
      at,
      ProjectTree(
        root: '/proj',
        files: [
          for (final r in ['src/b/x.ts', 'src/a.ts', 'srcs/y.ts', 'README.md'])
            ProjectFile(rel: r, path: '/proj/$r', size: r.length, modified: day),
        ],
      ),
    );
    final (tree, at0) = (await readIndex(store, at))!;
    final src = folderFromNames(tree, '/proj/src', at0)!;
    expect([for (final e in src.entries) (e.name, e.path, e.isDir, e.size)], [
      ('b', '/proj/src/b', true, null),
      ('a.ts', '/proj/src/a.ts', false, 8),
    ]);
    expect(src.entries.last.modified, day);
    expect([for (final e in folderFromNames(tree, '/proj', at0)!.entries) e.name], ['src', 'srcs', 'README.md']);
    expect(folderFromNames(tree, '/proj/gone', at0), isNull);
  });

  test('search: name prefix, then name, then path, then letters in order', () {
    final files = parseProjectTree('/proj', _answer).files;
    expect(filterFiles(files, '').length, 4);
    expect(filterFiles(files, 'read').map((f) => f.rel), ['README.md']);
    expect(filterFiles(files, '.ts').map((f) => f.rel), ['src/main.ts', 'src/chats/list.ts']);
    // Letters in order come last.
    expect(filterFiles(files, 'ts').map((f) => f.rel), ['src/main.ts', 'src/chats/list.ts', 'my notes.md']);
    expect(filterFiles(files, 'chats').map((f) => f.rel), ['src/chats/list.ts']);
    expect(filterFiles(files, 'scl').map((f) => f.rel), ['src/chats/list.ts']);
    expect(filterFiles(files, 'zzz'), isEmpty);
    expect(filterFiles(files, '', max: 2).length, 2);
  });

  test('the mention goes in at the cursor with spaces around it', () {
    final a = insertMention(_at(''), 'README.md');
    expect(a.text, '@README.md ');
    expect(a.selection.baseOffset, 11);

    final b = insertMention(_at('look at'), 'README.md');
    expect(b.text, 'look at @README.md ');

    final c = insertMention(_at('look at  please', 8), 'src/main.ts');
    expect(c.text, 'look at @src/main.ts please');
    expect(c.selection.baseOffset, 'look at @src/main.ts '.length);

    final d = insertMention(const TextEditingValue(text: 'x'), 'a.md');
    expect(d.text, 'x @a.md ');
  });

  test('paths with spaces are quoted', () {
    expect(mentionOf('my notes.md'), '@"my notes.md" ');
    expect(insertMention(_at(''), 'my notes.md').text, '@"my notes.md" ');
  });

  test('folderName', () {
    expect(folderName('/Users/me/web-app'), 'web-app');
    expect(folderName('/Users/me/web-app/'), 'web-app');
    expect(folderName('/'), '/');
  });
}

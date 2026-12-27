// "@path" (CHAT-4): reading list_dir_tree, searching, and putting the
// mention into the text.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/composer/project_files.dart';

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

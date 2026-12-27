// W4-D search data: wire parsing, grouping, highlight, fuzzy ranking, the
// link source (rpc shapes, errors, fs_change filter), the memory source.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkError;
import 'package:playdown_mobile/features/search/search.dart';

import 'support.dart';

void main() {
  group('parseFileIndex', () {
    test('map answer, nested, depth-first in node order, truncated', () {
      final idx = parseFileIndex('/r', {
        'nodes': [
          {
            'name': 'src',
            'path': '/r/src',
            'is_dir': true,
            'children': [
              {'name': 'a.ts', 'path': '/r/src/a.ts', 'is_dir': false},
              {
                'name': 'deep',
                'path': '/r/src/deep',
                'is_dir': true,
                'children': [
                  {'name': 'b.ts', 'path': '/r/src/deep/b.ts', 'is_dir': false},
                ],
              },
            ],
          },
          {'name': 'README.md', 'path': '/r/README.md', 'is_dir': false},
          {'name': 'empty', 'path': '/r/empty', 'is_dir': true},
          {'bad': 1},
          'junk',
        ],
        'truncated': true,
      });
      expect(idx.files.map((f) => f.rel), ['src/a.ts', 'src/deep/b.ts', 'README.md']);
      expect(idx.truncated, isTrue);
      expect(idx.files[1].name, 'b.ts');
      expect(idx.files[1].dir, 'src/deep');
      expect(idx.files[2].dir, '');
    });

    test('bare list (older desktop), trailing slash root', () {
      final idx = parseFileIndex('/r/', [
        {'name': 'x', 'path': '/r/x', 'is_dir': false},
      ]);
      expect(idx.files.single.rel, 'x');
      expect(idx.truncated, isFalse);
      expect(parseFileIndex('/r', null).files, isEmpty);
    });
  });

  group('hits', () {
    test('parse: 0-based line kept, displayLine 1-based, bad rows skipped', () {
      final hits = parseSearchHits([
        {'path': '/r/a.ts', 'line': 0, 'text': 'build it'},
        {'path': '/r/a.ts', 'line': 4.0, 'text': 'BUILD'},
        {'line': 1, 'text': 'no path'},
        {'path': '/r/b.md'},
      ]);
      expect(hits.length, 3);
      expect(hits[0].displayLine, 1);
      expect(hits[1].line, 4);
      expect(hits[2].text, '');
      expect(parseSearchHits('nope'), isEmpty);
    });

    test('groupHits keeps first-appearance order and per-file order', () {
      final groups = groupHits('/r', const [
        SearchHit(path: '/r/b.ts', line: 2, text: 'x'),
        SearchHit(path: '/r/src/a.ts', line: 1, text: 'x'),
        SearchHit(path: '/r/b.ts', line: 9, text: 'x'),
      ]);
      expect(groups.map((g) => g.rel), ['b.ts', 'src/a.ts']);
      expect(groups[0].hits.map((h) => h.line), [2, 9]);
      expect(groups[1].name, 'a.ts');
      expect(groups[1].dir, 'src');
    });

    test('highlightParts is case-insensitive and safe', () {
      expect(highlightParts('Run the Build now', 'build'), ('Run the ', 'Build', ' now'));
      expect(highlightParts('nothing', 'zz'), ('nothing', '', ''));
      expect(highlightParts('a.b', '.'), ('a', '.', 'b'));
      expect(highlightParts('x', '  '), ('x', '', ''));
    });

    test('relative / base / under', () {
      expect(searchRelative('/r', '/r/a/b'), 'a/b');
      expect(searchRelative('/r', '/other/a'), '/other/a');
      expect(searchRelative('/', '/a'), 'a');
      expect(searchBaseName('C:\\x\\y.ts'), 'y.ts');
      expect(searchIsUnder('/r', '/r/x'), isTrue);
      expect(searchIsUnder('/r', '/rx/y'), isFalse);
      expect(searchIsUnder('/', '/anything'), isTrue);
    });
  });

  group('fuzzy', () {
    test('fuzzyScore matches the Tauri port', () {
      expect(fuzzyScore('lis', 'src/list.ts'), closeTo(4 + 8 * 0.05, 1e-9));
      expect(fuzzyScore('abc', 'abc'), 0);
      expect(fuzzyScore('zz', 'src/list.ts'), -1);
      expect(fuzzyScore('lt', 'list.ts'), closeTo(2 + 5 * 0.05, 1e-9));
    });

    final files = [
      for (final rel in ['lib/sessions.dart', 'src/list.ts', 'docs/notes/build.md', 'README.md', 'src/blist.ts'])
        IndexedFile(path: '$fakeRoot/$rel', rel: rel),
    ];

    test('quick open "lis" finds list.ts first', () {
      final r = rankFiles(files, 'lis');
      expect(r.first.rel, 'src/list.ts');
      expect(r.map((f) => f.rel), containsAll(['src/blist.ts', 'lib/sessions.dart']));
      // name contains before subsequence-only
      expect(r.indexOf(files[4]), lessThan(r.indexOf(files[0])));
    });

    test('empty query lists the first 100 in tree order; no match → empty', () {
      final many = [for (var i = 0; i < 150; i++) IndexedFile(path: '/r/f$i', rel: 'f$i')];
      expect(rankFiles(many, '').length, maxQuickOpenResults);
      expect(rankFiles(many, '  ').first.rel, 'f0');
      expect(rankFiles(files, 'qqq'), isEmpty);
      expect(rankFiles(files, 'README').first.rel, 'README.md');
    });
  });

  group('LinkSearchSource', () {
    test('list_dir_tree {path} and search_in_files {root, query} (trimmed)', () async {
      final calls = <(String, String, Map<String, Object?>, Duration)>[];
      final src = LinkSearchSource(rpc: (c, cmd, args, t) async {
        calls.add((c, cmd, args, t));
        if (cmd == 'list_dir_tree') {
          return {
            'nodes': [
              {'name': 'a', 'path': '/r/a', 'is_dir': false},
            ],
            'truncated': false,
          };
        }
        return [
          {'path': '/r/a', 'line': 3, 'text': 'hello'},
        ];
      });
      final idx = await src.files('mac', '/r');
      expect(idx.files.single.rel, 'a');
      final hits = await src.searchInFiles('mac', '/r', '  hello ');
      expect(hits.single.displayLine, 4);
      expect(await src.searchInFiles('mac', '/r', '   '), isEmpty);
      expect(calls.length, 2);
      expect(calls[0].$1, 'mac');
      expect(calls[0].$2, 'list_dir_tree');
      expect(calls[0].$3, {'path': '/r'});
      expect(calls[1].$2, 'search_in_files');
      expect(calls[1].$3, {'root': '/r', 'query': 'hello'});
      expect(calls[1].$4, const Duration(seconds: 60));
    });

    test('errors become readable SearchFailure texts', () async {
      Future<void> expectText(Object err, String text) async {
        final src = LinkSearchSource(rpc: (c, cmd, a, t) async => throw err);
        await expectLater(
          src.searchInFiles('m', '/r', 'x'),
          throwsA(isA<SearchFailure>().having((e) => e.text, 'text', text)),
        );
        await expectLater(src.files('m', '/r'), throwsA(isA<SearchFailure>().having((e) => e.text, 'text', text)));
      }

      await expectText(const LinkError('search_in_files: the computer did not answer'), 'the computer did not answer');
      await expectText(const LinkError('list_dir_tree: the computer did not answer'), 'the computer did not answer');
      await expectText(const LinkError('outside the folders open in Playdown'), 'outside the folders open in Playdown');
      await expectText(const LinkError('not connected to the computer'), 'not connected to the computer');
      await expectText(TimeoutException('x'), 'the computer did not answer');
      await expectText(Exception('boom'), 'boom');
    });

    test('changes: fs_change under the root only', () async {
      final ctl = StreamController<Map<String, dynamic>>.broadcast();
      final asked = <(String, String)>[];
      final src = LinkSearchSource(
        rpc: (c, cmd, a, t) async => null,
        events: (c, ev) {
          asked.add((c, ev));
          return ctl.stream;
        },
      );
      var n = 0;
      final sub = src.changes('mac', '/r').listen((_) => n++);
      ctl.add({
        'ev': 'fs_change',
        'paths': ['/other/x'],
      });
      ctl.add({
        'ev': 'fs_change',
        'paths': ['/r/src/a.ts'],
      });
      ctl.add({'ev': 'fs_change'});
      ctl.add({
        'ev': 'fs_change',
        'paths': ['/rx/a'],
      });
      // S-D7: the watched folder named, no matching path.
      ctl.add({'ev': 'fs_change', 'root': '/r', 'paths': <String>[]});
      ctl.add({'ev': 'fs_change', 'root': '/other', 'paths': <String>[]});
      await Future<void>.delayed(Duration.zero);
      expect(n, 3);
      expect(asked.single, ('mac', 'fs_change'));
      await sub.cancel();
      await ctl.close();
      // No events hook: never fires.
      expect(await LinkSearchSource(rpc: (c, cmd, a, t) async => null).changes('m', '/r').isEmpty, isTrue);
    });
  });

  test('SearchRoutes', () {
    expect(SearchRoutes.page('mac 1', '/home/me/my proj'), '/files/mac%201/search?root=%2Fhome%2Fme%2Fmy+proj');
    final all = Uri.parse(SearchRoutes.page('mac', '/r', mode: SearchMode.all, query: 'a b'));
    expect(all.path, '/files/mac/search');
    expect(all.queryParameters, {'root': '/r', 'mode': 'all', 'q': 'a b'});
    expect(SearchRoutes.modeOf(all.queryParameters['mode']), SearchMode.all);
    expect(SearchRoutes.modeOf(null), SearchMode.contents);
    expect(SearchRoutes.modeOf('names'), SearchMode.names);
  });

  group('MemorySearchSource', () {
    test('answers like the desktop', () async {
      final src = MemorySearchSource(fakeProject());
      final hits = await src.searchInFiles('m', fakeRoot, 'build');
      // README line 2, package.json line 2, build.md lines 0 and 1
      expect(hits.map((h) => '${searchRelative(fakeRoot, h.path)}:${h.line}'), [
        'README.md:2',
        'docs/notes/build.md:0',
        'docs/notes/build.md:1',
        'package.json:2',
      ]);
      expect(hits.first.text, 'Run the build with `pnpm build`.');
      final idx = await src.files('m', fakeRoot);
      expect(idx.files.length, 6);
      final big = MemorySearchSource({'/r/a': List.filled(600, 'x').join('\n')});
      expect((await big.searchInFiles('m', '/r', 'x')).length, maxSearchResults);
    });
  });
}

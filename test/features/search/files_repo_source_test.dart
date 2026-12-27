// W4-D: search over W4-A's FilesRepo (the optional source the integrator can
// switch to). Uses a minimal FilesLink fake of our own.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/features/files/data/files_link.dart';
import 'package:playdown_mobile/features/files/data/errors.dart' show FilesError, FilesErrorKind;
import 'package:playdown_mobile/features/files/data/files_repo.dart';
import 'package:playdown_mobile/features/search/data/files_repo_source.dart';
import 'package:playdown_mobile/features/search/search.dart';

class _Link implements FilesLink {
  final handlers = <String, Set<void Function(Map<String, dynamic>)>>{};
  final statusCtl = StreamController<LinkStatus>.broadcast();
  Object? Function(String cmd, Map<String, dynamic> args) answer = (c, a) => null;
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  LinkStatus get status => const LinkStatus(state: LinkState.up);

  @override
  Stream<LinkStatus> get statusChanges => statusCtl.stream;

  @override
  void Function() on(String ev, void Function(Map<String, dynamic> ev) fn) {
    final s = handlers.putIfAbsent(ev, () => {})..add(fn);
    return () => s.remove(fn);
  }

  void emit(String ev, Map<String, dynamic> body) {
    for (final h in List.of(handlers[ev] ?? const <void Function(Map<String, dynamic>)>{})) {
      h({'ev': ev, ...body});
    }
  }

  @override
  Future<Object?> rpc(String cmd, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 30)}) async {
    calls.add((cmd, args));
    return answer(cmd, args);
  }
}

void main() {
  test('files, search and changes through the repo', () async {
    final link = _Link();
    final repo = FilesRepo.over(link, computer: 'mac');
    final src = FilesRepoSearchSource((c) => repo);
    link.answer = (cmd, args) => switch (cmd) {
      'list_dir_tree' => {
        'nodes': [
          {
            'name': 'src',
            'path': '/r/src',
            'is_dir': true,
            'children': [
              {'name': 'list.ts', 'path': '/r/src/list.ts', 'is_dir': false},
            ],
          },
        ],
        'truncated': true,
      },
      'search_in_files' => [
        {'path': '/r/src/list.ts', 'line': 2, 'text': 'export function listChats() {'},
      ],
      _ => null,
    };
    final idx = await src.files('mac', '/r');
    expect(idx.files.single.rel, 'src/list.ts');
    expect(idx.truncated, isTrue);
    final hits = await src.searchInFiles('mac', '/r', ' list ');
    expect(hits.single.displayLine, 3);
    expect(link.calls.last.$1, 'search_in_files');
    expect(link.calls.last.$2, {'root': '/r', 'query': 'list'});
    expect(await src.searchInFiles('mac', '/r', ' '), isEmpty);

    var n = 0;
    final sub = src.changes('mac', '/r').listen((_) => n++);
    link.emit('fs_change', {
      'paths': ['/elsewhere/x'],
    });
    link.emit('fs_change', {
      'paths': ['/r/src/new.ts'],
    });
    await Future<void>.delayed(Duration.zero);
    expect(n, 1);
    await sub.cancel();
    repo.dispose();
  });

  test('offline: the copy is searched; without one the reason stays', () async {
    final link = _Link()..answer = (c, a) => throw const FilesError(FilesErrorKind.offline, 'away');
    final repo = FilesRepo.over(link, computer: 'mac');
    const hit = SearchHit(path: '/r/a', line: 1, text: 'x');
    final src = FilesRepoSearchSource((c) => repo, searchCopy: (c, root, q) async => root == '/r' ? const [hit] : null);
    expect((await src.searchInFiles('mac', '/r', 'x')).single.path, '/r/a');
    await expectLater(src.searchInFiles('mac', '/s', 'x'), throwsA(isA<SearchFailure>()));
    repo.dispose();
  });

  test('errors carry the files data text', () async {
    final link = _Link()..answer = (c, a) => throw const LinkError('outside the folders open in Playdown');
    final repo = FilesRepo.over(link, computer: 'mac');
    final src = FilesRepoSearchSource((c) => repo);
    await expectLater(
      src.searchInFiles('mac', '/r', 'x'),
      throwsA(isA<SearchFailure>().having((e) => e.text, 'text', isNotEmpty)),
    );
    await expectLater(src.files('mac', '/r'), throwsA(isA<SearchFailure>()));
    repo.dispose();
  });
}

// RepoFilesPort: the browser over W4-A's FilesRepo (the recommended wiring),
// checked against a fake link in W4-A's FilesLink shape.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/models.dart' show GitMark;
import 'package:playdown_mobile/data/sync/models.dart' show Json;
import 'package:playdown_mobile/features/files/data/files_link.dart' as data;
import 'package:playdown_mobile/features/files/data/files_repo.dart' as data;
import 'package:playdown_mobile/features/files/ui/files_port.dart';
import 'package:playdown_mobile/features/files/ui/repo_files_port.dart';

class _Link implements data.FilesLink {
  @override
  LinkStatus status = const LinkStatus(state: LinkState.up);
  final _status = StreamController<LinkStatus>.broadcast();
  final handlers = <String, Object? Function(Json)>{};
  final calls = <String>[];
  final _on = <String, List<void Function(Json)>>{};

  @override
  Stream<LinkStatus> get statusChanges => _status.stream;

  void setStatus(LinkStatus s) {
    status = s;
    _status.add(s);
  }

  void emit(String ev, Json body) {
    for (final f in List.of(_on[ev] ?? const <void Function(Json)>[])) {
      f({'ev': ev, ...body});
    }
  }

  @override
  void Function() on(String ev, void Function(Json ev) fn) {
    (_on[ev] ??= []).add(fn);
    return () => _on[ev]?.remove(fn);
  }

  @override
  Future<Object?> rpc(String cmd, Json args, {Duration timeout = const Duration(seconds: 30)}) async {
    calls.add('$cmd ${args['path'] ?? args['root'] ?? args['from'] ?? args['dir']}');
    final h = handlers[cmd];
    if (h == null) throw LinkError('not available remotely: $cmd');
    return h(args);
  }
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  late _Link link;
  late RepoFilesPort port;
  setUp(() {
    link = _Link()
      ..handlers['fs_watch'] = ((_) => null)
      ..handlers['fs_unwatch'] = ((_) => null);
    port = RepoFilesPort(data.FilesRepo.over(link));
  });

  test('list via list_dir, else the tree', () async {
    link.handlers['list_dir'] = (_) => [
      {'name': 'a.ts', 'path': '/p/a.ts', 'is_dir': false, 'size': 5},
      {'name': 'src', 'path': '/p/src', 'is_dir': true, 'items': 2},
    ];
    final r = await port.list('/p');
    expect(r.entries.map((e) => e.name), ['src', 'a.ts']);
    expect(r.entries.first.items, 2);
    expect(r.entries.last.size, 5);
  });

  test('W4-DEV-9: .git, node_modules, dist… are left out like the desktop tree', () async {
    link.handlers['list_dir'] = (_) => [
      {'name': '.git', 'path': '/p/.git', 'is_dir': true, 'items': 10},
      {'name': 'node_modules', 'path': '/p/node_modules', 'is_dir': true, 'items': 3},
      {'name': 'dist', 'path': '/p/dist', 'is_dir': true, 'items': 1},
      {'name': 'src', 'path': '/p/src', 'is_dir': true, 'items': 2},
      {'name': '.gitignore', 'path': '/p/.gitignore', 'is_dir': false, 'size': 5},
      {'name': 'build', 'path': '/p/build', 'is_dir': false, 'size': 5},
    ];
    final r = await port.list('/p');
    expect(r.entries.map((e) => e.name), ['src', '.gitignore', 'build']);
  });

  test('git marks: A shows U (design: M/U only, W4-DEV-6), D is left out', () async {
    link.handlers['git_status'] = (_) => {
      'branch': 'main',
      'files': [
        {'path': 'a.ts', 'mark': 'M'},
        {'path': 'b.ts', 'mark': 'A'},
        {'path': 'c.ts', 'mark': 'D'},
      ],
    };
    final g = (await port.gitStatus('/p'))!;
    expect(g.branch, 'main');
    expect(g.marks, {'/p/a.ts': GitMark.modified, '/p/b.ts': GitMark.untracked});
  });

  test('errors carry the repo text; view-only refused', () async {
    link.handlers['create_file'] = (_) => throw const LinkError('outside the folders open in Playdown');
    await expectLater(port.createFile('/x'), throwsA(isA<BrowserError>()));
    link.setStatus(const LinkStatus(state: LinkState.up, viewOnly: true));
    await expectLater(port.trash('/p/a'), throwsA(isA<BrowserError>().having((e) => e.code, 'code', 'readonly')));
  });

  test('writes reach the computer', () async {
    for (final c in ['create_file', 'create_dir', 'rename_path', 'delete_path']) {
      link.handlers[c] = (_) => null;
    }
    link.handlers['import_file'] = (a) => '${a['dir']}/${a['name']}';
    await port.createFile('/p/a/b.ts');
    await port.createDir('/p/d');
    await port.rename('/p/x', '/p/y');
    await port.trash('/p/y');
    expect(await port.importFile('/p', 'x.png', Uint8List(3)), '/p/x.png');
    expect(link.calls, ['create_file /p/a/b.ts', 'create_dir /p/d', 'rename_path /p/x', 'delete_path /p/y', 'import_file /p']);
  });

  test('watch: changes under the folder, a reconnect means everything', () async {
    final got = <List<String>>[];
    final w = port.watch('/p');
    w.changes.listen(got.add);
    await _flush();
    expect(link.calls, contains('fs_watch /p'));
    link.emit('fs_change', {
      'paths': ['/p/a.ts', '/q/b.ts'],
    });
    await _flush();
    expect(got, [['/p/a.ts']]);
    link.emit('open', {});
    await _flush();
    expect(got.last, isEmpty);
    w.close();
    await _flush();
    expect(link.calls, contains('fs_unwatch /p'));
  });
}

// LinkFilesPort over a fake link: the wire formats of FEATURE_MAP section 3,
// the fallbacks for older desktops, and the watch rules (re-sent after an
// unwatch and after a reconnect; fs_change filtered per watched folder).

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkError;
import 'package:playdown_mobile/data/models.dart' show GitMark;
import 'package:playdown_mobile/features/files/ui/files_port.dart';
import 'package:playdown_mobile/features/files/ui/link_files_port.dart';

typedef Handler = Object? Function(Map<String, Object?> args);

class FakeLink implements BrowserLink {
  @override
  bool online = true;
  @override
  bool viewOnly = false;
  @override
  List<({String root, String? branch})> windows = const [];

  final handlers = <String, Handler>{};
  final calls = <(String, Map<String, Object?>)>[];
  final _status = StreamController<void>.broadcast();
  final _reconnects = StreamController<void>.broadcast();
  final _changes = StreamController<List<String>>.broadcast();

  @override
  Stream<void> get statusChanges => _status.stream;
  @override
  Stream<void> get reconnects => _reconnects.stream;
  @override
  Stream<List<String>> get fsChanges => _changes.stream;

  void reconnect() => _reconnects.add(null);
  void change(List<String> paths) => _changes.add(paths);
  List<String> sent(String cmd) => [for (final c in calls) if (c.$1 == cmd) '${c.$2['path'] ?? c.$2['root']}'];

  @override
  Future<Object?> rpc(String cmd, Map<String, Object?> args, Duration timeout) async {
    calls.add((cmd, args));
    final h = handlers[cmd];
    if (h == null) throw LinkError('not available remotely: $cmd');
    return h(args);
  }
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  group('list', () {
    test('list_dir: entries with size, time (s or ms) and items, sorted', () async {
      final link = FakeLink()
        ..handlers['list_dir'] = (_) => [
          {'name': 'b.ts', 'path': '/p/b.ts', 'is_dir': false, 'size': 4199, 'mtime': 1766757660},
          {'name': 'Z', 'path': '/p/Z', 'is_dir': true, 'items': 6},
          {'name': 'a.md', 'path': '/p/a.md', 'is_dir': false, 'size': 10, 'mtime': 1766757660000},
        ];
      final r = await LinkFilesPort(link).list('/p');
      expect(r.entries.map((e) => e.name), ['Z', 'a.md', 'b.ts']);
      expect(r.entries[0].items, 6);
      expect(r.entries[2].size, 4199);
      expect(r.entries[1].modified, r.entries[2].modified);
      expect(link.calls.single.$2, {'path': '/p'});
    });

    test('older desktop: list_dir_tree once list_dir is refused, and it stays remembered', () async {
      final link = FakeLink()
        ..handlers['list_dir_tree'] = (a) => {
          'nodes': [
            {'name': 'src', 'path': '${a['path']}/src', 'is_dir': true, 'children': [{}, {}, {}]},
            {'name': 'x.ts', 'path': '${a['path']}/x.ts', 'is_dir': false},
          ],
          'truncated': false,
        };
      final port = LinkFilesPort(link);
      final r = await port.list('/p');
      expect(r.entries.map((e) => e.name), ['src', 'x.ts']);
      expect(r.entries.first.items, 3);
      expect(r.entries.last.size, isNull);
      await port.list('/p/src');
      expect(link.calls.map((c) => c.$1), ['list_dir', 'list_dir_tree', 'list_dir_tree']);
    });

    test('a truncated tree gives no item counts', () async {
      final link = FakeLink()
        ..handlers['list_dir_tree'] = (a) => {
          'nodes': [
            {'name': 'src', 'path': '/p/src', 'is_dir': true, 'children': []},
          ],
          'truncated': true,
        };
      final r = await LinkFilesPort(link).list('/p');
      expect(r.truncated, isTrue);
      expect(r.entries.single.items, isNull);
    });

    test('W4-DEV-9: the desktop skip list is left out (folders only), list_dir and the tree', () async {
      final rows = [
        for (final d in ['.git', 'node_modules', 'dist', 'target', 'build', '.svelte-kit', '.next', '.cache', 'src', '.claude'])
          {'name': d, 'path': '/p/$d', 'is_dir': true, 'items': 1, 'children': <Object?>[]},
        {'name': 'build', 'path': '/p/sub/build', 'is_dir': false, 'size': 3},
        {'name': '.gitignore', 'path': '/p/.gitignore', 'is_dir': false, 'size': 3},
      ];
      final link = FakeLink()..handlers['list_dir'] = (_) => rows;
      final r = await LinkFilesPort(link).list('/p');
      expect(r.entries.map((e) => e.name), ['.claude', 'src', '.gitignore', 'build']);
      final old = FakeLink()..handlers['list_dir_tree'] = (_) => {'nodes': rows};
      final t = await LinkFilesPort(old).list('/p');
      expect(t.entries.map((e) => e.name), ['.claude', 'src', '.gitignore', 'build']);
    });

    test('errors become text; offline before calling', () async {
      final link = FakeLink()..handlers['list_dir'] = (_) => throw const LinkError('outside the folders open in Playdown');
      await expectLater(
        LinkFilesPort(link).list('/etc'),
        throwsA(isA<BrowserError>().having((e) => e.text, 'text', 'Outside the folders open in Playdown.')),
      );
      link.online = false;
      await expectLater(LinkFilesPort(link).list('/p'), throwsA(isA<BrowserError>().having((e) => e.code, 'code', 'offline')));
    });
  });

  group('git', () {
    test('git_status: marks by absolute path, D left out; A shows U (design: M/U only, W4-DEV-6); branch', () async {
      final link = FakeLink()
        ..handlers['git_status'] = (_) => {
          'branch': 'feat/chats',
          'files': [
            {'path': 'src/a.ts', 'mark': 'M'},
            {'path': 'src/new.ts', 'mark': 'U'},
            {'path': '/p/staged.ts', 'mark': 'A'},
            {'path': 'gone.ts', 'mark': 'D'},
          ],
        };
      final g = (await LinkFilesPort(link).gitStatus('/p'))!;
      expect(g.branch, 'feat/chats');
      expect(g.marks, {
        '/p/src/a.ts': GitMark.modified,
        '/p/src/new.ts': GitMark.untracked,
        '/p/staged.ts': GitMark.untracked,
      });
    });

    test('no git_status: null (asked once), branch from the window (S-D2)', () async {
      final link = FakeLink()..windows = [(root: '/p/', branch: 'main')];
      final port = LinkFilesPort(link);
      expect(await port.gitStatus('/p'), isNull);
      expect(await port.gitStatus('/p'), isNull);
      expect(link.sent('git_status'), hasLength(1));
      expect(port.branchOf('/p'), 'main');
      expect(port.branchOf('/q'), isNull);
    });
  });

  group('writes', () {
    test('the desktop argument names', () async {
      final link = FakeLink();
      for (final c in ['create_file', 'create_dir', 'rename_path', 'delete_path']) {
        link.handlers[c] = (_) => null;
      }
      link.handlers['import_file'] = (a) => '${a['dir']}/${a['name']} (1)';
      final port = LinkFilesPort(link);
      await port.createFile('/p/a/b.ts');
      await port.createDir('/p/docs');
      await port.rename('/p/x', '/p/y');
      await port.trash('/p/y');
      final path = await port.importFile('/p', 'pic.jpg', Uint8List.fromList([1, 2, 3]));
      expect(path, '/p/pic.jpg (1)');
      expect(link.calls.map((c) => [c.$1, c.$2]).toList(), [
        ['create_file', {'path': '/p/a/b.ts'}],
        ['create_dir', {'path': '/p/docs'}],
        ['rename_path', {'from': '/p/x', 'to': '/p/y'}],
        ['delete_path', {'path': '/p/y'}],
        ['import_file', {'dir': '/p', 'name': 'pic.jpg', 'dataBase64': base64.encode([1, 2, 3])}],
      ]);
    });

    test('view-only: refused before anything is sent', () async {
      final link = FakeLink()..viewOnly = true;
      await expectLater(LinkFilesPort(link).createFile('/p/a'), throwsA(isA<BrowserError>().having((e) => e.code, 'code', 'readonly')));
      expect(link.calls, isEmpty);
    });

    test('the computer refusing a write: its text', () async {
      final link = FakeLink()..handlers['rename_path'] = (_) => throw const LinkError('this device is view-only');
      await expectLater(
        LinkFilesPort(link).rename('/a', '/b'),
        throwsA(isA<BrowserError>().having((e) => e.text, 'text', 'This device is view-only.')),
      );
    });
  });

  group('watch', () {
    late FakeLink link;
    late LinkFilesPort port;
    setUp(() {
      link = FakeLink();
      link.handlers['fs_watch'] = (_) => null;
      link.handlers['fs_unwatch'] = (_) => null;
      port = LinkFilesPort(link);
    });

    test('one fs_watch per folder however many screens hold it', () async {
      final a = port.watch('/p');
      final b = port.watch('/p/');
      await _flush();
      expect(link.sent('fs_watch'), ['/p']);
      a.close();
      await _flush();
      expect(link.sent('fs_unwatch'), isEmpty);
      b.close();
      await _flush();
      expect(link.sent('fs_unwatch'), ['/p']);
    });

    test('fs_change goes to the watches it is under; 200 paths = everything', () async {
      final p = <List<String>>[];
      final q = <List<String>>[];
      port.watch('/p').changes.listen(p.add);
      port.watch('/q').changes.listen(q.add);
      link.change(['/p/src/a.ts', '/q/b.ts', '/r/c']);
      await _flush();
      expect(p, [['/p/src/a.ts']]);
      expect(q, [['/q/b.ts']]);
      link.change([for (var i = 0; i < 200; i++) '/r/$i']);
      await _flush();
      expect(p.last, isEmpty);
      expect(q.last, isEmpty);
    });

    test('reconnect: every watch sent again, and "anything changed"', () async {
      final got = <List<String>>[];
      port.watch('/p').changes.listen(got.add);
      port.watch('/q');
      await _flush();
      link.calls.clear();
      link.reconnect();
      await _flush();
      expect(link.sent('fs_watch'), ['/p', '/q']);
      expect(got, [<String>[]]);
    });

    test('offline when asked: sent on the next connect', () async {
      link.online = false;
      port.watch('/p');
      await _flush();
      expect(link.sent('fs_watch'), isEmpty);
      link.online = true;
      link.reconnect();
      await _flush();
      expect(link.sent('fs_watch'), ['/p']);
    });

    test('closing one folder re-sends the others (one watch per device before S-D7)', () async {
      final a = port.watch('/p');
      port.watch('/q');
      await _flush();
      link.calls.clear();
      a.close();
      await _flush();
      expect(link.sent('fs_unwatch'), ['/p']);
      expect(link.sent('fs_watch'), ['/q']);
    });
  });
}

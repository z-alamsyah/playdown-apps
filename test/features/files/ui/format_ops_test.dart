// Path helpers, the P7c meta line, and FilesOps (the FILE-2 actions with
// the Tauri guards and texts) over the fake computer.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/files/ui/files_format.dart';
import 'package:playdown_mobile/features/files/ui/files_port.dart';
import 'package:playdown_mobile/features/files/ui/files_providers.dart';

import 'support.dart';

void main() {
  group('paths', () {
    test('parent, base, join, relative', () {
      expect(parentDir('/a/b/c.ts'), '/a/b');
      expect(parentDir('/a'), '/');
      expect(parentDir('C:\\w\\x.ts'), 'C:\\w');
      expect(baseName('/a/b/'), 'b');
      expect(joinPath('/a/b/', 'c/d.ts'), '/a/b/c/d.ts');
      expect(joinPath('/', 'x'), '/x');
      expect(joinPath('C:\\w', 'x.ts'), 'C:\\w\\x.ts');
      expect(relativeTo('/a/b', '/a/b/c/d'), 'c/d');
      expect(relativeTo('/a/b', '/a/b'), '');
      expect(relativeTo('/a/b', '/a/bc'), '/a/bc');
      expect(relParts('./src//chats/'), ['src', 'chats']);
    });

    test('isUnder and topLevel', () {
      expect(isUnder('/a/b/c', '/a/b'), isTrue);
      expect(isUnder('/a/bc', '/a/b'), isFalse);
      expect(isUnder('/a/b', '/a/b/'), isTrue);
      expect(topLevel(['/p/src', '/p/src/a.ts', '/p/x.ts']), ['/p/src', '/p/x.ts']);
    });

    test('names', () {
      expect(nameProblem('a.ts'), isNull);
      expect(nameProblem('  '), '');
      expect(nameProblem('a/b.ts'), "A name can't contain / or \\.");
      expect(nameProblem('a/b.ts', nested: true), isNull);
      expect(nameProblem('../x', nested: true), 'Use a name inside this folder.');
    });
  });

  group('meta line', () {
    test('sizes as in the design', () {
      expect(formatSize(4199), '4.1 KB');
      expect(formatSize(922), '0.9 KB');
      expect(formatSize(42), '42 B');
      expect(formatSize(3 * 1024 * 1024 + 200 * 1024), '3.2 MB');
    });

    test('times: today, this week, this year, older', () {
      expect(formatWhen(DateTime(2026, 12, 26, 14, 1), kNow), '14:01');
      expect(formatWhen(DateTime(2026, 12, 21, 9), kNow), 'Mon');
      expect(formatWhen(DateTime(2026, 12, 19, 9), kNow), 'Dec 19');
      expect(formatWhen(DateTime(2025, 3, 2, 9), kNow), 'Mar 2, 2025');
    });

    test('rows', () {
      expect(entryMeta(const BrowserEntry(name: 'c', path: '/c', isDir: true, items: 6), kNow), '6 items');
      expect(entryMeta(const BrowserEntry(name: 'c', path: '/c', isDir: true, items: 1), kNow), '1 item');
      expect(entryMeta(const BrowserEntry(name: 'c', path: '/c', isDir: true), kNow), isNull);
      expect(entryMeta(BrowserEntry(name: 'a', path: '/a', isDir: false, size: 4199, modified: DateTime(2026, 12, 26, 14, 1)), kNow), '4.1 KB · 14:01');
      expect(entryMeta(const BrowserEntry(name: 'a', path: '/a', isDir: false), kNow), isNull);
    });
  });

  group('FilesOps', () {
    late FakeFilesPort port;
    late List<List<String>> changed;
    late FilesOps ops;
    const chats = '$kRoot/src/chats';
    setUp(() {
      port = p7cFixture();
      changed = [];
      ops = FilesOps(port: port, root: kRoot, changed: changed.add);
    });

    test('create: nested file creates parents; failure text', () async {
      final r = await ops.create(chats, ' a/b.ts ', isDir: false);
      expect(r.ok, isTrue);
      expect(r.paths, ['$chats/a/b.ts']);
      expect(port.nodes.containsKey('$chats/a'), isTrue);
      expect(changed.single, ['$chats/a/b.ts']);
      port.writeError = const BrowserError('failed', 'Already exists.');
      final bad = await ops.create(chats, 'docs', isDir: true);
      expect(bad.message, "Couldn't create docs: Already exists.");
    });

    test('rename: same name is a no-op; a slash is refused', () async {
      expect((await ops.rename('$chats/api.ts', 'api.ts')).paths, isEmpty);
      expect(port.calls.where((c) => c.startsWith('rename')), isEmpty);
      expect((await ops.rename('$chats/api.ts', 'x/y')).message, "A name can't contain / or \\.");
      final r = await ops.rename('$chats/api.ts', 'api2.ts');
      expect(r.paths, ['$chats/api2.ts']);
    });

    test('move: guards, top level only, the Tauri messages', () async {
      expect(FilesOps.canMoveInto(['$chats/api.ts'], chats), isFalse); // already there
      expect(FilesOps.canMoveInto(['$chats/components'], '$chats/components'), isFalse); // into itself
      expect(FilesOps.canMoveInto(['$kRoot/src'], chats), isFalse); // into a child
      expect(FilesOps.canMoveInto(['$chats/api.ts'], '$kRoot/src/db'), isTrue);
      final one = await ops.move(['$chats/api.ts'], '$kRoot/src/db');
      expect(one.message, isNull);
      expect(one.paths, ['$kRoot/src/db/api.ts']);
      final two = await ops.move(['$chats/list.ts', '$chats/export.ts'], kRoot);
      expect(two.message, 'Moved 2 items to web-app');
      expect((await ops.move(['$chats/x'], '/elsewhere')).message, 'Use a folder inside the project.');
    });

    test('move: a failure says which', () async {
      port.file('$kRoot/src/db/list.ts');
      final r = await ops.move(['$chats/list.ts'], '$kRoot/src/db');
      expect(r.ok, isFalse);
      expect(r.message, "Couldn't move list.ts: Already exists.");
    });

    test('delete: one silent, several counted', () async {
      expect((await ops.delete(['$chats/api.ts'])).message, isNull);
      final r = await ops.delete(['$chats/list.ts', '$chats/export.ts', '$chats/list.ts']);
      expect(r.message, 'Moved 2 items to Trash');
      expect(port.trashed, ['$chats/api.ts', '$chats/list.ts', '$chats/export.ts']);
    });

    test('upload: 10 MB cap per file, " (n)" names, one message', () async {
      final flashes = <String>[];
      final r = await ops.upload(chats, [picked('a.jpg', 10), picked('big.mov', uploadMax + 1), picked('a.jpg', 20)], flash: flashes.add);
      expect(flashes, ['big.mov is over 10 MB: not uploaded.']);
      expect(r.message, 'Uploaded 2 files');
      expect(r.paths, ['$chats/a.jpg', '$chats/a (1).jpg']);
      expect(r.ok, isFalse);
    });

    test('upload: the computer refusing', () async {
      port.writeError = const BrowserError('failed', 'Not available remotely: import_file.');
      final flashes = <String>[];
      final r = await ops.upload(chats, [picked('a.jpg', 10)], flash: flashes.add);
      expect(flashes, ["Couldn't upload a.jpg: Not available remotely: import_file."]);
      expect(r.message, isNull);
    });
  });
}

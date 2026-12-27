// Wave 4 device-lane fixes in the file actions:
// - W4-DEV-1: own renames / moves / deletes are passed on (pathChanged), and
//   the app glue retargets / closes the editor's open file tabs and
//   documents (a stale tab of a deleted file no longer comes back);
// - W4-DEV-2: an upload that found the link down waits for it and is sent
//   again once (a "did not answer" is not resent).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/files_routes.dart' show editorFollowsPath;
import 'package:playdown_mobile/features/editor/editor.dart';
import 'package:playdown_mobile/features/files/ui/files_port.dart';
import 'package:playdown_mobile/features/files/ui/files_providers.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';

import '../../editor/fixtures.dart' show FakeEditorLink;
import 'support.dart';

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  const chats = '$kRoot/src/chats';

  group('W4-DEV-2 upload while the link is coming back', () {
    test('waits for the link and sends once more', () async {
      final port = p7cFixture()..online = false;
      final ops = FilesOps(port: port, root: kRoot, changed: (_) {}, reconnectWait: const Duration(seconds: 2));
      final flashes = <String>[];
      Timer(const Duration(milliseconds: 20), () => port.setOnline(true));
      final r = await ops.upload(chats, [picked('w4pic.png', 10)], flash: flashes.add);
      expect(flashes, isEmpty);
      expect(r.ok, isTrue);
      expect(r.paths, ['$chats/w4pic.png']);
      expect(port.calls.where((c) => c.startsWith('import ')).length, 2);
    });

    test('gives up after the wait when the link stays down', () async {
      final port = p7cFixture()..online = false;
      final ops = FilesOps(port: port, root: kRoot, changed: (_) {}, reconnectWait: const Duration(milliseconds: 30));
      final flashes = <String>[];
      final r = await ops.upload(chats, [picked('w4pic.png', 10)], flash: flashes.add);
      expect(r.ok, isFalse);
      expect(flashes, ["Couldn't upload w4pic.png: Not connected to the computer."]);
      expect(port.calls.where((c) => c.startsWith('import ')).length, 1);
    });

    test('"did not answer" is not sent again (the file may have landed)', () async {
      final port = p7cFixture()..writeError = const BrowserError('offline', 'The computer did not answer.');
      final ops = FilesOps(port: port, root: kRoot, changed: (_) {}, reconnectWait: const Duration(milliseconds: 30));
      final r = await ops.upload(chats, [picked('w4pic.png', 10)]);
      expect(r.ok, isFalse);
      expect(port.calls.where((c) => c.startsWith('import ')).length, 1);
    });
  });

  group('W4-DEV-1 own renames / moves / deletes', () {
    test('FilesOps passes each one on', () async {
      final port = p7cFixture()..file('$chats/b.ts', size: 1);
      final seen = <(String, String?)>[];
      final ops = FilesOps(port: port, root: kRoot, changed: (_) {}, pathChanged: (f, t) => seen.add((f, t)));
      await ops.rename('$chats/b.ts', 'c.ts');
      await ops.move(['$chats/c.ts'], '$kRoot/src/db');
      await ops.delete(['$kRoot/src/db/c.ts']);
      expect(seen, [
        ('$chats/b.ts', '$chats/c.ts'),
        ('$chats/c.ts', '$kRoot/src/db/c.ts'),
        ('$kRoot/src/db/c.ts', null),
      ]);
    });

    test('the app glue retargets and closes the editor tabs and documents', () async {
      final port = p7cFixture()..file('$chats/b.ts', size: 1);
      final pc = FakeEditorLink()
        ..files['$chats/b.ts'] = ''
        ..files['$chats/list.ts'] = 'x';
      final c = ProviderContainer(overrides: [
        filesPathChangedProvider.overrideWith((ref) => (p, f, t) => editorFollowsPath(ref, p, f, t)),
        filesPortProvider.overrideWith((ref, cid) => port),
        editorLinkProvider.overrideWith((ref, cid) => pc),
        prefsStoreProvider.overrideWithValue(MemoryPrefsStore()),
      ]);
      addTearDown(c.dispose);
      const project = FilesRoot(kComputer, kRoot);
      const folder = EditorFolder(kComputer, kRoot);
      final tabs = c.read(openFilesProvider(folder).notifier);
      final docs = c.read(editorDocsProvider(kComputer));
      tabs
        ..open('$chats/list.ts')
        ..open('$chats/b.ts');
      docs
        ..open('$chats/list.ts', root: kRoot)
        ..open('$chats/b.ts', root: kRoot);
      await _settle();
      docs.setContent('$chats/b.ts', 'typed');

      final ops = c.read(filesOpsProvider(project));
      await ops.rename('$chats/b.ts', 'c.ts');
      expect(c.read(openFilesProvider(folder)).paths, ['$chats/list.ts', '$chats/c.ts']);
      expect(c.read(openFilesProvider(folder)).active, '$chats/c.ts');
      expect(docs['$chats/b.ts'], isNull);
      expect(docs['$chats/c.ts']?.content, 'typed'); // edits follow
      expect(docs['$chats/c.ts']?.path, '$chats/c.ts');

      // A folder move takes the files inside along.
      await ops.move([chats], '$kRoot/src/db');
      expect(c.read(openFilesProvider(folder)).paths, ['$kRoot/src/db/chats/list.ts', '$kRoot/src/db/chats/c.ts']);
      expect(docs['$kRoot/src/db/chats/c.ts']?.content, 'typed');

      await ops.delete(['$kRoot/src/db/chats/c.ts']);
      expect(c.read(openFilesProvider(folder)).paths, ['$kRoot/src/db/chats/list.ts']);
      expect(docs['$kRoot/src/db/chats/c.ts'], isNull);
    });
  });
}

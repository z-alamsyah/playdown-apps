import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/features/files/data/errors.dart';
import 'package:playdown_mobile/features/files/data/files_repo.dart';
import 'package:playdown_mobile/features/files/data/folder_view.dart';
import 'package:playdown_mobile/features/files/data/mock.dart';
import 'package:playdown_mobile/features/files/data/models.dart';
import 'package:playdown_mobile/features/files/data/providers.dart';

import 'fakes.dart';

void main() {
  group('FolderController', () {
    late FakeFilesLink link;
    late FilesRepo repo;

    setUp(() {
      link = project();
      repo = FilesRepo.over(link);
    });

    tearDown(() => repo.dispose());

    test('lists, marks, branch, watches the project folder', () async {
      final c = FolderController(repo, const FolderQuery('A', '/p/web', '/p/web/src/chats'));
      await settle(10);
      final v = c.view;
      expect(v.loaded, isTrue);
      expect([for (final e in v.entries) e.name], ['components', 'api.ts', 'list.ts', 'new.ts']);
      expect(v.markOf(v.entries[2]), FileMark.modified);
      expect(v.markOf(v.entries[3]), FileMark.untracked);
      expect(v.branch, 'main');
      expect(link.watching, ['/p/web']);
      c.dispose();
      await settle();
      expect(link.watching, isEmpty);
    });

    test('a file created on the computer shows within the debounce', () async {
      final c = FolderController(repo, const FolderQuery('A', '/p/web', '/p/web/src/chats'), debounce: const Duration(milliseconds: 30));
      await settle(10);
      link.fs!.file('/p/web/src/chats/zz.ts', 'z');
      link.change(['/p/web/src/chats/zz.ts']);
      link.change(['/p/web/src/chats/zz.ts']);
      await settle(80);
      expect(c.view.entries.map((e) => e.name), contains('zz.ts'));
      expect(link.ops('list_dir').length, 2, reason: 'a burst is one refresh');
      c.dispose();
    });

    test('an error is kept as text, not an empty list', () async {
      link.answers['list_dir'] = (_) => throw const LinkError('outside the folders open in Playdown');
      final c = FolderController(repo, const FolderQuery('A', '/etc'));
      await settle(10);
      expect(c.view.error?.text, 'Outside the folders open in Playdown.');
      expect(c.view.loaded, isTrue);
      c.dispose();
    });

    test('a refused watch is reported', () async {
      link.up(viewOnly: true);
      final c = FolderController(repo, const FolderQuery('A', '/outside/x'));
      await settle(10);
      expect(c.view.watchError?.kind, FilesErrorKind.outside);
      c.dispose();
    });
  });

  group('providers', () {
    test('a fixture: the design folder, fixed now, no computer asked', () async {
      final container = ProviderContainer(overrides: [filesFixtureProvider.overrideWithValue(FilesFixture.design())]);
      addTearDown(container.dispose);
      final q = FolderQuery('macbook', designRoot, '$designRoot/src/chats');
      final v = container.read(folderViewProvider(q));
      expect(v.entries.length, Mock.filesInChats.length);
      final now = container.read(filesNowProvider)();
      expect(entryMeta(v.entries[2], now), '4.1 KB · 14:01');
      final d = container.read(docProvider(const DocRef('macbook', '$designRoot/src/chats/list.ts')));
      expect(d!.loaded, isTrue);
      expect(container.read(notesProvider('macbook')).isEmpty, isTrue);
    });

    test('live over a fake link: folder, doc, edits, notes', () async {
      final link = project();
      final container = ProviderContainer(overrides: [filesLinkOfProvider.overrideWithValue((_) => link)]);
      addTearDown(container.dispose);
      const q = FolderQuery('A', '/p/web', '/p/web/src/chats');
      final views = <FolderView>[];
      container.listen(folderViewProvider(q), (_, v) => views.add(v), fireImmediately: true);
      await settle(10);
      expect(views.last.entries.length, 4);
      expect(link.watching, ['/p/web']);

      const ref = DocRef('A', '/p/web/README.md');
      final docs = <String?>[];
      container.listen(docProvider(ref), (_, d) => docs.add(d?.content), fireImmediately: true);
      await settle(10);
      expect(docs.last, '# Web\n');
      container.read(docStoreProvider('A')).edit('/p/web/README.md', 'edited');
      expect(docs.last, 'edited');
      expect(container.read(anyDirtyProvider('A')), isTrue);

      await container.read(notesStoreProvider('A')).add('/p/web/README.md', 0, '# Web', 'x');
      expect(container.read(notesProvider('A')).count(), 1);

      final tree = await container.read(fileTreeProvider(const FolderQuery('A', '/p/web')).future);
      expect(tree.files.length, 5);

      await container.read(folderViewProvider(q).notifier).refresh();
      expect(link.ops('list_dir').length, greaterThanOrEqualTo(2));
    });
  });
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/sessions.dart';

import 'fakes.dart';

void main() {
  group('mock mode (not wired: goldens, gallery)', () {
    late ProviderContainer c;
    setUp(() => c = ProviderContainer());
    tearDown(() => c.dispose());

    test('the fixtures as sessions data', () {
      expect(c.read(sessionsLiveProvider), isFalse);
      expect(c.read(needsYouCountProvider), Mock.needsYouBadge);
      final s = c.read(liveSessionProvider(const SessionKey('macbook', 'project-module-revamp')))!;
      expect(s.toSession(), isA<Object>());
      expect(s.toSession().preview, Mock.projectModuleRevamp.preview);
      expect(s.toSession().time, 'now');
      expect(s.toSession().shortTitle, 'Project module…');
      expect(s.where, Mock.sessionHeaderSub);
      expect(s.root, Mock.webApp.path);
      expect(c.read(canQuickAnswerProvider(s.key)), isTrue);
      expect(c.read(canQuickAnswerProvider(const SessionKey('macmini', 'release-notes'))), isFalse); // a question
      final w = c.read(liveSessionProvider(const SessionKey('macbook', 'wave-2-build')))!;
      expect((w.preview, w.previewMuted, w.progress), (Mock.wave2Build.preview, true, 0.43));
      expect(c.read(sessionsOfComputerProvider('linux'))!.online, isFalse);
      expect(c.read(sessionsOfComputerProvider('linux'))!.viewOnly, isTrue);
      expect(c.read(folderSessionsProvider(const FolderKey('macbook', '~/work/web-app'))).length, 3);
      expect(c.read(sessionRootLookupProvider)('macbook', 'pnpm-dev'), '~/work/web-app');
      expect(c.read(liveFolderProvider(const FolderKey('macbook', '~/work/web-app')))!.toFolder().id, 'web-app');
    });

    test('folder choices and recent folders as P3b draws them', () {
      final mini = c.read(folderChoicesProvider('macmini'));
      expect([for (final f in mini.open) f.name], [for (final r in Mock.wherePickerOpen) r.$1]);
      expect([for (final f in mini.recent) (f.name, f.path)], Mock.wherePickerRecent);
      expect(c.read(recentFoldersProvider('macmini')), ['~/dotfiles']);
    });

    test('history page and pending peek from the fixtures', () async {
      final page = await c.read(sessionHistoryProvider(const HistoryQuery(computer: 'macbook', ws: 'web-app')).future);
      expect(page.entries.length, Mock.resumeAllEntries.length);
      final p = await c.read(pendingPeekProvider(const SessionKey('macbook', 'project-module-revamp')).future);
      expect(p!.preview, Mock.projectModuleRevamp.preview);
    });

    test('filter: persisted, the search is not; sections and chips follow', () async {
      final prefs = MemoryPrefsStore();
      final k = ProviderContainer(overrides: [prefsStoreProvider.overrideWithValue(prefs)]);
      addTearDown(k.dispose);
      final n = k.read(sessionFilterProvider.notifier);
      n.toggleFolder(const FolderKey('macbook', '~/work/web-app'));
      n.setQuery('build');
      expect(k.read(filterChipsProvider).map((c) => c.label), Mock.p1Filters);
      expect(k.read(filteredSessionsProvider).working.single.id, 'wave-2-build');
      expect(prefs.get(SessionPrefs.filter)['folders'], [
        ['macbook', '~/work/web-app'],
      ]);
      // A new run reads the stored filter, without the search text.
      final k2 = ProviderContainer(overrides: [prefsStoreProvider.overrideWithValue(prefs)]);
      addTearDown(k2.dispose);
      expect(k2.read(sessionFilterProvider), mockP1Filter.copyWith(computers: {'macbook'}));
      expect(k2.read(sessionFilterProvider).query, '');
      k2.read(sessionFilterProvider.notifier).reset();
      expect(k2.read(sessionFilterProvider).isDefault, isTrue);
    });

    test('tests can fix the snapshot and the filter', () {
      final k = ProviderContainer(
        overrides: [
          sessionsSnapshotProvider.overrideWith(() => SessionsSnapshotNotifier(SessionsSnapshot.empty)),
          sessionFilterProvider.overrideWith(() => SessionFilterNotifier(mockP1Filter)),
        ],
      );
      addTearDown(k.dispose);
      expect(k.read(liveSessionsProvider), isEmpty);
      expect(k.read(sessionFilterProvider).count, 2);
    });
  });

  group('live mode with a fake link', () {
    test('index, actions and the local prefs through the providers', () async {
      final link = FakeSessionLink();
      final prefs = MemoryPrefsStore();
      final local = SessionsLocal(prefs);
      final index = SessionsIndex(linkOf: (_) => link, local: local)..setComputers(const [IndexComputer(id: 'A', name: 'Office Mac')]);
      final k = ProviderContainer(
        overrides: [
          sessionsLiveProvider.overrideWithValue(true),
          prefsStoreProvider.overrideWithValue(prefs),
          sessionLinkOfProvider.overrideWithValue((_) => link),
          sessionsIndexProvider.overrideWithValue(index),
        ],
      );
      addTearDown(() {
        k.dispose();
        index.dispose();
      });
      final sub = k.listen(liveSessionsProvider, (_, _) {});
      addTearDown(sub.close);
      link.up(hello: {'home': '/Users/me', 'playdown': true});
      link.workspaces([wsRow('main', '/Users/me/p/main')]);
      link.sessions([row('t1', 'blocked', 'main')]);
      await settle();
      expect(k.read(needsYouCountProvider), 1);
      expect(k.read(liveSessionsProvider).single.folderPath, '~/p/main');
      expect(k.read(sessionRootLookupProvider)('A', 't1'), '/Users/me/p/main');
      // A terminal has no pending to read.
      expect(k.read(canQuickAnswerProvider(const SessionKey('A', 't1'))), isFalse);
      // Actions see the live snapshot.
      k.read(sessionActionsProvider).close(const SessionKey('A', 't1'));
      expect(link.ops('close').single['id'], 't1');
      // Local prefs drive their providers.
      await local.rememberFolder('A', '/Users/me/p/old');
      expect(k.read(recentFoldersProvider('A')), ['/Users/me/p/old']);
      final choices = k.read(folderChoicesProvider('A'));
      expect([for (final f in choices.open) f.name], ['main']);
      expect([for (final f in choices.recent) f.path], ['~/p/old']);
      await local.setHidden(const SessionKey('A', 't1'), true);
      expect(k.read(hiddenTabsProvider), {const SessionKey('A', 't1')});
      await local.setMuted('A', 'r:t1', true);
      expect(k.read(sessionMutesProvider('A')), {'r:t1'});
      await local.setTabOrder(const FolderKey('A', '/Users/me/p/main'), ['s:t1']);
      expect(k.read(tabOrderProvider(const FolderKey('A', '/Users/me/p/main'))), ['s:t1']);
    });
  });
}

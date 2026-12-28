import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/sessions.dart';

import 'fakes.dart';

void main() {
  group('mock mode (not wired: goldens, gallery)', () {
    late Deps c;
    setUp(() => c = appDeps());
    tearDown(() => c.close());

    test('the fixtures as sessions data', () {
      expect(c.read<SessionsLive>().it, isFalse);
      expect(c.read<NeedsYouCountCubit>().state, Mock.needsYouBadge);
      final s = c.read<LiveSessionCubit>(const SessionKey('macbook', 'project-module-revamp')).state!;
      expect(s.toSession(), isA<Object>());
      expect(s.toSession().preview, Mock.projectModuleRevamp.preview);
      expect(s.toSession().time, 'now');
      expect(s.toSession().shortTitle, 'Project module…');
      expect(s.where, Mock.sessionHeaderSub);
      expect(s.root, Mock.webApp.path);
      expect(c.read<CanQuickAnswerCubit>(s.key).state, isTrue);
      expect(c.read<CanQuickAnswerCubit>(const SessionKey('macmini', 'release-notes')).state, isFalse); // a question
      final w = c.read<LiveSessionCubit>(const SessionKey('macbook', 'wave-2-build')).state!;
      expect((w.preview, w.previewMuted, w.progress), (Mock.wave2Build.preview, true, 0.43));
      expect(c.read<SessionsOfComputerCubit>('linux').state!.online, isFalse);
      expect(c.read<SessionsOfComputerCubit>('linux').state!.viewOnly, isTrue);
      expect(c.read<FolderSessionsCubit>(const FolderKey('macbook', '~/work/web-app')).state.length, 3);
      expect(c.read<SessionRootOf>().it('macbook', 'pnpm-dev'), '~/work/web-app');
      expect(c.read<LiveFolderCubit>(const FolderKey('macbook', '~/work/web-app')).state!.toFolder().id, 'web-app');
    });

    test('folder choices and recent folders as P3b draws them', () {
      final mini = c.read<FolderChoicesCubit>('macmini').state;
      expect([for (final f in mini.open) f.name], [for (final r in Mock.wherePickerOpen) r.$1]);
      expect([for (final f in mini.recent) (f.name, f.path)], Mock.wherePickerRecent);
      expect(c.read<RecentFoldersCubit>('macmini').state, ['~/dotfiles']);
    });

    test('history page and pending peek from the fixtures', () async {
      final page = await c.read<SessionHistoryCubit>(const HistoryQuery(computer: 'macbook', ws: 'web-app')).future;
      expect(page.entries.length, Mock.resumeAllEntries.length);
      final p = await c.read<PendingPeekCubit>(const SessionKey('macbook', 'project-module-revamp')).future;
      expect(p!.preview, Mock.projectModuleRevamp.preview);
    });

    test('filter: persisted, the search is not; sections and chips follow', () async {
      final prefs = MemoryPrefsStore();
      final k = appDeps([put<PrefsStore>(prefs)]);
      addTearDown(k.close);
      final n = k.read<SessionFilterCubit>();
      n.toggleFolder(const FolderKey('macbook', '~/work/web-app'));
      n.setQuery('build');
      expect(k.read<FilterChipsCubit>().state.map((c) => c.label), Mock.p1Filters);
      expect(k.read<FilteredSessionsCubit>().state.working.single.id, 'wave-2-build');
      expect(prefs.get(SessionPrefs.filter)['folders'], [
        ['macbook', '~/work/web-app'],
      ]);
      // A new run reads the stored filter, without the search text.
      final k2 = appDeps([put<PrefsStore>(prefs)]);
      addTearDown(k2.close);
      expect(k2.read<SessionFilterCubit>().state, mockP1Filter.copyWith(computers: {'macbook'}));
      expect(k2.read<SessionFilterCubit>().state.query, '');
      k2.read<SessionFilterCubit>().reset();
      expect(k2.read<SessionFilterCubit>().state.isDefault, isTrue);
    });

    test('tests can fix the snapshot and the filter', () {
      final k = appDeps([
          make<SessionsSnapshotCubit>((deps) => SessionsSnapshotCubit(deps, SessionsSnapshot.empty)),
          make<SessionFilterCubit>((deps) => SessionFilterCubit(deps, mockP1Filter)),
        ]);
      addTearDown(k.close);
      expect(k.read<LiveSessionsCubit>().state, isEmpty);
      expect(k.read<SessionFilterCubit>().state.count, 2);
    });
  });

  group('live mode with a fake link', () {
    test('index, actions and the local prefs through the providers', () async {
      final link = FakeSessionLink();
      final prefs = MemoryPrefsStore();
      final local = SessionsLocal(prefs);
      final index = SessionsIndex(linkOf: (_) => link, local: local)..setComputers(const [IndexComputer(id: 'A', name: 'Office Mac')]);
      final k = appDeps([
          put(SessionsLive(true)),
          put<PrefsStore>(prefs),
          put(SessionLinkOf((_) => link)),
          put<SessionsIndex>(index),
        ]);
      addTearDown(() {
        k.close();
        index.dispose();
      });
      final sub = k.listen((LiveSessionsCubit c) => c.state, (_, _) {});
      addTearDown(sub.close);
      link.up(hello: {'home': '/Users/me', 'playdown': true});
      link.workspaces([wsRow('main', '/Users/me/p/main')]);
      link.sessions([row('t1', 'blocked', 'main')]);
      await settle();
      expect(k.read<NeedsYouCountCubit>().state, 1);
      expect(k.read<LiveSessionsCubit>().state.single.folderPath, '~/p/main');
      expect(k.read<SessionRootOf>().it('A', 't1'), '/Users/me/p/main');
      // A terminal has no pending to read.
      expect(k.read<CanQuickAnswerCubit>(const SessionKey('A', 't1')).state, isFalse);
      // Actions see the live snapshot.
      k.read<SessionActions>().close(const SessionKey('A', 't1'));
      expect(link.ops('close').single['id'], 't1');
      // Local prefs drive their cubits.
      await local.rememberFolder('A', '/Users/me/p/old');
      expect(k.read<RecentFoldersCubit>('A').state, ['/Users/me/p/old']);
      final choices = k.read<FolderChoicesCubit>('A').state;
      expect([for (final f in choices.open) f.name], ['main']);
      expect([for (final f in choices.recent) f.path], ['~/p/old']);
      await local.setHidden(const SessionKey('A', 't1'), true);
      expect(k.read<HiddenTabsCubit>().state, {const SessionKey('A', 't1')});
      await local.setMuted('A', 'r:t1', true);
      expect(k.read<SessionMutesCubit>('A').state, {'r:t1'});
      await local.setTabOrder(const FolderKey('A', '/Users/me/p/main'), ['s:t1']);
      expect(k.read<TabOrderCubit>(const FolderKey('A', '/Users/me/p/main')).state, ['s:t1']);
    });
  });
}

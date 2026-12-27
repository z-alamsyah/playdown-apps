import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/local_store.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart';

void main() {
  late MemoryPrefsStore prefs;
  late SessionsLocal local;

  setUp(() {
    prefs = MemoryPrefsStore();
    local = SessionsLocal(prefs);
  });

  test('recent folders: newest first, no duplicates, at most 8, per computer', () async {
    for (var i = 0; i < 10; i++) {
      await local.rememberFolder('A', '/p/$i');
    }
    await local.rememberFolder('A', '/p/5/');
    final r = local.recentFolders('A');
    expect(r.length, maxRecentFolders);
    expect(r.first, '/p/5/');
    expect(r.where((x) => x.startsWith('/p/5')).length, 1);
    expect(local.recentFolders('B'), isEmpty);
  });

  test('seen folders: the open ones first, at most 12; unchanged list is not written', () async {
    await local.rememberSeen('A', const [SeenFolder('/p/a', 'a'), SeenFolder('/p/b', '')]);
    await local.rememberSeen('A', const [SeenFolder('/p/c', 'c')]);
    expect([for (final s in local.seenFolders('A')) s.name], ['c', 'a', 'b']);
    var writes = 0;
    final sub = prefs.changes().listen((_) => writes++);
    await local.rememberSeen('A', const [SeenFolder('/p/c', 'c')]);
    expect(writes, 0);
    for (var i = 0; i < 20; i++) {
      await local.rememberSeen('A', [SeenFolder('/q/$i', '$i')]);
    }
    expect(local.seenFolders('A').length, maxSeenFolders);
    await local.forgetFolder('A', '/q/19');
    expect(local.seenFolders('A').first.root, '/q/18');
    await sub.cancel();
  });

  test('workspaces cache and home survive a reopen of the store', () async {
    await local.cacheWorkspaces('A', [
      {'root': '/p/main', 'name': 'main', 'branch': 'dev'},
    ]);
    await local.setHome('A', '/Users/me');
    final again = SessionsLocal(MemoryPrefsStore({for (final n in prefs.names) n: prefs.get(PrefKeys.json(n))}));
    expect(again.cachedWorkspaces('A').single['branch'], 'dev');
    expect(again.home('A'), '/Users/me');
    expect(again.home('B'), isNull);
  });

  test('hidden tabs ("Keep running"), pruned when the session is gone', () async {
    const t1 = SessionKey('A', 't1'), t2 = SessionKey('A', 't2');
    await local.setHidden(t1, true);
    await local.setHidden(t2, true);
    expect(local.hiddenTabs(), {t1, t2});
    expect(local.isHidden(t1), isTrue);
    await local.pruneHidden('A', {'t2'});
    expect(local.hiddenTabs(), {t2});
    await local.setHidden(t2, false);
    expect(local.hiddenTabs(), isEmpty);
  });

  test('tab order per folder, applied with new tabs last', () async {
    const f = FolderKey('A', '/p/main');
    await local.setTabOrder(f, ['s:t2', 's:t1']);
    expect(local.tabOrder(f), ['s:t2', 's:t1']);
    expect(local.tabOrder(const FolderKey('A', '/p/other')), isEmpty);
    expect(applyTabOrder(['s:t1', 's:t3', 's:t2'], (x) => x, local.tabOrder(f)), ['s:t2', 's:t1', 's:t3']);
    await local.setTabOrder(f, const []);
    expect(local.tabOrder(f), isEmpty);
  });

  test('mutes: a chat by its Claude session id, a terminal by row id', () async {
    expect(muteIdOf('c1', sid: 'abc'), 's:abc');
    expect(muteIdOf('t1'), 'r:t1');
    await local.setMuted('A', muteIdOf('c1', sid: 'abc'), true);
    expect(local.isMuted('A', 's:abc'), isTrue);
    expect(local.isMuted('B', 's:abc'), isFalse);
    await local.setMuted('A', 's:abc', false);
    expect(local.mutes('A'), isEmpty);
  });

  test('forgetComputer drops everything kept for it', () async {
    await local.rememberFolder('A', '/p');
    await local.setHome('A', '/h');
    await local.setMuted('A', 'r:t1', true);
    await local.rememberFolder('B', '/q');
    await local.forgetComputer('A');
    expect(local.recentFolders('A'), isEmpty);
    expect(local.home('A'), isNull);
    expect(local.mutes('A'), isEmpty);
    expect(local.recentFolders('B'), ['/q']);
  });
}

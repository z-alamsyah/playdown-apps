// The first load of a computer that was just paired: what is asked for, what
// is kept, and that nothing makes it hang.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkState;
import 'package:playdown_mobile/features/composer/project_files.dart' show ProjectTree;
import 'package:playdown_mobile/features/files/ui/files_port.dart';
import 'package:playdown_mobile/features/pairing/data/first_load.dart';
import 'package:playdown_mobile/features/sessions/data/sessions.dart';

class FakeSource implements FirstLoadSource {
  ComputerSessions? computer = const ComputerSessions(id: 'mac', name: 'Mac');
  final _changes = StreamController<void>.broadcast();
  final List<String> asked = [];
  final Set<String> kept = {};

  /// Fail this many times: by what is asked.
  final Map<String, int> fail = {};

  /// Never answered.
  final Set<String> silent = {};

  void set(ComputerSessions? c) {
    computer = c;
    _changes.add(null);
  }

  Future<T> _ask<T>(String what, T answer) async {
    asked.add(what);
    if (silent.contains(what)) return Completer<T>().future;
    await Future<void>.delayed(Duration.zero);
    final n = fail[what] ?? 0;
    if (n > 0) {
      fail[what] = n - 1;
      throw const BrowserError('failed', 'no');
    }
    return answer;
  }

  @override
  ComputerSessions? get now => computer;
  @override
  Stream<void> get changes => _changes.stream;
  @override
  Future<BrowserListing> list(String dir) => _ask(
    'list $dir',
    BrowserListing([
      if (dir.split('/').length == 2)
        for (final n in ['src', 'node_modules']) BrowserEntry(name: n, path: '$dir/$n', isDir: true),
      BrowserEntry(name: 'a.md', path: '$dir/a.md', isDir: false),
    ]),
  );
  @override
  Future<GitSnapshot?> git(String root) => _ask('git $root', root == '/plain' ? null : const GitSnapshot(branch: 'main'));
  @override
  Future<ProjectTree> names(String root) => _ask('names $root', ProjectTree.of(root, const ['a.md']));
  @override
  Future<bool> chat(String id) => _ask('chat $id', true);
  @override
  Future<bool> meters() => _ask('meters', true);
  @override
  Future<void> keepListing(String dir, BrowserListing r) async => kept.add('list $dir');
  @override
  Future<void> keepMarks(String root, GitSnapshot git) async => kept.add('git $root');
  @override
  Future<void> keepNames(String root, ProjectTree tree) async => kept.add('names $root');
}

ComputerSessions computer({
  List<String> roots = const ['/web', '/plain'],
  int chats = 4,
  LinkState state = LinkState.up,
  int listed = -1,
  bool? playdown,
}) => ComputerSessions(
  id: 'mac',
  name: 'Mac',
  state: state,
  playdown: playdown,
  folders: [
    for (final r in roots)
      LiveFolder(
        key: FolderKey('mac', r),
        name: r,
        path: r,
        computerName: 'Mac',
        sessions: r == roots.first ? chats + 1 : 0,
      ),
  ],
  sessions: [
    for (var i = 0; i < (listed < 0 ? chats + 1 : listed); i++)
      LiveSession(
        key: SessionKey('mac', 's$i'),
        label: 's$i',
        rawStatus: 'idle',
        chat: i < chats,
        ws: 'w',
        computerName: 'Mac',
      ),
  ],
);

FirstLoad start(FakeSource s) => FirstLoad(
  s,
  connectWait: const Duration(milliseconds: 60),
  listWait: const Duration(milliseconds: 60),
);

void main() {
  test('waits for the computer and its lists, then brings folders, git, names, chats and meters', () async {
    final s = FakeSource();
    final load = start(s);
    final seen = <double?>[];
    load.state.addListener(() => seen.add(load.state.value.fraction));
    await pumpEventQueue();
    expect(s.asked, isEmpty);
    s.set(computer(listed: 1)); // the folders say there are five sessions
    await pumpEventQueue();
    expect(s.asked, isEmpty);
    s.set(computer());
    final end = await load.done;
    expect(s.asked.toSet(), {
      'meters',
      for (final r in ['/web', '/plain']) ...['list $r', 'list $r/src', 'git $r', 'names $r'],
      for (var i = 0; i < 4; i++) 'chat s$i',
    }, reason: 'no terminal, and not into node_modules');
    expect(s.kept, {
      for (final r in ['/web', '/plain']) ...['list $r', 'list $r/src', 'names $r'],
      'git /web',
    });
    expect((end.folders, end.foldersDone, end.sessions, end.sessionsDone), (2, 2, 4, 4));
    expect((end.missing, end.metersDone, end.finished), (0, true, true));
    final steps = seen.whereType<double>().toList();
    expect(steps, [...steps]..sort(), reason: 'the bar only grows');
    expect(steps.last, 1);
  });

  test('a part that fails is tried again; one that fails twice is counted, the rest goes on', () async {
    final s = FakeSource()
      ..set(computer())
      ..fail.addAll({'chat s1': 1, 'names /web': 2, 'list /web/src': 9});
    final end = await start(s).done;
    expect(s.asked.where((a) => a == 'chat s1').length, 2);
    expect(end.missing, 1);
    expect((end.foldersDone, end.sessionsDone), (2, 4));
    expect(s.kept, isNot(contains('names /web')));
  });

  test('ends by itself: not connected, connection lost, Playdown closed, computer removed', () async {
    final off = await start(FakeSource()).done;
    expect((off.missing, off.known, off.fraction), (1, false, 1.0));

    final lost = FakeSource()..set(computer());
    for (var i = 0; i < 4; i++) {
      lost.fail['chat s$i'] = 9;
    }
    final load = start(lost);
    await pumpEventQueue(times: 1);
    lost.set(computer(state: LinkState.idle));
    expect((await load.done).missing, 4);

    final closed = FakeSource()..set(computer(playdown: false, roots: const [], chats: 0));
    expect((await start(closed).done).missing, 0);
    expect(closed.asked, isEmpty);

    final gone = FakeSource()..set(computer());
    final g = start(gone);
    gone.set(null);
    expect((await g.done).finished, isTrue);
  });

  test('nothing open: only the meters', () async {
    final s = FakeSource()..set(computer(roots: const [], chats: 0, listed: 0));
    final end = await start(s).done;
    expect(s.asked, ['meters']);
    expect(end.missing, 0);
  });
}

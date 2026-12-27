// The first load of a computer that was just paired: everything a screen
// needs to show something at once is brought to this device while the pairing
// screen still says "Preparing":
//
//   folders   the listing of every open folder and of the folders right inside
//             it, its git marks, and the name, size and time of all its files
//             (deeper folders are put together from those)
//   sessions  the newest 50 turns of every chat (10, then 20 and 20) with what
//             the computer says about it
//   meters    one reading of CPU, RAM, processes, tokens and limits
//
// Nothing of it stays in memory, and every part has its time limit: one that
// does not come is counted in [FirstLoadState.missing] and loads when it is
// opened, like before.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/offline/offline_store.dart';
import '../../../data/providers.dart' show ChatRef, chatSyncHubProvider;
import '../../composer/project_files.dart';
import '../../files/ui/files_port.dart';
import '../../files/ui/files_providers.dart';
import '../../meters/data/meter_providers.dart' show computerMetersProvider;
import '../../sessions/data/providers.dart' show sessionsSnapshotProvider;
import '../../sessions/data/sessions.dart' show ComputerSessions, SessionsSnapshot;

@immutable
class FirstLoadState {
  const FirstLoadState({
    this.known = false,
    this.folders = 0,
    this.foldersDone = 0,
    this.sessions = 0,
    this.sessionsDone = 0,
    this.metersDone = false,
    this.missing = 0,
    this.finished = false,
  });

  /// What is open on the computer is known.
  final bool known;
  final int folders;
  final int foldersDone;

  /// Chats.
  final int sessions;
  final int sessionsDone;
  final bool metersDone;

  /// Parts that did not come.
  final int missing;
  final bool finished;

  /// 0..1, null while it is not known how much there is.
  double? get fraction => finished
      ? 1
      : !known
      ? null
      : (foldersDone + sessionsDone + (metersDone ? 1 : 0)) / (folders + sessions + 1);

  FirstLoadState copyWith({
    bool? known,
    int? folders,
    int? foldersDone,
    int? sessions,
    int? sessionsDone,
    bool? metersDone,
    int? missing,
    bool? finished,
  }) => FirstLoadState(
    known: known ?? this.known,
    folders: folders ?? this.folders,
    foldersDone: foldersDone ?? this.foldersDone,
    sessions: sessions ?? this.sessions,
    sessionsDone: sessionsDone ?? this.sessionsDone,
    metersDone: metersDone ?? this.metersDone,
    missing: missing ?? this.missing,
    finished: finished ?? this.finished,
  );
}

/// Where the parts come from.
abstract interface class FirstLoadSource {
  /// What is open there now; null when the computer is not paired (any more).
  ComputerSessions? get now;

  /// Fires when [now] may have changed.
  Stream<void> get changes;

  Future<BrowserListing> list(String dir);
  Future<GitSnapshot?> git(String root);
  Future<ProjectTree> names(String root);
  Future<bool> chat(String id);
  Future<bool> meters();

  Future<void> keepListing(String dir, BrowserListing r);
  Future<void> keepMarks(String root, GitSnapshot git);
  Future<void> keepNames(String root, ProjectTree tree);
}

class FirstLoad {
  FirstLoad(this.source, {this.connectWait = const Duration(seconds: 20), this.listWait = const Duration(seconds: 4)}) {
    unawaited(_run());
  }

  /// Folders right inside a project that are listed too.
  static const subfolders = 40;

  /// Chats this device keeps at most.
  static const chats = 60;

  final FirstLoadSource source;

  /// How long the computer gets to connect, and then to say what is open.
  final Duration connectWait;
  final Duration listWait;

  final ValueNotifier<FirstLoadState> state = ValueNotifier(const FirstLoadState());
  final _done = Completer<FirstLoadState>();

  /// Completes when everything is here or given up. Never fails.
  Future<FirstLoadState> get done => _done.future;

  void _set(FirstLoadState Function(FirstLoadState s) f) => state.value = f(state.value);

  Future<void> _run() async {
    try {
      await _load();
    } catch (_) {
      _set((s) => s.copyWith(missing: s.missing + 1));
    }
    _set((s) => s.copyWith(finished: true));
    _done.complete(state.value);
  }

  Future<void> _load() async {
    if (!await _until((c) => c.online, connectWait)) {
      _set((s) => s.copyWith(missing: s.missing + 1));
      return;
    }
    // The folders say how many sessions they have: until those are listed too.
    await _until(
      (c) =>
          c.playdownClosed ||
          !c.foldersCached && c.sessions.where((s) => !s.cached).length >= c.folders.fold<int>(0, (n, f) => n + f.sessions),
      listWait,
    );
    final c = source.now;
    if (c == null || c.playdownClosed) return;
    final roots = [for (final f in c.folders) if (!f.cached) f.root];
    final ids = [for (final s in c.sessions) if (s.chat && !s.cached) s.id].take(chats).toList();
    _set((s) => s.copyWith(known: true, folders: roots.length, sessions: ids.length));
    await Future.wait([
      _part(source.meters).then((_) => _set((s) => s.copyWith(metersDone: true))),
      _pool(roots, 2, (r) async {
        await _folder(r);
        _set((s) => s.copyWith(foldersDone: s.foldersDone + 1));
      }),
      _pool(ids, 3, (id) async {
        await _part(() => source.chat(id));
        _set((s) => s.copyWith(sessionsDone: s.sessionsDone + 1));
      }),
    ]);
  }

  Future<void> _folder(String root) => Future.wait([
    _part(() async {
      final top = await source.list(root);
      await source.keepListing(root, top);
      final inside = [
        for (final e in top.entries)
          if (e.isDir && !_skip.contains(e.name)) e.path,
      ];
      // These also come with the names: one that fails is not missed.
      await _pool(inside.take(subfolders).toList(), 3, (d) async {
        try {
          await source.keepListing(d, await source.list(d));
        } catch (_) {}
      });
      return true;
    }),
    _part(() async {
      // Null: not a repository.
      final g = await source.git(root);
      if (g != null) await source.keepMarks(root, g);
      return true;
    }),
    _part(() async {
      await source.keepNames(root, await source.names(root));
      return true;
    }),
  ]);

  static const _skip = {'.git', 'node_modules', 'target', 'build', '.dart_tool', '.next', 'dist'};

  /// Tries [f] twice, the second time once the computer is there again.
  Future<void> _part(Future<bool> Function() f) async {
    for (var i = 0; i < 2; i++) {
      if (source.now == null) break;
      try {
        if (await f()) return;
      } catch (_) {}
      if (i == 0 && !await _until((c) => c.online, connectWait)) break;
    }
    _set((s) => s.copyWith(missing: s.missing + 1));
  }

  static Future<void> _pool<T>(List<T> all, int wide, Future<void> Function(T x) f) async {
    final it = all.iterator;
    Future<void> worker() async {
      while (it.moveNext()) {
        await f(it.current);
      }
    }

    await Future.wait([for (var i = 0; i < wide; i++) worker()]);
  }

  /// Waits until [test] is true of the computer; false after [limit].
  Future<bool> _until(bool Function(ComputerSessions c) test, Duration limit) async {
    bool ok() {
      final c = source.now;
      return c != null && test(c);
    }

    if (ok()) return true;
    final c = Completer<bool>();
    final sub = source.changes.listen((_) {
      if (!c.isCompleted && ok()) c.complete(true);
    });
    final t = Timer(limit, () {
      if (!c.isCompleted) c.complete(ok());
    });
    final r = await c.future;
    t.cancel();
    await sub.cancel();
    return r;
  }
}

/// Starts the first load of a computer. Null: nothing to load from (mock
/// data, tests).
final firstLoadProvider = Provider<FirstLoad Function(String computer)?>((ref) => null);

/// The first load over the app's own links and stores (main.dart).
FirstLoad Function(String computer) liveFirstLoad(Ref ref) =>
    (computer) => FirstLoad(_LiveSource(ref.container, computer));

class _LiveSource implements FirstLoadSource {
  _LiveSource(this.c, this.computer);

  final ProviderContainer c;
  final String computer;

  OfflineStore get _store => c.read(offlineStoreProvider);
  FilesPort get _files => c.read(filesPortProvider(computer));

  @override
  ComputerSessions? get now => c.read(sessionsSnapshotProvider).computer(computer);

  @override
  Stream<void> get changes {
    late final StreamController<void> out;
    ProviderSubscription<SessionsSnapshot>? sub;
    out = StreamController<void>(
      onListen: () => sub = c.listen(sessionsSnapshotProvider, (_, _) => out.add(null)),
      onCancel: () => sub?.close(),
    );
    return out.stream;
  }

  @override
  Future<BrowserListing> list(String dir) => _files.list(dir);

  @override
  Future<GitSnapshot?> git(String root) => _files.gitStatus(root);

  @override
  Future<ProjectTree> names(String root) => c.read(projectTreeLoaderProvider)(computer, root);

  @override
  Future<bool> chat(String id) => c.read(chatSyncHubProvider).preload(ChatRef(computer, id));

  @override
  Future<bool> meters() async {
    final m = c.read(computerMetersProvider(computer));
    final leases = [m.acquireSys(), m.acquireProcs(), m.acquireAgents()];
    final done = Completer<void>();
    void look() {
      final sys = !m.sysSupported || m.sys?.cpuBusy != null;
      if (!done.isCompleted && sys && (m.procs != null || m.procsError != null) && m.limitsSupported != null) done.complete();
    }

    m.addListener(look);
    look();
    await done.future.timeout(const Duration(seconds: 12), onTimeout: () {});
    m.removeListener(look);
    for (final release in leases) {
      release();
    }
    return m.sys != null || !m.sysSupported;
  }

  @override
  Future<void> keepListing(String dir, BrowserListing r) => keepFolder(_store, computer, dir, r);

  @override
  Future<void> keepMarks(String root, GitSnapshot git) => keepGit(_store, FilesRoot(computer, root), git);

  @override
  Future<void> keepNames(String root, ProjectTree tree) => keepIndex(_store, FilesRoot(computer, root), tree);
}

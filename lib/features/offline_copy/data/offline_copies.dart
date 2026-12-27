// Keeps projects on this device, the ones the person chose, the same as on
// their computer: the list of files is compared with what is here, and only
// what differs is fetched. One project at a time, a few files together.
//
// Looked at again when the computer comes back, and a little after its files
// changed. What was fetched before a break stays; the rest follows. A big file
// goes on where it stopped, also after the app was closed.
//
// The person chose it with the size in view, so it uses any connection,
// mobile data too (user decision 2026-12-27).

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../downloads/data/download_source.dart';
import '../../files/ui/files_port.dart' show FilesPort, FilesWatch;
import '../../files/ui/files_providers.dart' show FilesRoot, filesPortProvider;
import '../../files/ui/link_files_port.dart' show kSkippedDirs;
import '../../housekeeping/device.dart';
import '../../housekeeping/limits.dart' show mb;
import 'copy_source.dart';
import 'copy_store.dart';

enum CopyPhase {
  /// Its turn has not come, or the computer was not there yet.
  waiting,

  /// The first look at what there is.
  checking,
  syncing,
  synced,

  /// Broken off: [OfflineCopy.left] files differ; goes on by itself.
  behind,

  /// [OfflineCopy.need] bytes do not fit.
  noSpace,
  failed,
}

/// Why a copy cannot go on by itself.
enum CopyProblem { old, notPaired, notAllowed, gone, tooMany, storage, other }

@immutable
class OfflineCopy {
  const OfflineCopy({
    this.phase = CopyPhase.waiting,
    this.synced,
    this.files = 0,
    this.bytes = 0,
    this.done = 0,
    this.total = 0,
    this.doneBytes = 0,
    this.totalBytes = 0,
    this.left = 0,
    this.skipped = 0,
    this.need = 0,
    this.problem,
  });

  final CopyPhase phase;

  /// When it was last the same as on the computer.
  final DateTime? synced;

  /// On this device.
  final int files;
  final int bytes;

  /// Of this round.
  final int done;
  final int total;
  final int doneBytes;
  final int totalBytes;

  final int left;
  final int skipped;
  final int need;
  final CopyProblem? problem;

  double? get progress => totalBytes > 0 ? doneBytes / totalBytes : (total > 0 ? done / total : null);

  OfflineCopy copyWith({CopyPhase? phase, int? done, int? doneBytes, int? left, int? need, CopyProblem? problem}) => OfflineCopy(
    phase: phase ?? this.phase,
    synced: synced,
    files: files,
    bytes: bytes,
    done: done ?? this.done,
    total: total,
    doneBytes: doneBytes ?? this.doneBytes,
    totalBytes: totalBytes,
    left: left ?? this.left,
    skipped: skipped,
    need: need ?? this.need,
    problem: problem,
  );
}

/// What keeping a project would take.
@immutable
class CopyPlan {
  const CopyPlan({required this.files, required this.bytes, this.free});

  final int files;
  final int bytes;

  /// Free on this device; null = not known.
  final int? free;

  bool get fits => free == null || bytes + OfflineCopies.reserve <= free!;
}

class CopyError implements Exception {
  const CopyError(this.problem);
  final CopyProblem problem;
}

/// Android and iOS tell what is free.
final copyDeviceProvider = Provider<HousekeepingDevice>((ref) => const ChannelHousekeepingDevice());

@immutable
class CopyTimes {
  const CopyTimes({
    this.start = const Duration(seconds: 5),
    this.settle = const Duration(seconds: 3),
    this.apart = const Duration(seconds: 15),
    this.pause = const Duration(seconds: 2),
    this.again = const Duration(minutes: 1),
    this.part = 4 * mb,
  });

  /// After the app started: its first screens go first.
  final Duration start;

  /// After a change, for the ones that come with it.
  final Duration settle;

  /// Between two looks at one project, however often it changes.
  final Duration apart;

  /// Between two tries for one file.
  final Duration pause;

  /// After a break with the computer still there.
  final Duration again;

  /// A file from this size on is kept in part, noted after every so many bytes.
  final int part;
}

/// Tests shorten them.
final copyTimesProvider = Provider<CopyTimes>((ref) => const CopyTimes());

final offlineCopiesProvider = NotifierProvider<OfflineCopies, Map<FilesRoot, OfflineCopy>>(OfflineCopies.new);

/// The copy of one project; null = it is not kept.
final offlineCopyProvider = Provider.family<OfflineCopy?, FilesRoot>(
  (ref, project) => ref.watch(offlineCopiesProvider.select((all) => all[project])),
);

class _Job {
  _Job(this.project, this.id);

  final FilesRoot project;
  final int id;
  FilesPort? port;
  FilesWatch? watch;
  final subs = <StreamSubscription<Object?>>[];
  Timer? timer;
  DateTime? looked;
  CopySource? source;
  bool tidied = false;

  /// Something changed since the round under way began.
  bool again = false;
  bool removed = false;

  /// The person does not want it any more; else only the app goes.
  bool dropped = false;
}

class _Stopped implements Exception {
  const _Stopped();
}

class OfflineCopies extends Notifier<Map<FilesRoot, OfflineCopy>> {
  static const atOnce = 4;

  /// Tries for one file that brought nothing, before the round ends.
  static const tries = 3;
  static const stalled = Duration(seconds: 30);

  /// Always left free on the device.
  static const reserve = 200 * mb;
  static const _piece = 256 * 1024;

  final Map<FilesRoot, _Job> _jobs = {};
  final List<_Job> _queue = [];
  _Job? _running;

  CopyStore? get _store => ref.read(copyStoreProvider);
  CopyTimes get _times => ref.read(copyTimesProvider);

  @override
  Map<FilesRoot, OfflineCopy> build() {
    final store = ref.watch(copyStoreProvider);
    ref.onDispose(() {
      for (final j in _jobs.values) {
        _end(j);
      }
      _jobs.clear();
    });
    if (store != null) unawaited(_begin(store));
    return const {};
  }

  Future<void> _begin(CopyStore store) async {
    try {
      final rows = await store.all();
      await store.tidyFolders({for (final r in rows) r.id});
      if (!ref.mounted) return;
      state = {
        ...state,
        for (final r in rows) FilesRoot(r.computer, r.root): _of(r),
      };
      for (final r in rows) {
        final job = _jobs.putIfAbsent(FilesRoot(r.computer, r.root), () => _Job(FilesRoot(r.computer, r.root), r.id));
        job.timer = Timer(_times.start, () => _follow(job));
      }
    } catch (e) {
      debugPrint('offline copies: $e');
    }
  }

  static OfflineCopy _of(CopyRow r) => OfflineCopy(
    phase: r.synced == null ? CopyPhase.waiting : CopyPhase.synced,
    synced: r.synced,
    files: r.files,
    bytes: r.bytes,
    skipped: r.skipped,
  );

  void _set(_Job job, OfflineCopy Function(OfflineCopy) how) {
    if (!ref.mounted || job.removed) return;
    state = {...state, job.project: how(state[job.project] ?? const OfflineCopy())};
  }

  // ---- what the person does ----

  /// How big [project] is. Throws [CopyError].
  Future<CopyPlan> measure(FilesRoot project) async {
    final source = ref.read(copySourceProvider(project.computer))();
    try {
      final list = await source.list(cleanRoot(project.root));
      return CopyPlan(files: list.files.length, bytes: list.bytes, free: await ref.read(copyDeviceProvider).free());
    } catch (e) {
      throw CopyError(_problemOf(e) ?? CopyProblem.other);
    } finally {
      source.close();
    }
  }

  Future<void> keep(FilesRoot project) async {
    final store = _store;
    if (store == null || _jobs.containsKey(project)) return;
    final id = await store.add(project.computer, project.root);
    if (!ref.mounted || _jobs.containsKey(project)) return;
    final job = _jobs[project] = _Job(project, id);
    _set(job, (_) => const OfflineCopy());
    _follow(job);
  }

  /// Stops keeping it and takes the files away.
  Future<void> remove(FilesRoot project) async {
    final job = _jobs.remove(project);
    if (job == null) return;
    job.dropped = true;
    _end(job);
    state = {...state}..remove(project);
    await _store?.remove(job.id);
  }

  /// The computer was removed from this app.
  Future<void> forget(String computer) async {
    for (final p in [..._jobs.keys]) {
      if (p.computer == computer) await remove(p);
    }
  }

  /// Looks again now.
  void syncNow(FilesRoot project) {
    final job = _jobs[project];
    if (job == null) return;
    job.port == null ? _follow(job) : _enqueue(job);
  }

  void _end(_Job job) {
    job.removed = true;
    job.timer?.cancel();
    for (final s in job.subs) {
      unawaited(s.cancel());
    }
    job.watch?.close();
    job.source?.close();
    _queue.remove(job);
  }

  // ---- when to look ----

  void _follow(_Job job) {
    if (job.removed || job.port != null) return;
    job.timer?.cancel();
    final FilesPort port = ref.read(filesPortProvider(job.project.computer));
    job.port = port;
    final FilesWatch watch = port.watch(job.project.root);
    job.watch = watch;
    // An empty list: the computer is back, or anything may have changed.
    job.subs.add(watch.changes.listen((paths) {
      if (paths.isEmpty || paths.any((p) => _counts(job.project.root, p))) _soon(job);
    }));
    var online = port.online;
    job.subs.add(port.statusChanges.listen((_) {
      if (port.online && !online) _soon(job);
      online = port.online;
    }));
    if (port.online) _enqueue(job);
  }

  /// Not in a folder that is left out.
  static bool _counts(String root, String path) =>
      !path.startsWith(root) || !path.substring(root.length).split('/').any(kSkippedDirs.contains);

  void _soon(_Job job, [Duration? after]) {
    if (job.removed) return;
    if (_running == job) {
      job.again = true;
      return;
    }
    var wait = after ?? _times.settle;
    final looked = job.looked;
    if (looked != null) {
      final rest = _times.apart - DateTime.now().difference(looked);
      if (rest > wait) wait = rest;
    }
    // Not put off by every further change.
    if (after == null && (job.timer?.isActive ?? false)) return;
    job.timer?.cancel();
    job.timer = Timer(wait, () => _enqueue(job));
  }

  void _enqueue(_Job job) {
    if (job.removed || _running == job || _queue.contains(job)) return;
    job.timer?.cancel();
    _queue.add(job);
    unawaited(_next());
  }

  Future<void> _next() async {
    if (_running != null || _queue.isEmpty || !ref.mounted) return;
    final job = _running = _queue.removeAt(0);
    job
      ..again = false
      ..looked = DateTime.now();
    Duration? retry;
    try {
      retry = await _round(job);
    } finally {
      _running = null;
    }
    if (!ref.mounted) return;
    if (!job.removed) {
      if (job.again) {
        _soon(job);
      } else if (retry != null) {
        _soon(job, retry);
      }
    }
    unawaited(_next());
  }

  // ---- one round ----

  /// When to try again by itself; null = when something happens.
  Future<Duration?> _round(_Job job) async {
    final store = _store!;
    final source = job.source = ref.read(copySourceProvider(job.project.computer))();
    final root = cleanRoot(job.project.root);
    final online = job.port!;
    void check() {
      if (job.removed || !ref.mounted) throw const _Stopped();
    }

    try {
      _set(job, (s) => s.synced == null && s.files == 0 ? s.copyWith(phase: CopyPhase.checking) : s);
      if (!job.tidied) await store.tidy(job.id);
      job.tidied = true;
      final list = await source.list(root);
      check();
      final have = await store.filesOf(job.id);
      final there = <String>{};
      final get = <CopyFile>[];
      for (final f in list.files) {
        there.add(f.rel);
        final h = have[f.rel];
        if (h == null || h.size != f.size || h.changed != f.changed) get.add(f);
      }
      final gone = [
        for (final rel in have.keys)
          if (!there.contains(rel)) rel,
      ];
      if (gone.isNotEmpty) await store.change(job.id, gone: gone);
      var skipped = list.skipped;
      // Of the version that is there now; others are of no use.
      final parts = {for (final p in await store.partsOf(job.id)) p.rel: p};
      for (final f in get) {
        final p = parts[f.rel];
        if (p != null && p.size == f.size && p.changed == f.changed) parts.remove(f.rel);
      }
      for (final p in parts.values) {
        await store.dropPart(job.id, p.rel);
      }
      if (parts.isNotEmpty) await store.tidy(job.id);
      if (get.isNotEmpty) {
        final bytes = get.fold(0, (n, f) => n + f.size);
        final here = (await store.partsOf(job.id)).fold(0, (n, p) => n + p.done);
        final free = await ref.read(copyDeviceProvider).free();
        check();
        if (free != null && bytes - here + reserve > free) {
          await _count(job, store);
          _set(job, (s) => s.copyWith(phase: CopyPhase.noSpace, need: bytes - here + reserve - free, left: get.length));
          return null;
        }
        final before = state[job.project];
        _set(
          job,
          (_) => OfflineCopy(
            phase: CopyPhase.syncing,
            synced: before?.synced,
            files: before?.files ?? 0,
            bytes: before?.bytes ?? 0,
            total: get.length,
            totalBytes: bytes,
            skipped: before?.skipped ?? 0,
          ),
        );
        skipped += await _fetch(job, store, source, root, get, check);
      }
      check();
      final now = DateTime.now();
      await store.setSynced(job.id, now, skipped: skipped);
      await _count(job, store);
      return null;
    } on _Stopped {
      return null;
    } catch (e) {
      if (job.removed || !ref.mounted) return null;
      final full = e is FileSystemException && (e.osError?.errorCode == 28 || e.osError?.errorCode == 122);
      final problem = _problemOf(e);
      final left = state[job.project];
      final rest = left != null && left.phase == CopyPhase.syncing ? left.total - left.done : (left?.left ?? 0);
      await _count(job, store);
      if (full) {
        final need = left == null ? 0 : left.totalBytes - left.doneBytes;
        _set(job, (s) => s.copyWith(phase: CopyPhase.noSpace, need: need, left: rest));
        return null;
      }
      if (problem != null) {
        _set(job, (s) => s.copyWith(phase: CopyPhase.failed, problem: problem, left: rest));
        return null;
      }
      debugPrint('offline copy: ${e.runtimeType}');
      _set(job, (s) => s.copyWith(phase: rest > 0 ? CopyPhase.behind : (s.synced == null ? CopyPhase.waiting : CopyPhase.synced), left: rest));
      return online.online ? _times.again : null;
    } finally {
      source.close();
      job.source = null;
    }
  }

  /// What is on this device now, from the store.
  Future<void> _count(_Job job, CopyStore store) async {
    for (final r in await store.all()) {
      if (r.id == job.id) _set(job, (_) => _of(r));
    }
  }

  /// Fetches [get], the small ones first; how many the computer would not give.
  Future<int> _fetch(
    _Job job,
    CopyStore store,
    CopySource source,
    String root,
    List<CopyFile> get,
    void Function() check,
  ) async {
    get.sort((a, b) => a.size.compareTo(b.size));
    var next = 0, skipped = 0, done = 0, bytes = 0;
    Object? broken;
    StackTrace? trace;
    final shown = Stopwatch()..start();
    void show([bool now = false]) {
      if (!now && shown.elapsedMilliseconds < 250) return;
      shown.reset();
      _set(job, (s) => s.copyWith(done: done, doneBytes: bytes));
    }

    // Written together: one by one, thousands of small files take much longer.
    var got = <CopyFile>[];
    var writing = Future<void>.value();
    final since = Stopwatch()..start();
    Future<void> put() {
      if (got.isEmpty) return writing;
      final batch = got;
      got = [];
      since.reset();
      return writing = writing.then((_) => store.change(job.id, got: batch));
    }

    Future<void> work() async {
      while (broken == null && next < get.length) {
        final f = get[next++];
        try {
          final kept = await _one(job, store, source, root, f, check, (n) {
            bytes += n;
            show();
          });
          // Else gone since the list was made.
          if (kept != null) {
            got.add(kept);
            if (got.length >= 100 || since.elapsedMilliseconds > 1000) await put();
          }
          done++;
        } on DownloadRefused catch (e) {
          if (_problemOf(e) case final p? when p != CopyProblem.notAllowed && p != CopyProblem.other) {
            broken = e;
            return;
          }
          skipped++;
          done++;
        } catch (e, s) {
          broken ??= e;
          trace ??= s;
          return;
        }
        show();
      }
    }

    await Future.wait([for (var i = 0; i < atOnce; i++) work()]);
    await put();
    show(true);
    check();
    if (broken != null) Error.throwWithStackTrace(broken!, trace ?? StackTrace.current);
    return skipped;
  }

  /// One file, from where it broke off if it did. Null = no longer there.
  Future<CopyFile?> _one(
    _Job job,
    CopyStore store,
    CopySource source,
    String root,
    CopyFile f,
    void Function() check,
    void Function(int bytes) came,
  ) async {
    check();
    final step = _times.part, big = f.size >= step;
    CopyPart? had;
    if (big) {
      for (final p in await store.partsOf(job.id)) {
        if (p.rel == f.rel) had = p;
      }
    }
    final n = had?.file ?? await store.newFile(job.id);
    final file = store.fileOf(job.id, n);
    // Appending leaves what is there.
    final out = await file.open(mode: FileMode.append);
    var got = 0, noted = 0, empty = 0;
    String? tag;
    var whole = false, keep = big;
    Future<void> note() async {
      final version = tag;
      if (version == null) return;
      await out.flush();
      await store.setPart(job.id, CopyPart(rel: f.rel, size: f.size, changed: f.changed, file: n, tag: version, done: got));
      noted = got;
    }

    try {
      if (had != null && await out.length() >= had.done) {
        got = noted = had.done;
        tag = had.tag;
        came(got);
      }
      // What came after the last note may not be whole.
      await out.truncate(got);
      await out.setPosition(got);
      while (true) {
        final before = got;
        Object why = const SocketException('short');
        try {
          final part = await source.open(root == '/' ? '/${f.rel}' : '$root/${f.rel}', from: got, tag: tag);
          check();
          if (part.from != got) {
            came(-got);
            got = noted = 0;
            if (big) await store.dropPart(job.id, f.rel);
            await out.setPosition(0);
            await out.truncate(0);
          }
          tag = part.tag;
          final held = BytesBuilder(copy: false);
          Future<void> put() async {
            if (held.isEmpty) return;
            final b = held.takeBytes();
            await out.writeFrom(b);
            got += b.length;
            came(b.length);
            if (big && got - noted >= step) await note();
          }

          try {
            await for (final piece in part.bytes.timeout(stalled)) {
              held.add(piece);
              if (held.length < _piece) continue;
              await put();
              check();
            }
          } finally {
            await put();
          }
          if (got == part.total) {
            whole = true;
            // It may have been written since the list was made.
            final v = versionOf(tag);
            return CopyFile(rel: f.rel, size: got, changed: v?.changed ?? f.changed, file: n);
          }
        } on DownloadRefused catch (e) {
          if (e.why == DownloadRefusal.gone || e.why == DownloadRefusal.notFile) {
            came(-got);
            keep = false;
            return null;
          }
          rethrow;
        } on FileSystemException {
          keep = false; // no room, most likely
          rethrow;
        } on _Stopped {
          rethrow;
        } catch (e) {
          why = e;
        }
        check();
        empty = got > before ? 0 : empty + 1;
        if (empty >= tries || !job.port!.online) {
          came(-got);
          throw why;
        }
        await Future<void>.delayed(_times.pause);
        check();
      }
    } finally {
      if (!whole && keep && !job.dropped && got > 0) {
        try {
          if (got > noted) await note();
        } catch (_) {} // then from the note before
      } else if (!whole) {
        if (big) await store.dropPart(job.id, f.rel).catchError((Object _) {});
        await file.delete().catchError((Object _) => file);
      }
      await out.close();
    }
  }

  static CopyProblem? _problemOf(Object e) => switch (e) {
    CopyError(:final problem) => problem,
    TooManyFiles() => CopyProblem.tooMany,
    DownloadRefused(:final why) => switch (why) {
      DownloadRefusal.old => CopyProblem.old,
      DownloadRefusal.notPaired => CopyProblem.notPaired,
      DownloadRefusal.notAllowed || DownloadRefusal.unreadable => CopyProblem.notAllowed,
      DownloadRefusal.gone || DownloadRefusal.notFile => CopyProblem.gone,
      DownloadRefusal.failed => CopyProblem.other,
    },
    FileSystemException() => CopyProblem.storage,
    _ => null,
  };
}

/// The two halves of `/file`'s ETag: `"<size>-<changed>"`, in hex.
({int size, int changed})? versionOf(String? tag) {
  final m = tag == null ? null : RegExp(r'^"([0-9a-f]+)-([0-9a-f]{1,16})"$').firstMatch(tag);
  final size = m == null ? null : int.tryParse(m[1]!, radix: 16), changed = m == null ? null : int.tryParse(m[2]!, radix: 16);
  return size == null || changed == null ? null : (size: size, changed: changed);
}

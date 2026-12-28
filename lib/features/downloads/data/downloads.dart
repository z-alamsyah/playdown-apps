// Files copied from a computer to this device, one at a time or a few
// together. Only ever started by the person (a Download button); nothing here
// starts by itself. A download that breaks off goes on where it stopped.
//
// The list lives as long as the app: the files themselves are in the
// device's Download folder.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../../app/di/di.dart';
import '../../files/data/paths.dart' show baseName;
import 'download_source.dart';
import 'file_saver.dart';

enum DownloadPhase {
  /// Others go first.
  queued,
  running,

  /// The computer is out of reach; goes on by itself.
  waiting,
  done,
  failed,
}

@immutable
class Download {
  const Download({
    required this.id,
    required this.computer,
    required this.path,
    this.phase = DownloadPhase.queued,
    this.got = 0,
    this.total,
    this.saved,
    this.error,
    this.hidden = false,
  });

  final int id;
  final String computer;

  /// Full path on the computer.
  final String path;
  final DownloadPhase phase;
  final int got;

  /// Bytes; null until the computer said.
  final int? total;
  final SavedFile? saved;

  /// A [DownloadRefusal], a [SaveError], or null: the connection.
  final Object? error;

  /// Goes on, but not shown.
  final bool hidden;

  String get name => saved?.name ?? baseName(path);
  bool get over => phase == DownloadPhase.done || phase == DownloadPhase.failed;
  double? get progress => total == null ? null : (total == 0 ? 1 : got / total!);

  Download copyWith({DownloadPhase? phase, int? got, int? total, SavedFile? saved, Object? error, bool? hidden}) => Download(
    id: id,
    computer: computer,
    path: path,
    phase: phase ?? this.phase,
    got: got ?? this.got,
    total: total ?? this.total,
    saved: saved ?? this.saved,
    error: error,
    hidden: hidden ?? this.hidden,
  );
}

/// Waits between tries. Tests shorten it.
class DownloadPause extends Held<Duration> {
  const DownloadPause(super.it);
}

class DownloadsCubit extends AppCubit<List<Download>> {
  DownloadsCubit(this.deps) : super(const []) {
    onClose(() {
      for (final s in _sources.values) {
        s.close();
      }
    });
  }

  final Deps deps;

  static const atOnce = 3;

  /// Tries in a row that brought nothing, before giving up.
  static const tries = 6;

  /// Nothing came for this long: the connection is dead.
  static const stalled = Duration(seconds: 30);
  static const _piece = 256 * 1024;

  final Map<int, DownloadSource> _sources = {};
  int _ids = 0;

  Download? _of(int id) {
    if (isClosed) return null;
    for (final d in state) {
      if (d.id == id) return d;
    }
    return null;
  }

  void _set(int id, Download Function(Download) how) {
    if (!isClosed) emit([for (final d in state) d.id == id ? how(d) : d]);
  }

  /// Copies the file [path] of [computer] to this device. One that is on its
  /// way already is shown again, not fetched twice.
  void start(String computer, String path) {
    for (final d in state) {
      if (d.computer == computer && d.path == path && !d.over) return _set(d.id, (d) => d.copyWith(hidden: false));
    }
    // What failed before is tried anew here. Finished ones that have their
    // place already make room; without one (iOS) the person still chooses.
    emit([
      for (final d in state)
        if (d.saved?.place == null && !(d.computer == computer && d.path == path && d.phase == DownloadPhase.failed)) d,
      Download(id: ++_ids, computer: computer, path: path),
    ]);
    _next();
  }

  /// Stops one on its way and takes away what came of it, or takes a finished
  /// one off the list (the file stays).
  void remove(int id) {
    if (isClosed) return;
    emit([
      for (final d in state)
        if (d.id != id) d,
    ]);
    _sources[id]?.close(); // its run ends and tidies up
  }

  /// Goes on out of sight; it shows again when it is over.
  void hide(int id) => _set(id, (d) => d.copyWith(hidden: true));

  void retry(int id) {
    final d = _of(id);
    if (d == null || d.phase != DownloadPhase.failed) return;
    start(d.computer, d.path);
  }

  void _next() {
    if (isClosed) return;
    for (final d in state) {
      if (_sources.length >= atOnce) return;
      if (d.phase != DownloadPhase.queued || _sources.containsKey(d.id)) continue;
      _sources[d.id] = deps.read<DownloadSources>(d.computer).it();
      unawaited(_run(d.id, d.path, _sources[d.id]!));
    }
  }

  Future<void> _run(int id, String path, DownloadSource source) async {
    final saver = deps.read<FileSaver>();
    final pause = deps.read<DownloadPause>().it;
    int? file;
    try {
      var got = 0, empty = 0;
      String? tag;
      while (_of(id) != null) {
        final before = got;
        try {
          final part = await source.open(path, from: got, tag: tag);
          if (_of(id) == null) break;
          if (file != null && part.from != got) {
            // Another version of the file: from the start.
            await saver.discard(file);
            file = null;
          }
          file ??= await saver.create(baseName(path));
          got = part.from;
          tag = part.tag;
          _set(id, (d) => d.copyWith(phase: DownloadPhase.running, got: got, total: part.total));
          final shown = Stopwatch()..start();
          final held = BytesBuilder(copy: false);
          Future<void> put() async {
            if (held.isEmpty) return;
            final bytes = held.takeBytes();
            await saver.write(file!, bytes);
            got += bytes.length;
          }

          try {
            await for (final piece in part.bytes.timeout(stalled)) {
              held.add(piece);
              if (held.length < _piece) continue;
              await put();
              if (_of(id) == null) break;
              if (shown.elapsedMilliseconds < 150) continue;
              shown.reset();
              _set(id, (d) => d.copyWith(got: got));
            }
          } finally {
            // Also what came before the connection broke.
            if (_of(id) != null) await put();
          }
          if (_of(id) == null) break;
          if (got == part.total) {
            final saved = await saver.finish(file);
            file = null;
            _set(id, (d) => d.copyWith(phase: DownloadPhase.done, got: got, saved: saved, hidden: false));
            return;
          }
        } on DownloadRefused {
          rethrow;
        } on SaveError {
          rethrow;
        } catch (e) {
          debugPrint('download: ${e.runtimeType}');
        }
        // Broken off, or not reached.
        empty = got > before ? 0 : empty + 1;
        if (empty >= tries) {
          _set(id, (d) => d.copyWith(phase: DownloadPhase.failed, got: got, hidden: false));
          return;
        }
        _set(id, (d) => d.copyWith(phase: DownloadPhase.waiting, got: got));
        await Future<void>.delayed(pause);
      }
    } on DownloadRefused catch (e) {
      _set(id, (d) => d.copyWith(phase: DownloadPhase.failed, error: e.why, hidden: false));
    } on SaveError catch (e) {
      _set(id, (d) => d.copyWith(phase: DownloadPhase.failed, error: e, hidden: false));
    } finally {
      if (file != null) await saver.discard(file).catchError((Object _) {});
      source.close();
      _sources.remove(id);
      _next();
    }
  }
}

void registerDownloadsDataDownloads(Deps deps) {
  deps.lazy<DownloadsCubit>(DownloadsCubit.new);
  deps.lazy<DownloadPause>((deps) => DownloadPause(const Duration(seconds: 2)));
}

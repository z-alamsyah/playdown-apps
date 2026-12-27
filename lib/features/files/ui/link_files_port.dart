// [FilesPort] straight over a computer's link (`PdLink.rpc` + events), with
// the fallbacks of FEATURE_MAP section 3 ("never require a new desktop"):
//
// - `list_dir` (S-D6, size / mtime / items) else `list_dir_tree` of that
//   folder ("N items" from the children when the answer is not truncated);
// - `git_status` (S-D6) else no marks, and the branch from the window's
//   `workspaces.branch` (S-D2);
// - `fs_watch` per folder; one per device on desktops before S-D7 (the last
//   one sent wins), so watches are re-sent after an unwatch and after every
//   reconnect (`PD/src/remote/core.ts`: "asked again after a reconnect").
//
// Owner: W4-B (file browser).

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../data/link/link.dart' show LinkError, PdLink;
import '../../../data/models.dart' show GitMark;
import 'files_format.dart';
import 'files_port.dart';

/// The part of a computer link the file browser uses (tests fake it).
abstract class BrowserLink {
  bool get online;
  bool get viewOnly;

  /// Fires when [online] / [viewOnly] may have changed.
  Stream<void> get statusChanges;

  /// One event per connect (the computer's `hello`).
  Stream<void> get reconnects;

  /// `fs_change` events: the changed paths.
  Stream<List<String>> get fsChanges;

  /// The open windows' folders and branches (S-D2), newest list.
  List<({String root, String? branch})> get windows;

  /// Runs an allowlisted rpc; throws [LinkError] with the computer's text.
  Future<Object?> rpc(String cmd, Map<String, Object?> args, Duration timeout);
}

/// [BrowserLink] over the app's [PdLink].
class PdBrowserLink implements BrowserLink {
  PdBrowserLink(this.link);

  final PdLink link;

  @override
  bool get online => link.online;
  @override
  bool get viewOnly => link.viewOnly;
  @override
  Stream<void> get statusChanges => link.statusChanges;
  @override
  Stream<void> get reconnects => link.hellos;
  @override
  Stream<List<String>> get fsChanges => link.events('fs_change').map(
    (ev) => [
      for (final p in (ev['paths'] is List ? ev['paths'] as List : const []))
        if (p is String) p,
    ],
  );
  @override
  List<({String root, String? branch})> get windows => [
    for (final w in link.status.workspaces) (root: w.root, branch: w.branch),
  ];
  @override
  Future<Object?> rpc(String cmd, Map<String, Object?> args, Duration timeout) =>
      link.rpc<Object?>(cmd, args, timeout);
}

/// The computer does not know the command (older desktop or companion).
bool isUnsupported(String m) =>
    m.contains('not available remotely') ||
    m.contains('unknown command') ||
    m.contains('unknown variant') ||
    m.contains('not allowed') ||
    m.contains('not available on this device');

/// A link error → [BrowserError] with text to show.
BrowserError filesErrorOf(Object e) {
  if (e is BrowserError) return e;
  final m = e is LinkError ? e.message : '$e';
  if (m.contains('not connected') || m.contains('connection lost') || m.contains('did not answer')) {
    return m.contains('did not answer')
        ? const BrowserError('offline', 'The computer did not answer.')
        : BrowserError.offline;
  }
  if (m.contains('view-only') || m.contains('view only')) return BrowserError('readonly', sentence(m));
  if (isUnsupported(m)) return BrowserError('unsupported', sentence(m));
  return BrowserError('failed', sentence(m));
}

/// Changes lists longer than this are "anything may have changed" (the
/// desktop sends at most 200 paths per burst).
const _manyChanges = 200;

class LinkFilesPort implements FilesPort {
  LinkFilesPort(this.link, {this.listTimeout = const Duration(seconds: 20), this.writeTimeout = const Duration(seconds: 30)});

  final BrowserLink link;
  final Duration listTimeout;
  final Duration writeTimeout;

  /// `list_dir` / `git_status` answered (true), refused as unknown (false),
  /// or not tried yet (null).
  bool? _hasListDir;
  bool? _hasGitStatus;

  // Watches: path → holders, in the order first asked (the newest last, so
  // a desktop with one watch per device keeps the newest).
  final Map<String, List<_Watch>> _watches = {};
  StreamSubscription<void>? _reconnectSub;
  StreamSubscription<List<String>>? _changeSub;

  @override
  bool get online => link.online;
  @override
  bool get viewOnly => link.viewOnly;
  @override
  Stream<void> get statusChanges => link.statusChanges;

  Future<Object?> _rpc(String cmd, Map<String, Object?> args, Duration timeout) async {
    if (!link.online) throw BrowserError.offline;
    try {
      return await link.rpc(cmd, args, timeout);
    } catch (e) {
      throw filesErrorOf(e);
    }
  }

  Future<Object?> _write(String cmd, Map<String, Object?> args, [Duration? timeout]) async {
    if (link.viewOnly) throw BrowserError.readonly;
    return _rpc(cmd, args, timeout ?? writeTimeout);
  }

  // ---------------------------------------------------------------- reads

  @override
  Future<BrowserListing> list(String dir) async {
    if (_hasListDir != false) {
      try {
        final r = await _rpc('list_dir', {'path': dir}, listTimeout);
        _hasListDir = true;
        return BrowserListing(parseListDir(r));
      } on BrowserError catch (e) {
        if (e.code != 'unsupported') rethrow;
        _hasListDir = false;
      }
    }
    final r = await _rpc('list_dir_tree', {'path': dir}, listTimeout);
    return parseListDirTree(r);
  }

  @override
  Future<GitSnapshot?> gitStatus(String root) async {
    if (_hasGitStatus == false || !link.online) return null;
    try {
      final r = await _rpc('git_status', {'root': root}, listTimeout);
      _hasGitStatus = true;
      return parseGitStatus(root, r);
    } on BrowserError catch (e) {
      if (e.code == 'unsupported') _hasGitStatus = false;
      return null;
    }
  }

  @override
  String? branchOf(String root) {
    for (final w in link.windows) {
      if (samePath(w.root, root)) return w.branch;
    }
    return null;
  }

  @override
  Future<bool> isDir(String path) async => (await _rpc('is_dir', {'path': path}, listTimeout)) == true;

  // --------------------------------------------------------------- writes

  @override
  Future<void> createFile(String path) => _write('create_file', {'path': path});

  @override
  Future<void> createDir(String path) => _write('create_dir', {'path': path});

  @override
  Future<void> rename(String from, String to) => _write('rename_path', {'from': from, 'to': to});

  @override
  Future<void> trash(String path) => _write('delete_path', {'path': path});

  @override
  Future<String> importFile(String dir, String name, Uint8List bytes) async {
    final r = await _write(
      'import_file',
      {'dir': dir, 'name': name, 'dataBase64': base64.encode(bytes)},
      const Duration(seconds: 90),
    );
    return r is String && r.isNotEmpty ? r : joinPath(dir, name);
  }

  // -------------------------------------------------------------- watches

  @override
  FilesWatch watch(String path) {
    final key = trimSep(path);
    final w = _Watch(this, key);
    final holders = _watches.putIfAbsent(key, () => []);
    holders.add(w);
    _listen();
    if (holders.length == 1) _sendWatch(key);
    return w;
  }

  void _close(_Watch w) {
    final holders = _watches[w.path];
    if (holders == null || !holders.remove(w)) return;
    if (holders.isNotEmpty) return;
    _watches.remove(w.path);
    if (link.online) {
      unawaited(link.rpc('fs_unwatch', {'path': w.path}, listTimeout).then((_) {
        // A desktop before S-D7 drops this device's only watch on any
        // unwatch: ask again for the folders still held.
        for (final p in _watches.keys) {
          _sendWatch(p);
        }
      }, onError: (Object _) {}));
    }
    if (_watches.isEmpty) {
      unawaited(_reconnectSub?.cancel());
      unawaited(_changeSub?.cancel());
      _reconnectSub = null;
      _changeSub = null;
    }
  }

  void _sendWatch(String path) {
    if (!link.online) return; // sent on the next connect
    unawaited(link.rpc('fs_watch', {'path': path}, listTimeout).then((_) {}, onError: (Object _) {}));
  }

  void _listen() {
    _reconnectSub ??= link.reconnects.listen((_) {
      for (final p in _watches.keys) {
        _sendWatch(p);
      }
      // Anything may have changed while the link was down.
      for (final holders in _watches.values) {
        for (final w in List.of(holders)) {
          w._emit(const []);
        }
      }
    });
    _changeSub ??= link.fsChanges.listen((paths) {
      final all = paths.isEmpty || paths.length >= _manyChanges;
      for (final holders in _watches.values) {
        for (final w in List.of(holders)) {
          if (all) {
            w._emit(const []);
            continue;
          }
          final mine = [
            for (final p in paths)
              if (isUnder(p, w.path)) p,
          ];
          if (mine.isNotEmpty) w._emit(mine);
        }
      }
    });
  }

  /// Stops listening (the port's provider was disposed).
  void dispose() {
    for (final holders in _watches.values) {
      for (final w in List.of(holders)) {
        w._done();
      }
    }
    _watches.clear();
    unawaited(_reconnectSub?.cancel());
    unawaited(_changeSub?.cancel());
    _reconnectSub = null;
    _changeSub = null;
  }
}

class _Watch implements FilesWatch {
  _Watch(this.port, this.path);

  final LinkFilesPort port;
  final String path;
  final _ctl = StreamController<List<String>>.broadcast();
  bool _closed = false;

  @override
  Stream<List<String>> get changes => _ctl.stream;

  void _emit(List<String> paths) {
    if (!_closed) _ctl.add(paths);
  }

  void _done() {
    if (_closed) return;
    _closed = true;
    unawaited(_ctl.close());
  }

  @override
  void close() {
    if (_closed) return;
    port._close(this);
    _done();
  }
}

// ---------------------------------------------------------------- parsers

DateTime? _time(Object? v) {
  if (v is! num) return null;
  // Seconds or milliseconds since 1970 (both seen on desktops).
  return DateTime.fromMillisecondsSinceEpoch(v > 1e11 ? v.toInt() : (v * 1000).toInt());
}

int? _int(Object? v) => v is num ? v.toInt() : null;

/// The build / dependency / VCS folders the desktop's tree, search and Tauri
/// file tree leave out (`SKIP_DIRS`, `PD/src-tauri/src/lib.rs`). `list_dir`
/// returns them on purpose (hidden entries included), so the browser drops
/// them itself for parity (W4-DEV-9). Folders only: a file named `build`
/// stays.
const kSkippedDirs = {'node_modules', '.git', 'target', 'dist', 'build', '.svelte-kit', '.next', '.cache'};

/// Whether the browser leaves [e] out (see [kSkippedDirs]).
bool isSkippedEntry(BrowserEntry e) => e.isDir && kSkippedDirs.contains(e.name);

/// [entries] without the [kSkippedDirs] folders, order kept.
List<BrowserEntry> withoutSkipped(Iterable<BrowserEntry> entries) => [
  for (final e in entries)
    if (!isSkippedEntry(e)) e,
];

bool _skippedRow(Map<Object?, Object?> j) => j['is_dir'] == true && kSkippedDirs.contains(j['name']);

/// A `list_dir` answer (a list, or `{entries: [...]}`), without the
/// [kSkippedDirs] folders.
List<BrowserEntry> parseListDir(Object? r) {
  final rows = r is List ? r : (r is Map && r['entries'] is List ? r['entries'] as List : const []);
  return sortEntries([
    for (final j in rows)
      if (j is Map && j['name'] is String && j['path'] is String && !_skippedRow(j))
        BrowserEntry(
          name: j['name'] as String,
          path: j['path'] as String,
          isDir: j['is_dir'] == true,
          size: j['is_dir'] == true ? null : _int(j['size']),
          modified: _time(j['mtime']),
          items: _int(j['items']),
        ),
  ]);
}

/// A `list_dir_tree` answer: the top level of the folder asked for.
BrowserListing parseListDirTree(Object? r) {
  final nodes = r is Map && r['nodes'] is List ? r['nodes'] as List : (r is List ? r : const []);
  final truncated = r is Map && r['truncated'] == true;
  return BrowserListing(
    sortEntries([
      for (final n in nodes)
        if (n is Map && n['name'] is String && n['path'] is String && !_skippedRow(n))
          BrowserEntry(
            name: n['name'] as String,
            path: n['path'] as String,
            isDir: n['is_dir'] == true,
            items: (!truncated && n['is_dir'] == true && n['children'] is List) ? (n['children'] as List).length : null,
          ),
    ]),
    truncated: truncated,
  );
}

bool _absolute(String p) => p.startsWith('/') || p.startsWith('\\') || RegExp(r'^[A-Za-z]:[/\\]').hasMatch(p);

/// A `git_status` answer → marks by absolute path (relative paths are
/// joined to [root]). The design draws only two marks ("M berubah, U baru",
/// mockup P7c), so a staged new file (`A`) shows as U, like an untracked one
/// (W4-DEV-6: design kept, acceptance text corrected).
GitSnapshot parseGitStatus(String root, Object? r) {
  if (r is! Map) return const GitSnapshot();
  final branch = r['branch'] is String && (r['branch'] as String).isNotEmpty ? r['branch'] as String : null;
  final marks = <String, GitMark>{};
  final files = r['files'] is List ? r['files'] as List : const [];
  for (final f in files) {
    if (f is! Map || f['path'] is! String) continue;
    final path = f['path'] as String;
    final abs = trimSep(_absolute(path) ? path : joinPath(root, path));
    final mark = switch ('${f['mark'] ?? ''}'.trim().toUpperCase()) {
      'M' || 'R' || 'C' || 'T' => GitMark.modified,
      'U' || 'A' || '?' || '??' => GitMark.untracked,
      _ => null, // D: not in the folder any more
    };
    if (mark != null) marks[abs] = mark;
  }
  return GitSnapshot(branch: branch, marks: marks);
}

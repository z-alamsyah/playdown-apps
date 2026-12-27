// A fake computer for the files data: a link that answers the desktop's file
// rpcs from an in-memory folder, with switches for the ops an older desktop
// lacks (S-D6 list_dir / git_status / stat, S-D7 several watches).

import 'dart:async';
import 'dart:convert';

import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/models.dart' show Json;
import 'package:playdown_mobile/features/files/data/files_link.dart';

Future<void> settle([int ms = 0]) => Future<void>.delayed(Duration(milliseconds: ms));

class FakeFs {
  final Map<String, String> files = {};
  final Set<String> dirs = {};
  final Map<String, int> versions = {};
  final Map<String, String> head = {};
  final List<String> trash = [];
  int _v = 0;

  void dir(String p) {
    var at = p;
    while (at.length > 1) {
      dirs.add(at);
      at = at.substring(0, at.lastIndexOf('/')).isEmpty ? '/' : at.substring(0, at.lastIndexOf('/'));
    }
  }

  void file(String p, String text) {
    dir(p.substring(0, p.lastIndexOf('/')));
    files[p] = text;
    versions[p] = ++_v;
  }

  String stamp(String p) => '${versions[p]}-${utf8.encode(files[p]!).length}';

  List<String> childrenOf(String d) {
    final out = <String>{};
    for (final p in [...files.keys, ...dirs]) {
      if (p != d && p.startsWith('$d/') && !p.substring(d.length + 1).contains('/')) out.add(p);
    }
    return out.toList()..sort();
  }

  Json node(String p, int depth) {
    final isDir = dirs.contains(p);
    return {
      'name': p.substring(p.lastIndexOf('/') + 1),
      'path': p,
      'is_dir': isDir,
      if (isDir) 'children': depth > 1 ? [for (final c in childrenOf(p)) node(c, depth - 1)] : <Json>[],
    };
  }
}

class FakeFilesLink implements FilesLink {
  FakeFilesLink({this.fs}) {
    fs ??= FakeFs();
  }

  FakeFs? fs;
  LinkStatus _status = const LinkStatus(state: LinkState.up);
  final _statusCtl = StreamController<LinkStatus>.broadcast();
  final Map<String, Set<void Function(Json)>> _handlers = {};

  /// Every rpc asked, in order.
  final List<(String, Json)> calls = [];

  /// Ops this computer lacks (`not available remotely: <cmd>`).
  final Set<String> missing = {};

  /// Per-op answer overrides (return a value, or throw).
  final Map<String, Object? Function(Json args)> answers = {};

  /// Holds rpcs of these ops until released.
  final Map<String, Completer<void>> gates = {};

  /// S-D7: several watches per device; false = one, replaced (old desktop).
  bool multiWatch = true;
  final List<String> watching = [];
  bool gitRepo = true;
  String branch = 'main';
  int treeDepth = 99;

  List<String> ops(String cmd) => [for (final c in calls) if (c.$1 == cmd) '${c.$2['path'] ?? c.$2['root'] ?? ''}'];
  List<Json> args(String cmd) => [for (final c in calls) if (c.$1 == cmd) c.$2];

  @override
  LinkStatus get status => _status;

  @override
  Stream<LinkStatus> get statusChanges => _statusCtl.stream;

  void setStatus(LinkStatus s) {
    _status = s;
    _statusCtl.add(s);
  }

  void up({bool viewOnly = false, List<Workspace> workspaces = const []}) {
    setStatus(LinkStatus(state: LinkState.up, viewOnly: viewOnly, workspaces: workspaces));
    emit({'ev': 'open'});
  }

  void down() {
    setStatus(const LinkStatus(state: LinkState.down));
    watching.clear(); // the desktop forgets a device's watchers with it
    emit({'ev': 'close'});
  }

  void emit(Json ev) {
    for (final fn in List.of(_handlers[ev['ev']] ?? const <void Function(Json)>{})) {
      fn(ev);
    }
  }

  void change(List<String> paths, {String? root}) => emit({'ev': 'fs_change', 'paths': paths, 'root': ?root});

  @override
  void Function() on(String ev, void Function(Json ev) fn) {
    final set = _handlers.putIfAbsent(ev, () => {});
    set.add(fn);
    return () => set.remove(fn);
  }

  int handlerCount(String ev) => _handlers[ev]?.length ?? 0;

  @override
  Future<Object?> rpc(String cmd, Json args, {Duration timeout = const Duration(seconds: 30)}) async {
    calls.add((cmd, args));
    if (!_status.online) throw const LinkError('not connected to the computer');
    final gate = gates[cmd];
    if (gate != null) await gate.future;
    if (missing.contains(cmd)) throw LinkError('not available remotely: $cmd');
    final o = answers[cmd];
    if (o != null) return o(args);
    final writes = {'fs_write_stamped', 'write_file', 'create_file', 'create_dir', 'rename_path', 'delete_path', 'import_file'};
    if (writes.contains(cmd) && _status.viewOnly) throw const LinkError('this device is view-only');
    return _answer(cmd, args);
  }

  Object? _answer(String cmd, Json a) {
    final fs = this.fs!;
    String p(String k) => a[k] as String;
    switch (cmd) {
      case 'list_dir':
        if (!fs.dirs.contains(p('path'))) throw LinkError('Not a directory: ${p('path')}');
        return [
          for (final c in fs.childrenOf(p('path')))
            {
              'name': c.substring(c.lastIndexOf('/') + 1),
              'path': c,
              'is_dir': fs.dirs.contains(c),
              if (!fs.dirs.contains(c)) 'size': utf8.encode(fs.files[c]!).length,
              'mtime': 1766671260, // seconds
              if (fs.dirs.contains(c)) 'items': fs.childrenOf(c).length,
            },
        ];
      case 'list_dir_tree':
        if (!fs.dirs.contains(p('path'))) throw LinkError('Not a directory: ${p('path')}');
        return {
          'nodes': [for (final c in fs.childrenOf(p('path'))) fs.node(c, treeDepth)],
          'truncated': treeDepth < 99,
        };
      case 'is_dir':
        return fs.dirs.contains(p('path'));
      case 'is_git_repo':
        return gitRepo;
      case 'git_status':
        if (!gitRepo) throw const LinkError('fatal: not a git repository (or any of the parent directories): .git');
        return {
          'branch': branch,
          'files': [
            for (final f in fs.files.keys)
              if (!fs.head.containsKey(f))
                {'path': f.substring(p('root').length + 1), 'mark': 'U'}
              else if (fs.head[f] != fs.files[f])
                {'path': f, 'mark': 'M'},
          ],
        };
      case 'stat':
        final path = p('path');
        if (fs.dirs.contains(path)) return {'size': 0, 'mtime': 1766671260000, 'dir': true, 'text': false};
        final t = fs.files[path];
        if (t == null) throw const LinkError('No such file or directory (os error 2)');
        return {'size': utf8.encode(t).length, 'mtime': 1766671260000, 'dir': false, 'text': !t.contains('\u0000')};
      case 'fs_read_stamped':
        final t = fs.files[p('path')];
        if (t == null) throw const LinkError('No such file or directory (os error 2)');
        if (t.contains('\u0000')) throw const LinkError('stream did not contain valid UTF-8');
        return {'text': t, 'stamp': fs.stamp(p('path'))};
      case 'read_file':
        final t = fs.files[p('path')];
        if (t == null) throw const LinkError('No such file or directory (os error 2)');
        return t;
      case 'fs_write_stamped':
        final path = p('path');
        final expect = a['expect'];
        if (expect is String && fs.files.containsKey(path) && fs.stamp(path) != expect) {
          return {'conflict': fs.stamp(path)};
        }
        fs.file(path, a['contents'] as String);
        return {'stamp': fs.stamp(path)};
      case 'write_file':
        fs.file(p('path'), a['contents'] as String);
        return null;
      case 'create_file':
        if (fs.files.containsKey(p('path'))) throw const LinkError('A file with that name already exists');
        fs.file(p('path'), '');
        return null;
      case 'create_dir':
        if (fs.dirs.contains(p('path'))) throw const LinkError('A folder with that name already exists');
        fs.dir(p('path'));
        return null;
      case 'rename_path':
        final from = p('from'), to = p('to');
        if (fs.files.containsKey(to) || fs.dirs.contains(to)) throw const LinkError('A file or folder with that name already exists');
        if (!fs.files.containsKey(from) && !fs.dirs.contains(from)) throw const LinkError('No such file or directory (os error 2)');
        for (final k in fs.files.keys.toList()) {
          if (k == from || k.startsWith('$from/')) {
            fs.file('$to${k.substring(from.length)}', fs.files.remove(k)!);
          }
        }
        for (final d in fs.dirs.toList()) {
          if (d == from || d.startsWith('$from/')) {
            fs.dirs.remove(d);
            fs.dirs.add('$to${d.substring(from.length)}');
          }
        }
        return null;
      case 'delete_path':
        final path = p('path');
        if (!fs.files.containsKey(path) && !fs.dirs.contains(path)) throw const LinkError('No such file or directory (os error 2)');
        fs.files.removeWhere((k, _) => k == path || k.startsWith('$path/'));
        fs.dirs.removeWhere((k) => k == path || k.startsWith('$path/'));
        fs.trash.add(path);
        return null;
      case 'import_file':
        final dir = p('dir');
        final name = p('name');
        if (name.contains('/') || name == '..') throw LinkError('not a file name: "$name"');
        var dest = '$dir/$name';
        var i = 1;
        while (fs.files.containsKey(dest)) {
          final dot = name.lastIndexOf('.');
          dest = dot > 0 ? '$dir/${name.substring(0, dot)} ($i)${name.substring(dot)}' : '$dir/$name ($i)';
          i++;
        }
        fs.file(dest, utf8.decode(base64Decode(p('dataBase64')), allowMalformed: true));
        return dest;
      case 'search_in_files':
        final q = p('query').toLowerCase();
        return [
          for (final e in fs.files.entries)
            if (e.key.startsWith('${p('root')}/'))
              for (final (i, line) in e.value.split('\n').indexed)
                if (line.toLowerCase().contains(q)) {'path': e.key, 'line': i, 'text': line.trim()},
        ];
      case 'git_head_content':
        final h = fs.head[p('path')];
        if (h == null) throw LinkError("fatal: path '${p('path')}' exists on disk, but not in 'HEAD'");
        return h;
      case 'read_image_data_url':
        return 'data:image/png;base64,${base64Encode([137, 80, 78, 71])}';
      case 'fs_watch':
        final path = p('path');
        if (_status.viewOnly && path.startsWith('/outside')) throw const LinkError('outside the folders open in Playdown');
        if (!multiWatch) watching.clear();
        watching.remove(path);
        watching.add(path);
        return null;
      case 'fs_unwatch':
        if (multiWatch) {
          watching.remove(a['path']);
        } else {
          watching.clear();
        }
        return null;
    }
    throw LinkError('not available remotely: $cmd');
  }
}

/// The fake project used by most tests.
FakeFilesLink project() {
  final link = FakeFilesLink();
  final fs = link.fs!;
  fs.dir('/p/web/src/chats/components');
  fs.file('/p/web/src/chats/list.ts', 'export function listChats() {}\n// chats\n');
  fs.file('/p/web/src/chats/api.ts', 'export const api = 1;\n');
  fs.file('/p/web/src/chats/new.ts', 'new\n');
  fs.file('/p/web/src/chats/components/a.tsx', 'a\n');
  fs.file('/p/web/README.md', '# Web\n');
  fs.head['/p/web/src/chats/list.ts'] = 'export function listChats() {}\n';
  fs.head['/p/web/src/chats/api.ts'] = 'export const api = 1;\n';
  fs.head['/p/web/src/chats/components/a.tsx'] = 'a\n';
  fs.head['/p/web/README.md'] = '# Web\n';
  return link;
}

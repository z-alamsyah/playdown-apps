// Fixtures for the W4-C editor tests: a list.ts like the fake bridge's
// (FB-8) and a fake computer that answers the editor's rpc calls.
// Owner: W4-C (editor).

import 'dart:async';
import 'dart:convert';

import 'package:playdown_mobile/features/editor/data/editor_link.dart';

const root = '/w/web-app';
const listPath = '$root/src/chats/list.ts';

const listTs = '''import { db } from "../db";

// A page of chats the user may read.
export async function listChats(user, page) {
  const rows = await db.chats.find({
    members: user.id,
  });
  return rows.filter((c) => canRead(user, c));
}

// Members only: a private chat is never listed.
export function canRead(user, chat) {
  if (!chat.private) return true;
  return chat.members.includes(user.id);
}

export const exportCompany = async (company) => {
  return [];
};

export function filterPrivate(user, rows) {
  return rows.filter((c) => canRead(user, c));
}

export function searchMessages(q) {
  return db.messages.search(q);
}

class Exporter {
  run() {
    return exportCompany(null);
  }
}''';

/// A fake computer: files with versions, git HEAD texts, pictures, an
/// optional `stat`, and recorded calls. [emit] plays the computer's events.
class FakeEditorLink implements EditorLink {
  FakeEditorLink({this.online = true, this.viewOnly = false, this.hasStat = true});

  @override
  bool online;

  @override
  bool viewOnly;

  bool hasStat;

  final Map<String, String> files = {};
  final Map<String, String> heads = {};
  final Map<String, List<int>> images = {};
  final Map<String, int> _versions = {};
  final List<(String, Map<String, dynamic>)> calls = [];
  final Map<String, Set<void Function(Map<String, dynamic>)>> _handlers = {};

  /// Calls held until [release] (to test ordering).
  Completer<void>? gate;

  String stampOf(String path) => 'v${_versions[path] ?? 0}-${files[path]?.length ?? 0}';

  /// Someone else edits the file on the computer.
  void editOnComputer(String path, String text) {
    files[path] = text;
    _versions[path] = (_versions[path] ?? 0) + 1;
  }

  int count(String cmd) => calls.where((c) => c.$1 == cmd).length;

  @override
  Future<Object?> rpc(String cmd, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 30)}) async {
    calls.add((cmd, args));
    final g = gate;
    if (g != null) await g.future;
    if (!online) throw Exception('not connected to the computer');
    final path = args['path'] as String?;
    switch (cmd) {
      case 'stat':
        if (!hasStat) throw Exception('not available remotely: stat');
        final f = files[path];
        if (f == null) throw Exception('No such file or directory (os error 2)');
        return {'size': f.length, 'mtime': 1, 'dir': false, 'text': !f.contains('\u0000')};
      case 'fs_read_stamped':
        final f = files[path];
        if (f == null) throw Exception('No such file or directory (os error 2)');
        return {'text': f, 'stamp': stampOf(path!)};
      case 'fs_write_stamped':
        if (viewOnly) throw Exception('view-only device');
        final expect = args['expect'];
        if (expect != null && files.containsKey(path) && expect != stampOf(path!)) {
          return {'conflict': stampOf(path)};
        }
        editOnComputer(path!, args['contents'] as String);
        return {'stamp': stampOf(path)};
      case 'git_head_content':
        final h = heads[path];
        if (h == null) throw Exception('fatal: path does not exist in HEAD');
        return h;
      case 'read_image_data_url':
        final b = images[path];
        if (b == null) throw Exception('No such file or directory (os error 2)');
        return 'data:image/png;base64,${base64Encode(b)}';
    }
    throw Exception('not available remotely: $cmd');
  }

  @override
  void Function() on(String ev, void Function(Map<String, dynamic> ev) fn) {
    final set = _handlers.putIfAbsent(ev, () => {});
    set.add(fn);
    return () => set.remove(fn);
  }

  void emit(String ev, Map<String, dynamic> data) {
    for (final h in List.of(_handlers[ev] ?? const <void Function(Map<String, dynamic>)>{})) {
      h({'ev': ev, ...data});
    }
  }
}

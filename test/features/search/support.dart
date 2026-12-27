// Fakes for the W4-D search tests: a manual timer and the fake project
// (FB-8 style: `src/list.ts` with symbols, JSON, Markdown, nested folders).

import 'dart:async';

import 'package:playdown_mobile/features/search/search.dart';

const fakeRoot = '/home/me/proj';

/// The fake project: absolute path → text.
Map<String, String> fakeProject() => {
  '$fakeRoot/README.md': '# Proj\n\nRun the build with `pnpm build`.\n',
  '$fakeRoot/package.json': '{\n  "name": "proj",\n  "scripts": { "build": "tsc" }\n}\n',
  '$fakeRoot/src/list.ts':
      'import { db } from "./db";\n\nexport function listChats() {\n  return db.all();\n}\n\nexport function canRead(p: string) {\n  return !p.startsWith("..");\n}\n',
  '$fakeRoot/src/db.ts': 'export const db = { all: () => [] };\n',
  '$fakeRoot/lib/sessions.dart': 'class Sessions {}\n',
  '$fakeRoot/docs/notes/build.md': 'Build notes\nBUILD twice\n',
};

/// A timer the test fires by hand.
class ManualTimer implements Timer {
  ManualTimer(this.after, this.fn);

  final Duration after;
  final void Function() fn;
  bool _active = true;

  void fire() {
    if (!_active) return;
    _active = false;
    fn();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

class ManualTimers {
  final all = <ManualTimer>[];

  Timer call(Duration after, void Function() fn) {
    final t = ManualTimer(after, fn);
    all.add(t);
    return t;
  }

  /// Fires every active timer.
  void fireAll() {
    for (final t in List.of(all)) {
      t.fire();
    }
  }

  int get active => all.where((t) => t.isActive).length;
}

/// A search source whose answers the test completes by hand.
class GatedSearchSource extends SearchSource {
  final pending = <String, Completer<List<SearchHit>>>{};
  final queries = <String>[];

  @override
  Future<FileIndex> files(String computer, String root) async => FileIndex(root: root, files: const []);

  @override
  Future<List<SearchHit>> searchInFiles(String computer, String root, String query) {
    queries.add(query);
    final c = Completer<List<SearchHit>>();
    pending[query] = c;
    return c.future;
  }

  void answer(String query, List<SearchHit> hits) => pending.remove(query)!.complete(hits);
  void fail(String query, Object e) => pending.remove(query)!.completeError(e);
}

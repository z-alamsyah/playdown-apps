// What this app used, on disk: one text file per day in `usage/`, a line per
// reading, only ever added to. Files older than a week are deleted whole.
//
//   end (ms) , length (ms) , on screen 0/1 , CPU (ms) , memory (KB) , received , sent
//
// With the app on screen all day long a day is about 130 KB.

import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

/// Used between two readings; [mem] is as it was at [end].
@immutable
class UsageRow {
  const UsageRow({
    required this.end,
    required this.length,
    required this.front,
    required this.cpu,
    required this.mem,
    this.rx,
    this.tx,
  });

  /// Milliseconds since 1970.
  final int end;
  final int length;
  final bool front;

  /// Milliseconds of work, all cores together.
  final int cpu;

  /// Bytes; 0 = not known.
  final int mem;

  /// Bytes; null where the system does not count them per app (iOS).
  final int? rx, tx;

  int get start => end - length;

  String get line => '$end,$length,${front ? 1 : 0},$cpu,${mem ~/ 1024},${rx ?? ''},${tx ?? ''}\n';

  /// Null for a line that was not written to its end.
  static UsageRow? parse(String line) {
    final p = line.split(',');
    if (p.length != 7) return null;
    final n = [for (final s in p) int.tryParse(s)];
    if (n.take(5).contains(null) || n[1]! <= 0) return null;
    return UsageRow(end: n[0]!, length: n[1]!, front: n[2] == 1, cpu: n[3]!, mem: n[4]! * 1024, rx: n[5], tx: n[6]);
  }
}

class UsageLog {
  const UsageLog(this.dir);

  final Directory dir;

  static const folder = 'usage';
  static const keep = Duration(days: 7);

  static String dayOf(DateTime t) =>
      '${t.year}-${'${t.month}'.padLeft(2, '0')}-${'${t.day}'.padLeft(2, '0')}';

  Future<void> add(List<UsageRow> rows) async {
    if (rows.isEmpty) return;
    await dir.create(recursive: true);
    final days = <String, StringBuffer>{};
    for (final r in rows) {
      (days[dayOf(DateTime.fromMillisecondsSinceEpoch(r.end))] ??= StringBuffer()).write(r.line);
    }
    for (final e in days.entries) {
      await File('${dir.path}/${e.key}.csv').writeAsString('${e.value}', mode: FileMode.append);
    }
  }

  Future<void> prune(DateTime now) async {
    if (!await dir.exists()) return;
    final oldest = '${dayOf(now.subtract(keep))}.csv';
    await for (final f in dir.list()) {
      if (f is File && f.path.split(Platform.pathSeparator).last.compareTo(oldest) < 0) await f.delete();
    }
  }

  /// Every reading that ended after [from], read away from the UI.
  Future<List<UsageRow>> since(DateTime from) {
    final path = dir.path;
    return Isolate.run(() => readSync(path, from));
  }

  @visibleForTesting
  static List<UsageRow> readSync(String path, DateTime from) {
    final dir = Directory(path);
    if (!dir.existsSync()) return const [];
    final first = '${dayOf(from)}.csv', ms = from.millisecondsSinceEpoch;
    final files = [
      for (final f in dir.listSync())
        if (f is File && f.path.split(Platform.pathSeparator).last.compareTo(first) >= 0) f,
    ]..sort((a, b) => a.path.compareTo(b.path));
    final out = <UsageRow>[];
    for (final f in files) {
      for (final l in f.readAsLinesSync()) {
        final r = UsageRow.parse(l);
        if (r != null && r.end > ms) out.add(r);
      }
    }
    return out;
  }
}

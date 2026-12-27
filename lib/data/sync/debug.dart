// Debug builds only: one log line per chat sync step, for measuring on a
// device (`adb logcat -s flutter | grep PDSYNC`). Release builds print
// nothing. Never logs tokens, addresses with tokens, or message text.

import 'package:flutter/foundation.dart';

final Map<String, DateTime> _marks = {};

/// Prints `PDSYNC <epoch ms> <msg>` in a debug build.
void syncLog(String Function() msg) {
  if (kDebugMode) debugPrint('PDSYNC ${DateTime.now().millisecondsSinceEpoch} ${msg()}');
}

/// Remembers when [name] happened (debug builds only).
void syncMark(String name) {
  if (kDebugMode) _marks[name] = DateTime.now();
}

/// Milliseconds since [syncMark] of [name], or -1.
int syncSince(String name) {
  final t = _marks[name];
  return t == null ? -1 : DateTime.now().difference(t).inMilliseconds;
}

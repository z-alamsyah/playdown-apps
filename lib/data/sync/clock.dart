// Time for the link and the chat engine, injectable so tests can move it by
// hand instead of waiting.

import 'dart:async';

class SyncClock {
  const SyncClock();

  DateTime now() => DateTime.now();

  Timer timer(Duration d, void Function() fn) => Timer(d, fn);

  Timer periodic(Duration d, void Function() fn) => Timer.periodic(d, (_) => fn());
}

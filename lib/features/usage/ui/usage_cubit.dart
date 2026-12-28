import 'dart:async';
import 'dart:io';

import '../../../app/di/di.dart';
import '../../../data/link/link.dart' show LinkHub;
import '../data/usage_log.dart';
import '../data/usage_recorder.dart';
import '../data/usage_view.dart';

class UsageState {
  const UsageState({this.range = UsageRange.hour, this.view});

  final UsageRange range;

  /// Null until the first one is read. While another range is read the one
  /// before stays.
  final UsageView? view;
}

/// What the Resource usage page shows; read again with each new reading.
class UsageCubit extends AppCubit<UsageState> {
  UsageCubit(this._recorder) : super(const UsageState()) {
    _recorder.addListener(_load);
    onClose(() => _recorder.removeListener(_load));
    unawaited(_recorder.read());
    unawaited(_load());
  }

  final UsageRecorder _recorder;
  int _asked = 0;

  void pick(UsageRange range) {
    if (range == state.range) return;
    emit(UsageState(range: range, view: state.view));
    unawaited(_load());
  }

  Future<void> _load() async {
    final mine = ++_asked;
    final range = state.range, now = _recorder.clock.now();
    final steps = await _recorder.since(UsageView.from(range, now));
    if (isClosed || mine != _asked) return;
    emit(UsageState(range: range, view: UsageView.of(range, steps, now)));
  }
}

/// The app's recorder; not registered in mock mode and tests.
void registerUsage(Deps deps, Directory support) {
  deps.lazy<UsageRecorder>((deps) {
    final hub = deps.read<LinkHub>();
    final r = UsageRecorder(UsageLog(Directory('${support.path}/${UsageLog.folder}')));
    hub.onAwake = r.awake;
    deps.onClose(() {
      hub.onAwake = null;
      r.stop();
    });
    return r;
  });
  deps.lazy<UsageCubit>((deps) => UsageCubit(deps.read()), temporary: true);
}

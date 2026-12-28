import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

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
class UsageCubit extends Cubit<UsageState> {
  UsageCubit(this._recorder) : super(const UsageState()) {
    _recorder.addListener(_load);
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

  @override
  Future<void> close() {
    _recorder.removeListener(_load);
    return super.close();
  }
}

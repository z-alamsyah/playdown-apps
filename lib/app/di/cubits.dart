// The cubits of the app.
//
//   AppCubit       a Cubit that can follow streams and other cubits
//   ComputedCubit  a state that follows from other cubits
//   LoadCubit      a state that is loaded, from the computer or a file
//
// A computed or loading cubit names what it depends on by watching it:
//
//   class NeedsYouCountCubit extends ComputedCubit<int> {
//     NeedsYouCountCubit(Deps deps)
//       : super(deps, (deps) => deps.watch<SessionsSnapshotCubit>().state.needsYou);
//   }
//
// It works its state out again when one of them has another state, once for
// any number of changes in between, and not at all while nobody looks.

import 'dart:async';

import 'package:flutter/foundation.dart' show protected;
import 'package:flutter_bloc/flutter_bloc.dart' show BlocBase, Cubit;

import 'deps.dart';

abstract class AppCubit<S> extends Cubit<S> {
  AppCubit(super.initialState);

  final List<void Function()> _undo = [];
  final Set<_Watch> _watches = {};

  /// Runs [undo] when the cubit closes.
  @protected
  void onClose(void Function() undo) => _undo.add(undo);

  /// Listens to [stream] until the cubit closes.
  @protected
  void follow<T>(Stream<T> stream, void Function(T value) onValue) {
    final sub = stream.listen((v) => isClosed ? null : onValue(v));
    onClose(() => unawaited(sub.cancel()));
  }

  @override
  void emit(S state) {
    final was = super.state;
    super.emit(state);
    if (!identical(was, super.state)) _tell();
  }

  void _emitQuietly(S state) => super.emit(state);

  /// The state is, or may be, another one. The stream brings it to
  /// BlocBuilders and listeners a moment later, as in every Cubit; who
  /// watches is told now, so that nobody reads a state worked out from an
  /// old one.
  void _tell() {
    for (final w in _watches.toList()) {
      w.told();
    }
  }

  @override
  Future<void> close() {
    for (final u in _undo) {
      u();
    }
    _undo.clear();
    return super.close();
  }
}

/// A state worked out from other cubits (top of this file).
abstract class ComputedCubit<S> extends AppCubit<S> {
  ComputedCubit(Deps deps, S Function(Watching deps) compute) : this._(Watching(deps), deps.stubbed<S>() ?? compute);

  ComputedCubit._(this._deps, this._compute) : super(_deps.run(_compute)) {
    _deps._told = _sourceChanged;
    onClose(_deps.close);
  }

  final Watching _deps;
  final S Function(Watching deps) _compute;
  bool _old = false, _streamed = false;

  /// Never older than what it follows from.
  @override
  S get state {
    _renew();
    return super.state;
  }

  @override
  Stream<S> get stream {
    _streamed = true;
    return super.stream;
  }

  void _sourceChanged() {
    if (_old || isClosed) return;
    _old = true;
    _tell();
    if (_streamed) scheduleMicrotask(_renew);
  }

  void _renew() {
    if (!_old || isClosed) return;
    _old = false;
    try {
      // Who watches was told when the source changed.
      if (_deps.changed()) _emitQuietly(_deps.run(_compute));
    } catch (_) {
      _old = true;
      rethrow;
    }
  }
}

/// What a [LoadCubit] has: the value, the error, or neither yet. The last
/// value stays while it is loaded again, and when that fails.
class Load<T> {
  const Load({this.value, this.hasValue = false, this.error, this.isLoading = false});

  const Load.loading() : this(isLoading: true);
  const Load.data(T value) : this(value: value, hasValue: true);
  const Load.failed(Object error) : this(error: error);

  final T? value;
  final bool hasValue;
  final Object? error;
  final bool isLoading;

  bool get hasError => error != null;
}

/// Loads its state when it is made, when something it watched before the
/// first `await` has another state, and on [reload].
abstract class LoadCubit<T> extends AppCubit<Load<T>> {
  /// With [again] a failed load is tried again by itself, ten times, 0.2 s to
  /// 6.4 s apart.
  LoadCubit(Deps deps, FutureOr<T> Function(Watching deps) load, {bool again = false})
    : this._(Watching(deps), deps.stubbed<Object?>(), load, again);

  LoadCubit._(this._deps, Object? Function(Watching deps)? stub, this._load, this._again)
    : _stub = stub,
      super(const Load.loading()) {
    _deps._told = () => scheduleMicrotask(() => !isClosed && _deps.changed() ? _start() : null);
    onClose(() {
      _deps.close();
      _timer?.cancel();
    });
    _start();
  }

  final Watching _deps;
  final Object? Function(Watching deps)? _stub;
  final FutureOr<T> Function(Watching deps) _load;
  final bool _again;
  int _asked = 0, _tries = 0;
  Timer? _timer;
  Completer<T> _done = Completer();

  /// The value, once it is loaded.
  Future<T> get future => _done.future;

  /// Loads again; what is shown stays until then.
  Future<T> reload() {
    _tries = 0;
    _start();
    return future;
  }

  void _start() {
    _timer?.cancel();
    final mine = ++_asked;
    if (_done.isCompleted) _done = Completer();
    _done.future.ignore();
    final FutureOr<T> got;
    try {
      final stub = _stub;
      if (stub != null) {
        final it = _deps.run(stub);
        if (it is Load<T>) return _put(it);
        got = it is Future ? it.then((v) => v as T) : it as T;
      } else {
        got = _deps.run(_load);
      }
    } catch (e, s) {
      return _failed(e, s);
    }
    if (got is! Future<T>) return _loaded(got);
    if (!state.isLoading) emit(Load(value: state.value, hasValue: state.hasValue, error: state.error, isLoading: true));
    got.then(
      (v) {
        if (mine == _asked) _loaded(v);
      },
      onError: (Object e, StackTrace s) {
        if (mine == _asked) _failed(e, s);
      },
    );
  }

  /// The value is known otherwise.
  @protected
  void _put(Load<T> load) {
    if (load.hasValue && !_done.isCompleted) _done.complete(load.value as T);
    if (!isClosed) emit(load);
  }

  /// The value is [v] now, whatever is being loaded.
  @protected
  void found(T v) {
    _asked++;
    if (_done.isCompleted) _done = Completer();
    _put(Load.data(v));
  }

  void _loaded(T v) {
    _tries = 0;
    _put(Load.data(v));
  }

  void _failed(Object e, StackTrace s) {
    if (!_done.isCompleted) _done.completeError(e, s);
    if (isClosed) return;
    final more = _again && _tries < 10 && e is! Error;
    emit(Load(value: state.value, hasValue: state.hasValue, error: e, isLoading: more));
    if (more) _timer = Timer(Duration(milliseconds: (200 << _tries++).clamp(200, 6400)), _start);
  }
}

/// Takes cubits and services from [Deps], and notes which ones were looked at
/// and what they had, for whoever has to know when that is out of date: a
/// computed cubit, a widget, a listener.
class Watching {
  Watching(this._deps, [this._told]);

  final Deps _deps;

  /// Something watched may have another state; [changed] says whether it has.
  void Function()? _told;
  Map<Object, _Watch> _now = {}, _before = {};
  int _selects = 0;
  bool _closed = false;

  bool get isClosed => _closed;

  /// The one of [key], or the app's; not noted.
  T read<T extends Object>([Object? key]) => _deps.read<T>(key);

  /// The same, and its state is noted.
  T watch<T extends Object>([Object? key]) => _note<T>((T, key), key, (it) => it is BlocBase ? it.state : null);

  /// Only what [of] takes from it is noted.
  R select<T extends Object, R>(R Function(T it) of, [Object? key]) {
    final id = (T, key, _selects++);
    _note<T>(id, key, (it) => of(it as T));
    return _now[id]!.had as R;
  }

  T _note<T extends Object>(Object id, Object? key, Object? Function(Object it) of) {
    final w = _now[id] ??= _before.remove(id) ?? _Watch(_deps.lease<T>(key), this);
    w.of = of;
    w.had = of(w.it);
    return w.it as T;
  }

  /// Whether something watched has another state than when it was looked at.
  bool changed() {
    for (final w in _now.values) {
      final now = w.of(w.it), had = w.had;
      if (!identical(now, had) && now != had) return true;
    }
    return false;
  }

  /// Runs [look]; what it watches replaces what was watched before.
  R run<R>(R Function(Watching deps) look) {
    begin();
    try {
      return look(this);
    } finally {
      end();
    }
  }

  void begin() {
    _before.addAll(_now);
    _now = {};
    _selects = 0;
  }

  void end() {
    final gone = _before;
    _before = {};
    for (final w in gone.values) {
      w.release();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    begin();
    end();
  }
}

class _Watch {
  _Watch(this.lease, this.by) {
    final it = lease.it;
    if (it is AppCubit) it._watches.add(this);
  }

  final Lease<Object> lease;
  final Watching by;
  late Object? Function(Object it) of;
  Object? had;

  Object get it => lease.it;

  void told() => by._told?.call();

  void release() {
    final it = lease.it;
    if (it is AppCubit) it._watches.remove(this);
    lease.release();
  }
}

// Cubits over streams and over other cubits.

import 'dart:async';

import 'package:flutter/foundation.dart' show protected;
import 'package:flutter_bloc/flutter_bloc.dart';

/// Subscriptions that end with the cubit.
mixin Follows<S> on Cubit<S> {
  final List<StreamSubscription<Object?>> _subs = [];

  @protected
  void follow<T>(Stream<T> stream, void Function(T value) onValue) =>
      _subs.add(stream.listen((v) => isClosed ? null : onValue(v)));

  @override
  Future<void> close() async {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    return super.close();
  }
}

/// A value worked out from [sources]; emitted when it is another one (`==`).
class ViewCubit<S> extends Cubit<S> with Follows<S> {
  ViewCubit(this._compute, List<BlocBase<Object?>> sources) : super(_compute()) {
    for (final s in sources) {
      follow(s.stream, (_) => emit(_compute()));
    }
  }

  final S Function() _compute;
}

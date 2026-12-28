// What the app is made of: services (links, stores, platform channels) and
// the cubits over them, one container for the whole app.
//
//   deps.lazy<LinkHub>((d) => LinkHub(), dispose: (h) => h.dispose());
//   deps.keyed<LinkStatusCubit, String>((d, id) => LinkStatusCubit(d<LinkHub>().link(id)));
//
//   deps<LinkHub>()                    one for the app, made when first asked
//   deps.of<LinkStatusCubit>('office') one per key, kept with the app
//   deps.lease<ChatCubit>(chat)        one per key, closed after its last user
//
// A cubit takes what it needs in its constructor and follows other cubits by
// their streams; nothing is tracked behind its back. Cubits are closed with
// the container without a `dispose`. Tests register a fake after the app's
// own ([Deps.value] / a second registration wins while nothing was made).

import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

typedef Make<T> = T Function(Deps d);
typedef MakeKeyed<T, K> = T Function(Deps d, K key);

class Deps {
  final Map<Type, _Recipe> _recipes = {};
  final Map<(Type, Object?), _Made> _made = {};

  /// In the order they were made; closed in reverse, users before what they use.
  final List<(Type, Object?)> _order = [];
  final List<(Type, Object?)> _making = [];
  bool _closed = false;

  void lazy<T extends Object>(Make<T> make, {FutureOr<void> Function(T it)? dispose}) =>
      _register<T>((_) => make(this), dispose, keyed: false);

  void keyed<T extends Object, K extends Object>(MakeKeyed<T, K> make, {FutureOr<void> Function(T it)? dispose}) =>
      _register<T>((k) => make(this, k! as K), dispose, keyed: true);

  /// [it] as it is; whoever made it closes it.
  void value<T extends Object>(T it) => _register<T>((_) => it, (_) {}, keyed: false);

  void _register<T extends Object>(
    T Function(Object? key) make,
    FutureOr<void> Function(T it)? dispose, {
    required bool keyed,
  }) {
    if (_made.keys.any((k) => k.$1 == T)) throw StateError('$T is in use already: register it before the first use');
    _recipes[T] = _Recipe(make, dispose == null ? null : (it) => dispose(it as T), keyed);
  }

  bool has<T extends Object>() => _recipes.containsKey(T);

  T call<T extends Object>() => _get<T>(null).it as T;

  /// The one of [key], kept until the container closes.
  T of<T extends Object>(Object key) => (_get<T>(key)..kept = true).it as T;

  /// The one of [key] for as long as somebody holds a lease on it.
  Lease<T> lease<T extends Object>(Object key) {
    final m = _get<T>(key)..leases += 1;
    return Lease<T>._(m.it as T, () {
      m.leases -= 1;
      if (m.leases == 0 && !m.kept && !_closed) {
        _made.remove((T, key));
        _order.remove((T, key));
        unawaited(_drop(m));
      }
    });
  }

  _Made _get<T extends Object>(Object? key) {
    if (_closed) throw StateError('$T was asked for after the container closed');
    final id = (T, key);
    final there = _made[id];
    if (there != null) return there;
    final recipe = _recipes[T];
    if (recipe == null) throw StateError('$T is not registered');
    if (recipe.keyed != (key != null)) {
      throw StateError(recipe.keyed ? '$T is one per key: use of / lease' : '$T has no key');
    }
    if (_making.contains(id)) throw StateError('$T needs itself: ${[..._making, id].map((e) => e.$1).join(' → ')}');
    _making.add(id);
    try {
      final made = _made[id] = _Made(recipe.make(key), recipe);
      _order.add(id);
      return made;
    } finally {
      _making.removeLast();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final id in _order.reversed.toList()) {
      await _drop(_made.remove(id)!);
    }
    _order.clear();
  }

  static Future<void> _drop(_Made m) async {
    final dispose = m.recipe.dispose;
    if (dispose != null) return await dispose(m.it);
    final it = m.it;
    if (it is Closable) await it.close();
  }
}

/// A hold on a shared cubit or service; [release] once, when done with it.
class Lease<T extends Object> {
  Lease._(this.it, this._release);

  final T it;
  void Function()? _release;

  void release() {
    _release?.call();
    _release = null;
  }
}

class _Recipe {
  _Recipe(this.make, this.dispose, this.keyed);

  final Object Function(Object? key) make;
  final FutureOr<void> Function(Object it)? dispose;
  final bool keyed;
}

class _Made {
  _Made(this.it, this.recipe);

  final Object it;
  final _Recipe recipe;
  int leases = 0;
  bool kept = false;
}

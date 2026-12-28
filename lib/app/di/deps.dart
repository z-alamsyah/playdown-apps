// What the app is made of: services (links, stores, platform channels) and
// the cubits over them, one container for the whole app. Everything is found
// by its type, and by a key where there is one per computer, chat, …
//
//   deps.lazy<LinkHub>((deps) => LinkHub());                 one for the app
//   deps.keyed<PdLink, String>((deps, id) => …);             one per key
//   deps.keyed<ChatViewCubit, ChatRef>(…, temporary: true);  closed after its last user
//
//   deps.read<LinkHub>()          made when first asked
//   deps.read<PdLink>('office')
//
// A maker says what is to be undone with [Deps.onClose]; cubits are closed by
// themselves. State is never kept here: it is in cubits, and what follows
// from it in a [ComputedCubit] or a [LoadCubit] (cubits.dart).
//
// main.dart and the tests change what is registered with a list of [Setup]s:
//
//   appDeps([put<PrefsStore>(prefs), put(SessionsLive(true)), stub<NeedsYouCountCubit>(3)])

import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart' show BlocBase;

import 'cubits.dart';

/// Changes what a container is made of, before anything is made.
typedef Setup = void Function(Deps deps);

/// [it] is the app's [T]; whoever made it closes it.
Setup put<T extends Object>(T it) => (deps) => deps._register<T>((_) => it, own: false);

/// The app's [T] is made this way.
Setup make<T extends Object>(T Function(Deps deps) how) => (deps) => deps.lazy<T>(how);

/// The [T] of a key is made this way.
Setup makeKeyed<T extends Object, K extends Object>(T Function(Deps deps, K key) how) =>
    (deps) => deps.keyed<T, K>(how);

/// The computed or loading cubit [C] (of every key) has [state], for good.
Setup stub<C extends Object>(Object? state) => stubWith<C>((_, _) => state);

/// The computed or loading cubit [C] works its state out this way instead.
Setup stubWith<C extends Object>(Object? Function(Watching deps, Object? key) how) =>
    (deps) => deps._stubs[C] = how;

/// A plain value or function as a service: types like `bool` or
/// `DateTime Function()` say nothing about what they are for, its class does.
abstract class Held<T> {
  const Held(this.it);

  final T it;
}

class Deps {
  final Map<Type, _Recipe> _recipes = {};
  final Map<Type, Object? Function(Watching deps, Object? key)> _stubs = {};
  final Map<(Type, Object?), _Made> _made = {};

  /// Being made now, the innermost last.
  final List<(Type, Object?, List<void Function()>)> _making = [];
  bool _closed = false;

  bool get isClosed => _closed;

  void lazy<T extends Object>(T Function(Deps deps) how, {bool? temporary}) =>
      _register<T>((_) => how(this), keyed: false, temporary: temporary);

  void keyed<T extends Object, K extends Object>(T Function(Deps deps, K key) how, {bool? temporary}) =>
      _register<T>((k) => how(this, k! as K), keyed: true, temporary: temporary);

  void _register<T extends Object>(T Function(Object? key) how, {bool? keyed, bool? temporary, bool own = true}) {
    if (_made.keys.any((k) => k.$1 == T)) throw StateError('$T is in use already: register it before the first use');
    final before = _recipes[T];
    _recipes[T] = _Recipe(how, keyed: keyed, temporary: temporary ?? before?.temporary ?? false, own: own);
  }

  bool has<T extends Object>() => _recipes.containsKey(T);

  /// The app's [T], or the one of [key].
  T read<T extends Object>([Object? key]) {
    final m = _get<T>(key);
    _drop((T, key), m);
    return m.it as T;
  }

  /// The same, kept at least until the lease is released.
  Lease<T> lease<T extends Object>([Object? key]) {
    final m = _get<T>(key)..leases += 1;
    return Lease<T>._(m.it as T, () {
      m.leases -= 1;
      _drop((T, key), m);
    });
  }

  /// Runs [undo] when what is being made now is let go of.
  void onClose(void Function() undo) {
    if (_making.isEmpty) throw StateError('onClose is for makers, while they make');
    _making.last.$3.add(undo);
  }

  /// Lets go of the [T] of [key]; the next one who asks gets a new one.
  void forget<T extends Object>([Object? key]) => _made.remove((T, key))?.close();

  /// Calls [tell] when what [of] takes from the [T] is another value. With
  /// [now] also right away. Until [Watching.close].
  Watching listen<T extends Object, R>(
    R Function(T it) of,
    void Function(R? was, R now) tell, {
    Object? key,
    bool now = false,
  }) {
    late final Watching w;
    late R last;
    var waiting = false;
    w = Watching(this, () {
      if (waiting) return;
      waiting = true;
      scheduleMicrotask(() {
        waiting = false;
        if (w.isClosed || _closed || !w.changed()) return;
        final was = last;
        last = w.run((deps) => deps.select<T, R>(of, key));
        tell(was, last);
      });
    });
    last = w.run((deps) => deps.select<T, R>(of, key));
    if (now) tell(null, last);
    return w;
  }

  _Made _get<T extends Object>(Object? key) {
    if (_closed) throw StateError('$T was asked for after the container closed');
    final id = (T, key);
    final there = _made[id];
    if (there != null) return there;
    final recipe = _recipes[T];
    if (recipe == null) throw StateError('$T is not registered');
    if (recipe.keyed != null && recipe.keyed != (key != null)) {
      throw StateError(recipe.keyed! ? '$T is one per key' : '$T has no key');
    }
    if (_making.any((m) => m.$1 == T && m.$2 == key)) {
      throw StateError('$T needs itself: ${[for (final m in _making) m.$1, T].join(' → ')}');
    }
    final undo = <void Function()>[];
    _making.add((T, key, undo));
    try {
      return _made[id] = _Made(recipe.how(key), recipe, undo);
    } catch (_) {
      for (final u in undo) {
        u();
      }
      rethrow;
    } finally {
      _making.removeLast();
    }
  }

  /// A temporary one nobody uses goes, unless somebody takes it right after.
  void _drop((Type, Object?) id, _Made m) {
    if (!m.recipe.temporary || m.leases > 0 || m.leaving || _closed) return;
    m.leaving = true;
    scheduleMicrotask(() {
      m.leaving = false;
      if (m.leases > 0 || _closed || !identical(_made[id], m)) return;
      _made.remove(id);
      m.close();
    });
  }

  /// What a test put in place of the state of the cubit being made.
  S Function(Watching deps)? stubbed<S>() {
    if (_making.isEmpty) return null;
    final (type, key, _) = _making.last;
    final how = _stubs[type];
    return how == null ? null : (deps) => how(deps, key) as S;
  }

  /// Closes everything, users before what they use. All of it stops at once;
  /// the future ends when files and sockets are closed too.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final ends = [for (final m in _made.values.toList().reversed) m.close()];
    _made.clear();
    await Future.wait(ends);
  }
}

/// A hold on a shared cubit or service; [release] once, when done with it.
class Lease<T extends Object> {
  Lease._(this.it, this._release);

  final T it;
  void Function()? _release;

  void release() {
    final r = _release;
    _release = null;
    r?.call();
  }
}

class _Recipe {
  _Recipe(this.how, {required this.keyed, required this.temporary, required this.own});

  final Object Function(Object? key) how;

  /// Null: the same one for every key ([put]).
  final bool? keyed;
  final bool temporary;

  /// Not made by somebody else, who closes it.
  final bool own;
}

class _Made {
  _Made(this.it, this.recipe, this.undo);

  final Object it;
  final _Recipe recipe;
  final List<void Function()> undo;
  int leases = 0;
  bool leaving = false;

  Future<void> close() async {
    final it = this.it;
    final end = recipe.own && it is BlocBase ? it.close() : null;
    for (final u in undo) {
      u();
    }
    await end;
  }
}

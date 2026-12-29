// The container in the widget tree, with the three calls of flutter_bloc and
// a key where there is one per computer, chat, …
//
//   context.read<LinkHub>()                      in callbacks and initState
//   context.watch<SavedListCubit>().state        in build: again with every state
//   context.watch<ComputerLinkStatusCubit>(id)   the one of [id]
//   context.select((SavedListCubit c) => c.state.length)   only when that changes
//
// A temporary cubit lives as long as a widget watches it. BlocBuilder and
// BlocListener work as usual: `BlocBuilder(bloc: context.read<X>(id), …)`.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'cubits.dart';
import 'deps.dart';

class DepsScope extends InheritedWidget {
  const DepsScope({super.key, required this.deps, required super.child});

  final Deps deps;

  @override
  bool updateShouldNotify(DepsScope old) => !identical(old.deps, deps);

  @override
  InheritedElement createElement() => _ScopeElement(this);
}

extension DepsOf on BuildContext {
  Deps get deps {
    final scope = getInheritedWidgetOfExactType<DepsScope>();
    if (scope == null) throw StateError('no DepsScope above this widget');
    return scope.deps;
  }

  /// The one of [key], or the app's.
  T read<T extends Object>([Object? key]) => deps.read<T>(key);

  /// The [T] of the app; null where it has none (mock mode, most tests).
  T? maybeRead<T extends Object>() {
    final d = getInheritedWidgetOfExactType<DepsScope>()?.deps;
    return d != null && d.has<T>() ? d.read<T>() : null;
  }

  /// The same as [read]; the widget builds again with each of its states.
  T watch<T extends Object>([Object? key]) => _watching.watch<T>(key);

  /// What [of] takes from it; the widget builds again when that is another.
  R select<T extends Object, R>(R Function(T it) of, [Object? key]) => _watching.select<T, R>(of, key);

  Watching get _watching {
    final scope = getElementForInheritedWidgetOfExactType<DepsScope>() as _ScopeElement?;
    if (scope == null) throw StateError('no DepsScope above this widget');
    dependOnInheritedElement(scope);
    return scope._of(this as Element);
  }
}

/// Knows what each widget watches.
class _ScopeElement extends InheritedElement {
  _ScopeElement(super.widget);

  final Map<Element, _Watcher> _watchers = {};
  final Set<_Watcher> _told = {};

  Deps get _deps => (widget as DepsScope).deps;

  Watching _of(Element e) => (_watchers[e] ??= _Watcher(this, e)).building();

  /// Looks once for any number of changes, before the next frame. As few
  /// widgets as possible build again: only where something is different.
  void _tell(_Watcher w) {
    _told.add(w);
    if (_told.length > 1) return;
    scheduleMicrotask(_look);
    // Also when nobody else has asked for a frame.
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _look() {
    final told = _told.toList();
    _told.clear();
    for (final w in told) {
      w.look();
    }
  }

  void _forget(Element e) => _watchers.remove(e)?.close();

  @override
  void removeDependent(Element dependent) {
    super.removeDependent(dependent);
    _forget(dependent);
  }

  @override
  void update(DepsScope newWidget) {
    if (!identical(newWidget.deps, _deps)) _watchers.keys.toList().forEach(_forget);
    super.update(newWidget);
  }

  @override
  void unmount() {
    _watchers.keys.toList().forEach(_forget);
    super.unmount();
  }
}

class _Watcher {
  _Watcher(this.scope, this.element) {
    seen = Watching(scope._deps, () => scope._tell(this));
  }

  final _ScopeElement scope;
  final Element element;
  late final Watching seen;
  bool _building = false;
  Widget? _built;
  ValueListenable<TickerModeData>? _asleep;

  Watching building() {
    // A list built from `context` during layout adds to what the build saw;
    // a build is one the element asked for, or its parent with a new widget.
    if (!_building && (element.dirty || !identical(element.widget, _built))) {
      _building = true;
      _built = element.widget;
      seen.begin();
      scheduleMicrotask(() {
        _building = false;
        if (!seen.isClosed) seen.end();
      });
    }
    return seen;
  }

  void look() {
    if (seen.isClosed || _asleep != null || element.dirty) return;
    // Under another screen: again when it is on top.
    final shown = TickerMode.getValuesNotifier(element);
    if (!shown.value.enabled) {
      _asleep = shown..addListener(_awake);
      return;
    }
    if (seen.changed()) element.markNeedsBuild();
  }

  void _awake() {
    if (!(_asleep?.value.enabled ?? true)) return;
    _asleep?.removeListener(_awake);
    _asleep = null;
    if (!seen.isClosed) scope._tell(this);
  }

  void close() {
    _asleep?.removeListener(_awake);
    _asleep = null;
    seen.close();
  }
}

/// Listeners of a screen that end with it.
mixin Listens<W extends StatefulWidget> on State<W> {
  final List<Watching> _listening = [];

  /// Calls [tell] when what [of] takes from the [T] is another value; with
  /// [now] also right away.
  Watching listen<T extends Object, R>(
    R Function(T it) of,
    void Function(R? was, R now) tell, {
    Object? key,
    bool now = false,
  }) {
    final w = context.deps.listen<T, R>(of, (was, v) => mounted ? tell(was, v) : null, key: key, now: now);
    _listening.add(w);
    return w;
  }

  @override
  void dispose() {
    for (final w in _listening) {
      w.close();
    }
    super.dispose();
  }
}

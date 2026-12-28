// The container in the widget tree.
//
//   context.deps<LinkHub>()                    in callbacks and initState
//   BlocBuilder(bloc: context.deps.of<X>(id))  a cubit kept with the app
//   LeaseBuilder<ChatCubit>(id: chat, …)       a cubit that lives with its screens

import 'package:flutter/widgets.dart';

import 'deps.dart';

class DepsScope extends InheritedWidget {
  const DepsScope({super.key, required this.deps, required super.child});

  final Deps deps;

  @override
  bool updateShouldNotify(DepsScope old) => !identical(old.deps, deps);
}

extension DepsOf on BuildContext {
  Deps get deps {
    final scope = getInheritedWidgetOfExactType<DepsScope>();
    if (scope == null) throw StateError('no DepsScope above this widget');
    return scope.deps;
  }
}

extension MaybeDep on BuildContext {
  /// The [T] of the app; null where it has none (mock mode, most tests).
  T? maybeDep<T extends Object>() {
    final d = getInheritedWidgetOfExactType<DepsScope>()?.deps;
    return d != null && d.has<T>() ? d<T>() : null;
  }
}

/// Holds the [T] of [id] while it is on screen.
class LeaseBuilder<T extends Object> extends StatefulWidget {
  const LeaseBuilder({super.key, required this.id, required this.builder});

  final Object id;
  final Widget Function(BuildContext context, T it) builder;

  @override
  State<LeaseBuilder<T>> createState() => _LeaseBuilderState<T>();
}

class _LeaseBuilderState<T extends Object> extends State<LeaseBuilder<T>> {
  late Lease<T> _lease = context.deps.lease<T>(widget.id);

  @override
  void initState() {
    super.initState();
    _lease;
  }

  @override
  void didUpdateWidget(LeaseBuilder<T> old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    final before = _lease;
    _lease = context.deps.lease<T>(widget.id);
    before.release();
  }

  @override
  void dispose() {
    _lease.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _lease.it);
}

// What changed in a turn or in `meta`, as steps on top of the version held
// here (companion proto 10, playdown-remote `shape.rs`): each
// `[path, step, value]`, done in order.
//
// 0 put `value` at `path` (one past the end of a list adds it)
// 1 add `value` to the end of the text there
// 2 shorten the list there to `value` entries
// 3 remove the key
// 4 drop the first `value` entries of the list there

/// [old] with [steps] done, or null when they do not fit it. [old] stays as it
/// is, and what no step touches is the same object in both: a row that did not
/// change is not built again.
Map<String, dynamic>? applySteps(Map<String, dynamic> old, Object? steps) {
  if (steps is! List) return null;
  final own = Set<Object>.identity();
  Object mine(Object? o) {
    if (o == null || (o is! Map && o is! List)) throw const FormatException('steps');
    if (own.contains(o)) return o;
    final Object c = o is Map ? Map<String, dynamic>.from(o) : List<dynamic>.of(o as List);
    own.add(c);
    return c;
  }

  Object? get(Object at, Object? key) => at is List ? at[key as int] : (at as Map)[key];
  void put(Object at, Object? key, Object? v) {
    if (at is List) {
      key == at.length ? at.add(v) : at[key as int] = v;
    } else {
      (at as Map<String, dynamic>)[key as String] = v;
    }
  }

  try {
    final root = mine(old);
    for (final s in steps) {
      final [List path, int step, Object? value] = s as List;
      var at = root;
      for (final key in path.take(path.length - 1)) {
        final next = mine(get(at, key));
        put(at, key, next);
        at = next;
      }
      final key = path.last;
      switch (step) {
        case 0:
          put(at, key, value);
        case 1:
          put(at, key, '${get(at, key) as String}${value as String}');
        case 2:
          put(at, key, (get(at, key) as List).sublist(0, value as int));
        case 3:
          (at as Map).remove(key);
        case 4:
          put(at, key, (get(at, key) as List).sublist(value as int));
        default:
          return null;
      }
    }
    return root as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}

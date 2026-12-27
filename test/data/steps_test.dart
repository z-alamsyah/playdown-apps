import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/sync/steps.dart';

// The same cases as playdown-remote `shape.rs`, with the steps it makes.
void main() {
  test('every step', () {
    final cases = <(Map<String, dynamic>, List<Object?>, Map<String, dynamic>)>[
      ({'a': 1}, [[['a'], 3, null], [['b'], 0, [1]]], {'b': [1]}),
      ({'x': 'hé'}, [[['x'], 1, 'llo 🙂']], {'x': 'héllo 🙂'}),
      ({'r': [1, 2, 3]}, [[['r'], 2, 1]], {'r': [1]}),
      ({'r': <Object>[]}, [[['r', 0], 0, 'a'], [['r', 1], 0, {'b': 1}]], {'r': ['a', {'b': 1}]}),
      ({'k': [1, 2, 3]}, [[['k'], 4, 2], [['k', 1], 0, 4]], {'k': [3, 4]}),
      ({'r': [{'a': 'x', 's': 'run'}]}, [[['r', 0, 'a'], 1, 'y'], [['r', 0, 's'], 0, 'ok']], {'r': [{'a': 'xy', 's': 'ok'}]}),
    ];
    for (final (old, steps, to) in cases) {
      final before = '$old';
      expect(applySteps(old, steps), to);
      expect('$old', before, reason: 'the old one stays');
    }
  });

  test('steps that do not fit give null', () {
    for (final steps in <Object?>[
      null,
      'x',
      [[['no', 1], 0, 1]],
      [[['a'], 1, 'text on a number']],
      [[['r', 9], 0, 1]],
      [[['r'], 2, 9]],
      [[['a'], 7, 1]],
      [['a']],
      [[[], 0, 1]],
    ]) {
      expect(applySteps({'a': 1, 'r': [1]}, steps), isNull, reason: '$steps');
    }
  });
}

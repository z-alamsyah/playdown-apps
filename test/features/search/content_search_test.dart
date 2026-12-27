// W4-D search in files controller: 200 ms debounce, stale answers dropped,
// previous results kept while searching, errors, 500 cap, retry, empty query.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/search/search.dart';

import 'support.dart';

void main() {
  late ManualTimers timers;
  late GatedSearchSource src;
  late ContentSearchController c;

  setUp(() {
    timers = ManualTimers();
    src = GatedSearchSource();
    c = ContentSearchController(source: src, computer: 'm', root: '/r', timer: timers.call);
  });

  tearDown(() => c.dispose());

  const hitA = SearchHit(path: '/r/a.ts', line: 0, text: 'build');

  test('debounces: one search 200 ms after the last keystroke', () async {
    c.setQuery('b');
    c.setQuery('bu');
    c.setQuery('bui ');
    expect(timers.all.length, 3);
    expect(timers.all.first.after, const Duration(milliseconds: 200));
    expect(timers.active, 1);
    expect(c.state.searching, isTrue);
    expect(src.queries, isEmpty);
    timers.fireAll();
    expect(src.queries, ['bui']);
    src.answer('bui', [hitA]);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.searching, isFalse);
    expect(c.state.hits, [hitA]);
    expect(c.state.resultsFor, 'bui');
  });

  test('a late answer for an older query is dropped', () async {
    c.setQuery('old');
    timers.fireAll();
    c.setQuery('new');
    timers.fireAll();
    src.answer('new', [hitA]);
    await Future<void>.delayed(Duration.zero);
    src.answer('old', const [SearchHit(path: '/r/z', line: 1, text: 'old')]);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.resultsFor, 'new');
    expect(c.state.hits, [hitA]);
  });

  test('previous results stay while the next search runs', () async {
    c.setQuery('bu');
    timers.fireAll();
    src.answer('bu', [hitA]);
    await Future<void>.delayed(Duration.zero);
    c.setQuery('bui');
    expect(c.state.searching, isTrue);
    expect(c.state.hits, [hitA]);
    expect(c.state.resultsFor, 'bu');
    expect(c.state.query, 'bui');
  });

  test('empty query clears and drops what is in flight', () async {
    c.setQuery('x');
    timers.fireAll();
    c.setQuery('  ');
    expect(c.state.searching, isFalse);
    expect(c.state.hits, isEmpty);
    src.answer('x', [hitA]);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.hits, isEmpty);
    expect(c.state.query, '');
  });

  test('same text again does not search again', () async {
    c.setQuery('x');
    timers.fireAll();
    src.answer('x', [hitA]);
    await Future<void>.delayed(Duration.zero);
    c.setQuery('x ');
    expect(timers.active, 0);
    expect(src.queries, ['x']);
  });

  test('error, then retry', () async {
    c.setQuery('x');
    timers.fireAll();
    src.fail('x', const SearchFailure('outside the folders open in Playdown'));
    await Future<void>.delayed(Duration.zero);
    expect(c.state.error, 'outside the folders open in Playdown');
    expect(c.state.searching, isFalse);
    c.retry();
    expect(c.state.error, isNull);
    expect(c.state.searching, isTrue);
    expect(src.queries, ['x', 'x']);
    src.answer('x', [hitA]);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.hits, [hitA]);
  });

  test('empty and capped flags', () async {
    c.setQuery('none');
    timers.fireAll();
    src.answer('none', const []);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.empty, isTrue);
    c.setQuery('many');
    timers.fireAll();
    src.answer('many', [for (var i = 0; i < 500; i++) SearchHit(path: '/r/a', line: i, text: 'many')]);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.capped, isTrue);
    expect(c.state.groups('/r').single.hits.length, 500);
  });

  test('no notify after dispose', () async {
    final c2 = ContentSearchController(source: src, computer: 'm', root: '/r', timer: timers.call);
    var n = 0;
    c2.addListener(() => n++);
    c2.setQuery('x');
    expect(n, 1);
    timers.fireAll();
    c2.dispose();
    src.answer('x', [hitA]);
    await Future<void>.delayed(Duration.zero);
    expect(n, 1);
  });
}

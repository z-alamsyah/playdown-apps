import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _flag = PrefKeys.flag('t.flag', fallback: true);
final _count = PrefKeys.integer('t.count');
final _size = PrefKeys.number('t.size', fallback: 13);
final _name = PrefKeys.text('t.name', fallback: 'x');
final _maybe = PrefKeys.optionalText('t.maybe');
final _list = PrefKeys.texts('t.list');
final _obj = PrefKeys.json('t.obj');

void main() {
  group('MemoryPrefsStore', () {
    test('unset keys read their fallback', () {
      final s = MemoryPrefsStore();
      expect(s.get(_flag), isTrue);
      expect(s.get(_count), 0);
      expect(s.get(_size), 13.0);
      expect(s.get(_name), 'x');
      expect(s.get(_maybe), isNull);
      expect(s.get(_list), isEmpty);
      expect(s.get(_obj), isEmpty);
      expect(s.has(_flag), isFalse);
    });

    test('set, get, remove', () async {
      final s = MemoryPrefsStore();
      await s.set(_flag, false);
      await s.set(_count, 3);
      await s.set(_size, 15.5);
      await s.set(_list, ['a', 'b']);
      await s.set(_obj, {'k': 1});
      expect(s.get(_flag), isFalse);
      expect(s.get(_count), 3);
      expect(s.get(_size), 15.5);
      expect(s.get(_list), ['a', 'b']);
      expect(s.get(_obj), {'k': 1});
      expect(s.names, containsAll(['t.flag', 't.count', 't.size', 't.list', 't.obj']));
      await s.remove(_flag);
      expect(s.get(_flag), isTrue);
      expect(s.has(_flag), isFalse);
    });

    test('a value of the wrong type reads as the fallback', () {
      final s = MemoryPrefsStore({'t.count': 'nope', 't.list': 5});
      expect(s.get(_count), 0);
      expect(s.get(_list), isEmpty);
    });

    test('watch yields now and after each change of that key only', () async {
      final s = MemoryPrefsStore();
      final seen = <int>[];
      final sub = s.watch(_count).listen(seen.add);
      await Future<void>.delayed(Duration.zero);
      await s.set(_count, 1);
      await s.set(_name, 'other');
      await s.set(_count, 2);
      await s.remove(_count);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(seen, [0, 1, 2, 0]);
    });

    test('custom keys and equality by name', () async {
      final mode = PrefKey<Duration>.custom('t.mode', Duration.zero, (j) => j is int ? Duration(seconds: j) : null);
      final s = MemoryPrefsStore();
      await s.set(mode, 5); // stored as JSON; decoded on read
      expect(s.get(mode), const Duration(seconds: 5));
      expect(PrefKeys.flag('a'), PrefKeys.flag('a'));
      expect(PrefKeys.flag('a').hashCode, PrefKeys.flag('a').hashCode);
    });

    test('closed store rejects writes', () async {
      final s = MemoryPrefsStore();
      await s.close();
      expect(() => s.set(_count, 1), throwsStateError);
    });
  });

  group('SqflitePrefsStore', () {
    late Directory dir;
    setUp(() {
      sqfliteFfiInit();
      dir = Directory.systemTemp.createTempSync('pd_prefs_');
    });
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<SqflitePrefsStore> open() =>
        SqflitePrefsStore.open(factory: databaseFactoryFfiNoIsolate, path: '${dir.path}/prefs.db');

    test('values survive a reopen; removed keys stay removed', () async {
      var s = await open();
      await s.set(_flag, false);
      await s.set(_list, ['x', 'y']);
      await s.set(_obj, {'a': true, 'n': 2});
      await s.set(_name, 'one');
      await s.set(_name, 'two'); // last write wins
      await s.set(_count, 4);
      await s.remove(_count);
      await s.close();

      s = await open();
      expect(s.get(_flag), isFalse);
      expect(s.get(_list), ['x', 'y']);
      expect(s.get(_obj), {'a': true, 'n': 2});
      expect(s.get(_name), 'two');
      expect(s.has(_count), isFalse);
      await s.close();
    });

    test('writes reach the file in order without awaiting each', () async {
      var s = await open();
      for (var i = 0; i < 20; i++) {
        s.set(_count, i);
      }
      await s.flush();
      await s.close();
      s = await open();
      expect(s.get(_count), 19);
      await s.close();
    });
  });

  group('providers', () {
    testWidgets('watchPref rebuilds a widget when its key changes', (t) async {
      final store = MemoryPrefsStore();
      var builds = 0;
      await t.pumpWidget(ProviderScope(
        overrides: [prefsStoreProvider.overrideWithValue(store)],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Consumer(builder: (context, ref, _) {
            builds++;
            return Text('${ref.watchPref(_count)}');
          }),
        ),
      ));
      expect(find.text('0'), findsOneWidget);
      await store.set(_count, 7);
      await t.pump();
      expect(find.text('7'), findsOneWidget);
      final before = builds;
      await store.set(_name, 'unrelated');
      await t.pump();
      expect(builds, before);
    });

    test('default provider is an in-memory store per container', () async {
      final a = ProviderContainer();
      final b = ProviderContainer();
      await a.read(prefsStoreProvider).set(_count, 1);
      expect(a.read(prefsStoreProvider).get(_count), 1);
      expect(b.read(prefsStoreProvider).get(_count), 0);
      a.dispose();
      b.dispose();
    });
  });
}

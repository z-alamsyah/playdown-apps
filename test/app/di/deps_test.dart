import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/di.dart';

class _Count extends AppCubit<int> {
  _Count([super.n = 0]);
  void add() => emit(state + 1);
}

class _Other extends _Count {}

var _computed = 0;

class _Sum extends ComputedCubit<int> {
  _Sum(Deps deps)
    : super(deps, (deps) {
        _computed++;
        return deps.watch<_Count>().state + deps.watch<_Other>().state;
      });
}

class _Even extends ComputedCubit<bool> {
  _Even(Deps deps) : super(deps, (deps) => deps.watch<_Sum>().state.isEven);
}

class _OfKey extends ComputedCubit<String> {
  _OfKey(Deps deps, String key) : super(deps, (deps) => '$key${deps.watch<_Keyed>(key).state}');
}

class _Keyed extends AppCubit<int> {
  _Keyed(this.key) : super(key.length);
  final String key;
  void add() => emit(state + 1);
}

typedef _Answer = FutureOr<String> Function(int n);

class _Ask extends Held<_Answer> {
  const _Ask(super.it);
}

class _Loaded extends LoadCubit<String> {
  _Loaded(Deps deps, {super.again})
    : super(deps, (deps) async {
        final n = deps.watch<_Count>().state;
        return deps.read<_Ask>().it(n);
      });
}

class _A {
  _A(this.b);
  final _B b;
}

class _B {}

Deps _app([List<Setup> setups = const []]) {
  final d = Deps()
    ..lazy<_Count>((_) => _Count())
    ..lazy<_Other>((_) => _Other())
    ..lazy<_Sum>(_Sum.new)
    ..lazy<_Even>(_Even.new)
    ..lazy<_Ask>((_) => _Ask((n) => 'v$n'))
    ..lazy<_Loaded>(_Loaded.new)
    ..keyed<_Keyed, String>((_, k) => _Keyed(k), temporary: true)
    ..keyed<_OfKey, String>(_OfKey.new, temporary: true);
  for (final s in setups) {
    s(d);
  }
  return d;
}

Widget _text(Object? v) => Text('$v', textDirection: TextDirection.ltr);

void main() {
  setUp(() => _computed = 0);

  group('container', () {
    test('one for the app, made when first asked, closed users first', () async {
      final log = <String>[];
      final d = Deps()
        ..lazy<_B>((deps) {
          deps.onClose(() => log.add('b'));
          return _B();
        })
        ..lazy<_A>((deps) {
          deps.onClose(() => log.add('a'));
          return _A(deps.read());
        });
      expect(d.read<_A>().b, same(d.read<_B>()));
      await d.close();
      expect(log, ['a', 'b']);
      expect(() => d.read<_A>(), throwsStateError);
    });

    test('everything stops at once, before the files are closed', () {
      final d = _app();
      final c = d.read<_Count>(), s = d.read<_Sum>();
      unawaited(d.close());
      expect([c.isClosed, s.isClosed], [true, true]);
    });

    test('a later registration wins until the first use', () {
      final fake = _B();
      final d = Deps()..lazy<_B>((_) => _B());
      put<_B>(fake)(d);
      expect(d.read<_B>(), same(fake));
      expect(() => d.lazy<_B>((_) => _B()), throwsStateError);
    });

    test('what was put in is closed by whoever made it', () async {
      final c = _Count();
      final d = _app([put<_Count>(c)])..read<_Count>();
      await d.close();
      expect(c.isClosed, isFalse);
    });

    test('what is missing, keyed wrongly or needs itself is said', () {
      final d = Deps()
        ..keyed<_Keyed, String>((_, k) => _Keyed(k))
        ..lazy<_A>((d) => _A(d.read()))
        ..lazy<_B>((d) => d.read<_A>().b);
      expect(() => d.read<Deps>(), throwsStateError);
      expect(() => d.read<_Keyed>(), throwsStateError);
      expect(() => d.read<_A>('x'), throwsStateError);
      expect(() => d.read<_A>(), throwsA(isA<StateError>().having((e) => e.message, 'message', contains('_A → _B → _A'))));
    });

    test('a temporary one is shared and closed after its last user', () async {
      final d = _app();
      final one = d.lease<_Keyed>('abc'), two = d.lease<_Keyed>('abc');
      expect(one.it, same(two.it));
      one
        ..release()
        ..release();
      await pumpEventQueue();
      expect(two.it.isClosed, isFalse);
      two.release();
      // Handed over within the same moment: kept.
      final three = d.lease<_Keyed>('abc');
      await pumpEventQueue();
      expect(three.it, same(two.it));
      three.release();
      await pumpEventQueue();
      expect(two.it.isClosed, isTrue);
      expect(d.read<_Keyed>('abc'), isNot(same(two.it)));
    });
  });

  group('computed', () {
    test('is never older than its sources, and worked out once', () async {
      final d = _app();
      final even = d.read<_Even>();
      expect((even.state, _computed), (true, 1));
      d.read<_Count>().add();
      expect((even.state, _computed), (false, 2));
      d.read<_Count>().add();
      d.read<_Other>()
        ..add()
        ..add();
      expect((even.state, _computed), (true, 3));
      expect((even.state, _computed), (true, 3));
    });

    test('its stream brings only other values, and nobody looking costs nothing', () async {
      final d = _app();
      final seen = <bool>[];
      final even = d.read<_Even>();
      d.read<_Count>().add();
      await pumpEventQueue();
      expect(_computed, 1);
      even.stream.listen(seen.add);
      even.state;
      d.read<_Count>()
        ..add()
        ..add();
      await pumpEventQueue();
      expect(seen, [false]);
      d.read<_Count>().add();
      await pumpEventQueue();
      expect(seen, [false, true]);
    });

    test('keeps the temporary ones it watches', () async {
      final d = _app();
      final l = d.lease<_OfKey>('ab');
      expect(l.it.state, 'ab2');
      final k = d.read<_Keyed>('ab')..add();
      await pumpEventQueue();
      expect(l.it.state, 'ab3');
      l.release();
      await pumpEventQueue();
      expect(k.isClosed, isTrue);
    });

    test('a test says what it has', () {
      final d = _app([stub<_Sum>(7), stubWith<_OfKey>((_, k) => 'is $k')]);
      expect(d.read<_Even>().state, isFalse);
      expect(d.read<_OfKey>('x').state, 'is x');
    });

    test('listen tells was and now, once per moment', () async {
      final d = _app();
      final log = <String>[];
      final w = d.listen((_Sum s) => s.state, (was, now) => log.add('$was→$now'), now: true);
      d.read<_Count>()
        ..add()
        ..add();
      await pumpEventQueue();
      w.close();
      d.read<_Count>().add();
      await pumpEventQueue();
      expect(log, ['null→0', '0→2']);
    });
  });

  group('loading', () {
    test('loads, again when a source changed, and keeps the value until then', () async {
      final d = _app();
      final l = d.read<_Loaded>();
      expect((l.state.isLoading, l.state.hasValue), (true, false));
      expect(await l.future, 'v0');
      final seen = <(bool, String?)>[];
      l.stream.listen((s) => seen.add((s.isLoading, s.value)));
      d.read<_Count>().add();
      await pumpEventQueue();
      expect(seen, [(true, 'v0'), (false, 'v1')]);
    });

    test('an old answer does not replace a newer one', () async {
      final asks = [Completer<String>(), Completer<String>()];
      final d = _app([put(_Ask((n) => asks[n].future))]);
      final l = d.read<_Loaded>();
      await pumpEventQueue();
      d.read<_Count>().add();
      await pumpEventQueue();
      asks[1].complete('new');
      await pumpEventQueue();
      asks[0].complete('old');
      await pumpEventQueue();
      expect(l.state.value, 'new');
    });

    testWidgets('a failed one says so; tried again by itself where asked', (t) async {
      var n = 0;
      Setup ask() => put(_Ask((_) => n++ < 2 ? throw const FormatException('no') : 'ok'));
      final plain = _app([ask()]).read<_Loaded>();
      await t.pump(const Duration(seconds: 1));
      expect((plain.state.hasError, plain.state.isLoading, n), (true, false, 1));
      unawaited(plain.reload());
      await t.pump(const Duration(seconds: 1));
      expect(n, 2);

      n = 0;
      final d = _app([ask(), make<_Loaded>((deps) => _Loaded(deps, again: true))]);
      final again = d.read<_Loaded>();
      await t.pump();
      expect((again.state.hasError, again.state.isLoading), (true, true));
      await t.pump(const Duration(milliseconds: 200));
      await t.pump(const Duration(milliseconds: 400));
      expect((again.state.value, again.state.hasError), ('ok', false));
      await d.close();
    });

    test('a test gives the value, or how to load it', () async {
      expect(_app([stub<_Loaded>('x')]).read<_Loaded>().state.value, 'x');
      expect(_app([stub<_Loaded>(const Load<String>.loading())]).read<_Loaded>().state.isLoading, isTrue);
      expect(await _app([stubWith<_Loaded>((_, _) async => 'y')]).read<_Loaded>().future, 'y');
    });
  });

  group('widgets', () {
    testWidgets('watch builds again with each state, select only when its part changes', (t) async {
      final d = _app();
      var builds = 0;
      await t.pumpWidget(
        DepsScope(
          deps: d,
          child: Column(
            children: [
              Builder(builder: (c) => _text('n ${c.watch<_Count>().state}')),
              Builder(
                builder: (c) {
                  builds++;
                  return _text('big ${c.select((_Count n) => n.state > 1)}');
                },
              ),
            ],
          ),
        ),
      );
      d.read<_Count>().add();
      await t.pump();
      expect(find.text('n 1'), findsOneWidget);
      expect(builds, 1);
      d.read<_Count>().add();
      await t.pump();
      expect(find.text('big true'), findsOneWidget);
      expect(builds, 2);
    });

    testWidgets('a temporary cubit lives while it is watched, and follows the key', (t) async {
      final d = _app();
      Widget app(String? id) => DepsScope(
        deps: d,
        child: id == null ? const SizedBox() : Builder(builder: (c) => _text(c.watch<_Keyed>(id).state)),
      );
      await t.pumpWidget(app('a'));
      final a = d.read<_Keyed>('a')..add();
      await t.pump();
      expect(find.text('2'), findsOneWidget);
      await t.pumpWidget(app('abc'));
      expect(find.text('3'), findsOneWidget);
      await t.pump();
      expect(a.isClosed, isTrue);
      final b = d.read<_Keyed>('abc');
      await t.pumpWidget(app(null));
      expect(b.isClosed, isTrue);
      await d.close();
    });

    testWidgets('a widget moved by its key keeps its temporary cubit', (t) async {
      final d = _app();
      final key = GlobalKey();
      Widget app(bool deep) {
        final w = Builder(key: key, builder: (c) => _text(c.watch<_Keyed>('a').state));
        return DepsScope(deps: d, child: deep ? Center(child: w) : w);
      }

      await t.pumpWidget(app(false));
      final c = d.read<_Keyed>('a')..add();
      await t.pumpWidget(app(true));
      await t.pump();
      expect(c.isClosed, isFalse);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('a hidden screen waits until it is shown', (t) async {
      final d = _app();
      var builds = 0;
      final child = Builder(
        builder: (c) {
          builds++;
          return _text(c.watch<_Count>().state);
        },
      );
      Widget app(bool on) => DepsScope(deps: d, child: TickerMode(enabled: on, child: child));
      await t.pumpWidget(app(false));
      d.read<_Count>().add();
      await t.pumpAndSettle();
      expect(builds, 1);
      await t.pumpWidget(app(true));
      await t.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
      expect(builds, 2);
    });

    testWidgets('BlocBuilder takes a computed cubit', (t) async {
      final d = _app();
      await t.pumpWidget(BlocBuilder<_Even, bool>(bloc: d.read<_Even>(), builder: (_, v) => _text(v)));
      d.read<_Count>().add();
      await t.pumpAndSettle();
      expect(find.text('false'), findsOneWidget);
    });

    testWidgets('what is watched while a list is laid out is added', (t) async {
      final d = _app();
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: DepsScope(
            deps: d,
            child: Builder(
              builder: (c) {
                final n = c.watch<_Count>().state;
                return ListView.builder(itemCount: 2, itemBuilder: (_, i) => _text('$i $n ${c.watch<_Other>().state}'));
              },
            ),
          ),
        ),
      );
      d.read<_Other>().add();
      await t.pump();
      expect(find.text('1 0 1'), findsOneWidget);
      d.read<_Count>().add();
      await t.pump();
      expect(find.text('0 1 1'), findsOneWidget);
    });
  });
}

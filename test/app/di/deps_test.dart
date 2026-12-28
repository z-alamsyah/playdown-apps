import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/deps.dart';
import 'package:playdown_mobile/app/di/follow.dart';
import 'package:playdown_mobile/app/di/scope.dart';

class _Count extends Cubit<int> {
  _Count([super.n = 0]);
  void add() => emit(state + 1);
}

class _A {
  _A(this.b);
  final _B b;
}

class _B {}

void main() {
  test('one for the app, made when first asked, closed users first', () async {
    final log = <String>[];
    final d = Deps()
      ..lazy<_B>((_) => _B(), dispose: (_) => log.add('b'))
      ..lazy<_A>((d) => _A(d()), dispose: (_) => log.add('a'));
    expect(d<_A>().b, same(d<_B>()));
    await d.close();
    expect(log, ['a', 'b']);
    expect(() => d<_A>(), throwsStateError);
  });

  test('a second registration wins until the first use', () {
    final fake = _B();
    final d = Deps()
      ..lazy<_B>((_) => _B())
      ..value<_B>(fake);
    expect(d<_B>(), same(fake));
    expect(() => d.lazy<_B>((_) => _B()), throwsStateError);
  });

  test('what is missing, keyed wrongly or needs itself is said', () {
    final d = Deps()
      ..keyed<_Count, String>((_, _) => _Count())
      ..lazy<_A>((d) => _A(d()))
      ..lazy<_B>((d) => d<_A>().b);
    expect(() => d<Deps>(), throwsStateError);
    expect(() => d<_Count>(), throwsStateError);
    expect(() => d.of<_A>('x'), throwsStateError);
    expect(() => d<_A>(), throwsA(isA<StateError>().having((e) => e.message, 'message', contains('_A → _B → _A'))));
  });

  test('a lease shares the cubit and closes it after the last one', () async {
    final d = Deps()..keyed<_Count, String>((_, k) => _Count(k.length));
    final one = d.lease<_Count>('abc'), two = d.lease<_Count>('abc');
    expect(one.it, same(two.it));
    expect(one.it.state, 3);
    one
      ..release()
      ..release();
    expect(two.it.isClosed, isFalse);
    two.release();
    expect(two.it.isClosed, isTrue);
    expect(d.lease<_Count>('abc').it, isNot(same(two.it)));

    final kept = d.of<_Count>('k');
    d.lease<_Count>('k').release();
    expect(kept.isClosed, isFalse);
    await d.close();
    expect(kept.isClosed, isTrue);
  });

  test('a view follows its sources and emits only another value', () async {
    final a = _Count(1), b = _Count(1);
    final even = ViewCubit<bool>(() => (a.state + b.state).isEven, [a, b]);
    final seen = <bool>[];
    even.stream.listen(seen.add);
    a.add();
    await pumpEventQueue();
    a
      ..add()
      ..add();
    b.add();
    await pumpEventQueue();
    expect(even.state, isTrue);
    expect(seen.first, isFalse);
    expect(seen.last, isTrue);
    await even.close();
    a.add();
    await pumpEventQueue();
    expect(even.state, isTrue);
  });

  testWidgets('a cubit lives with its screens and follows the id', (t) async {
    final d = Deps()..keyed<_Count, String>((_, k) => _Count(k.length));
    final seen = <_Count>[];
    Widget app(String id) => DepsScope(
      deps: d,
      child: LeaseBuilder<_Count>(
        id: id,
        builder: (_, c) {
          if (!seen.contains(c)) seen.add(c);
          return BlocBuilder<_Count, int>(
            bloc: c,
            builder: (_, n) => Text('$n', textDirection: TextDirection.ltr),
          );
        },
      ),
    );
    await t.pumpWidget(app('a'));
    seen.single.add();
    await t.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    await t.pumpWidget(app('abc'));
    expect(find.text('3'), findsOneWidget);
    expect(seen.first.isClosed, isTrue);
    await t.pumpWidget(const SizedBox());
    expect(seen.last.isClosed, isTrue);
    await d.close();
  });
}

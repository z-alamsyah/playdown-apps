// W6-C changes to lib/data/link/link.dart (test_wip/W6-C/next/lib/data/link/link.dart).
// Not a `_test.dart` file on purpose: it needs the new link.dart. After the
// switch the integrator moves it to test/data/link_background_test.dart
// (and fixes the `../support.dart` import to `../features/background/support.dart`).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart';

import '../features/background/support.dart';

void main() {
  late FakeClock clock;
  late FakeServer server;
  late LinkHub hub;

  setUp(() {
    clock = FakeClock();
    server = FakeServer();
    hub = LinkHub(opener: server.open, clock: clock);
  });
  tearDown(() => hub.dispose());

  test('hub says whether it is in the background and which computers it keeps', () {
    expect(hub.background, isFalse);
    expect(hub.kept, isEmpty);
    hub.paused(keep: {'a'});
    expect(hub.background, isTrue);
    expect(hub.kept, {'a'});
    expect(() => hub.kept.add('b'), throwsUnsupportedError);
    hub.resumed();
    expect(hub.background, isFalse);
    expect(hub.kept, isEmpty);
  });

  test('a socket that opens after the grace period ran out is closed at once', () async {
    final c = computer('b');
    server.hold['b'] = Completer<void>();
    hub.connect('b', targetOf(c));
    await settle();
    expect(hub.link('b').status.state, LinkState.connecting);
    hub.paused(); // not kept
    clock.advance(const Duration(seconds: 31)); // grace over, connect still in flight
    server.hold.remove('b')!.complete();
    await settle();
    expect(server.of('b')!.closed, isTrue);
    expect(hub.link('b').status.state, LinkState.down);
    // Back in front it opens again.
    hub.resumed();
    await settle();
    expect(hub.link('b').status.state, LinkState.up);
    expect(server.of('b')!.closed, isFalse);
    expect(server.opened('b'), 2);
  });

  test('a socket that opens inside the grace period closes when it ends', () async {
    final c = computer('b');
    server.hold['b'] = Completer<void>();
    hub.connect('b', targetOf(c));
    await settle();
    hub.paused();
    clock.advance(const Duration(seconds: 10));
    server.hold.remove('b')!.complete();
    await settle();
    expect(hub.link('b').status.state, LinkState.up);
    clock.advance(const Duration(seconds: 21));
    expect(server.of('b')!.closed, isTrue);
    expect(hub.link('b').status.state, LinkState.down);
  });

  test('off screen a kept link says when it is awake; on screen it does not', () async {
    var n = 0;
    hub.onAwake = () => n++;
    hub.connect('a', targetOf(computer('a')));
    await settle();
    clock.advance(const Duration(minutes: 1));
    await settle();
    expect(n, 0);
    hub.paused(keep: {'a'});
    clock.advance(PdLink.quietEveryOld);
    expect(n, greaterThan(0));
  });

  test('a kept computer opening late in the background stays open', () async {
    final c = computer('a');
    server.hold['a'] = Completer<void>();
    hub.connect('a', targetOf(c));
    await settle();
    hub.paused(keep: {'a'});
    clock.advance(const Duration(seconds: 31));
    server.hold.remove('a')!.complete();
    await settle();
    expect(hub.link('a').status.state, LinkState.up);
    expect(server.of('a')!.closed, isFalse);
  });
}

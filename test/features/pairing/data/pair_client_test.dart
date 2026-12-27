// The pairing run against a scripted transport: reach order, the checks on
// /info, the digits, every /pair answer, timeouts, cancel and the progress
// stream.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/pairing/data/pair_client.dart';
import 'package:playdown_mobile/features/pairing/data/pairing.dart';
import 'package:playdown_mobile/features/pairing/data/providers.dart';

/// One request as the fake saw it.
class Call {
  Call(this.addr, this.method, this.path, this.body, this.connect, this.read);

  final String addr, method, path;
  final String? body;
  final Duration connect, read;

  Map<String, dynamic> get json => jsonDecode(body!) as Map<String, dynamic>;
}

typedef Handler = Future<PairHttpResponse> Function(Call c);

class FakeTransport implements PairTransport {
  FakeTransport(this.handler);

  final Handler handler;
  final calls = <Call>[];
  bool closed = false;
  final _closing = Completer<void>();

  /// Completes when [close] is called (a pending /pair can wait on it).
  Future<void> get closing => _closing.future;

  @override
  Future<PairHttpResponse> request(
    String addr,
    String method,
    String path, {
    String? body,
    required Duration connect,
    required Duration read,
  }) {
    if (closed) return Future.error(StateError('closed'));
    final c = Call(addr, method, path, body, connect, read);
    calls.add(c);
    return Future.any([handler(c), closing.then<PairHttpResponse>((_) => throw StateError('connection closed'))]);
  }

  @override
  void close() {
    closed = true;
    if (!_closing.isCompleted) _closing.complete();
  }
}

PairHttpResponse ok(Object body) => PairHttpResponse(200, jsonEncode(body));
PairHttpResponse err(int status, String code) => PairHttpResponse(status, jsonEncode({'error': code}));

const info = {'name': 'Mac mini', 'proto': 3, 'version': '0.7.0', 'pairing': true};
const approved = {'token': 'tok-123', 'access': 'full', 'deviceId': 'dev-9', 'computerName': 'Mac mini'};
const nonce = 'nonce-a';

/// A computer that answers /info on [live] addresses and /pair with [pair].
(FakeTransport, PairClient) computer({
  Set<String> live = const {'10.0.2.2:7499'},
  Map<String, Object?> infoBody = info,
  FutureOr<PairHttpResponse> Function(Call c)? pair,
}) {
  late FakeTransport t;
  t = FakeTransport((c) async {
    if (c.path == '/info') {
      if (!live.contains(c.addr)) throw StateError('cannot reach ${c.addr}');
      return ok(infoBody);
    }
    return pair == null ? ok(approved) : await pair(c);
  });
  return (t, PairClient(transport: () => t, nonce: () => nonce));
}

PairSession go(PairClient client, List<String> addrs, {String code = 'K7Q2-9XMF', String name = 'Pixel 8'}) =>
    client.start(addrs: addrs, code: code, deviceName: name, platform: 'Android 14');

Future<PairError> failure(PairSession s) async {
  try {
    await s.result;
  } on PairError catch (e) {
    return e;
  }
  fail('expected a PairError');
}

void main() {
  test('happy path: reaching, waiting with the digits, then the result', () async {
    final (t, client) = computer();
    final s = go(client, ['10.0.2.2:7499']);
    final events = <PairProgress>[];
    s.progress.listen(events.add);
    final r = await s.result;

    expect(events, hasLength(2));
    expect((events[0] as PairReaching).addrs, ['10.0.2.2:7499']);
    final w = events[1] as PairWaiting;
    expect(w.confirm, '129724'); // confirmDigits('K7Q2-9XMF', 'nonce-a')
    expect((w.addr, w.kind, w.computerName), ('10.0.2.2:7499', 'lan', 'Mac mini'));

    expect(r.token, 'tok-123');
    expect(
      (r.access, r.deviceId, r.computerName, r.addr, r.kind),
      ('full', 'dev-9', 'Mac mini', '10.0.2.2:7499', 'lan'),
    );
    expect(r.addrs.map((a) => (a.addr, a.kind)), [('10.0.2.2:7499', 'lan')]);
    expect((r.version, r.proto), ('0.7.0', 3));

    expect(t.calls.map((c) => '${c.method} ${c.addr}${c.path}'), ['GET 10.0.2.2:7499/info', 'POST 10.0.2.2:7499/pair']);
    final body = t.calls[1].json;
    expect(body, {'code': 'K7Q2-9XMF', 'deviceName': 'Pixel 8', 'platform': 'Android 14', 'nonce': nonce});
    expect(t.closed, isTrue, reason: 'the transport is released when done');
  });

  test('timeouts: /info 3 s + 4 s, /pair 4 s + 135 s', () async {
    final (t, client) = computer();
    await go(client, ['10.0.2.2:7499']).result;
    expect((t.calls[0].connect, t.calls[0].read), (const Duration(seconds: 3), const Duration(seconds: 4)));
    expect((t.calls[1].connect, t.calls[1].read), (const Duration(seconds: 4), const Duration(seconds: 135)));
  });

  test('the companion computes the same digits from the nonce it receives', () async {
    String? serverDigits;
    final (_, client) = computer(
      pair: (c) {
        serverDigits = confirmDigits(c.json['code'] as String, c.json['nonce'] as String);
        return ok(approved);
      },
    );
    final real = PairClient(transport: () => client.transport!(), timeouts: client.timeouts); // random nonce
    final s = go(real, ['10.0.2.2:7499'], code: ' k7q2 9xmf ');
    final waiting = s.progress.firstWhere((p) => p is PairWaiting);
    await s.result;
    expect((await waiting as PairWaiting).confirm, serverDigits);
  });

  test('random nonce: 32 hex characters, different each time', () {
    final a = randomNonce(), b = randomNonce();
    expect(a, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(a, isNot(b));
  });

  test('a dead first address: the second answers and is the one paired with', () async {
    final (t, client) = computer(live: {'10.0.2.2:7499'});
    final r = await go(client, ['10.0.2.2:1', '10.0.2.2:7499']).result;
    expect(r.addr, '10.0.2.2:7499');
    expect(r.addrs.map((a) => a.addr), ['10.0.2.2:1', '10.0.2.2:7499'], reason: 'stored order kept');
    expect(t.calls.map((c) => '${c.addr}${c.path}'), ['10.0.2.2:1/info', '10.0.2.2:7499/info', '10.0.2.2:7499/pair']);
  });

  test('Tailscale address → kind tailscale', () async {
    final (_, client) = computer(live: {'100.88.14.7:7423'});
    final s = go(client, ['100.88.14.7:7423', '192.168.1.20:7423']);
    final w = await s.progress.firstWhere((p) => p is PairWaiting) as PairWaiting;
    expect(w.kind, 'tailscale');
    final r = await s.result;
    expect(r.addrs.map((a) => a.kind), ['tailscale', 'lan']);
  });

  test('nobody answers → unreachable with every address tried', () async {
    final (t, client) = computer(live: {});
    final e = await failure(go(client, ['10.0.2.2:1', '10.0.2.3:2']));
    expect(e.code, 'unreachable');
    expect(e.tried, ['10.0.2.2:1', '10.0.2.3:2']);
    expect(e.text, contains('(tried 10.0.2.2:1, 10.0.2.3:2)'));
    expect(t.calls.where((c) => c.path == '/pair'), isEmpty);
  });

  test('a non-200 or non-JSON /info counts as not answering', () async {
    final t = FakeTransport(
      (c) async => c.path == '/pair'
          ? ok(approved)
          : c.addr == '10.0.0.1:1'
          ? const PairHttpResponse(404, 'nope')
          : c.addr == '10.0.0.2:1'
          ? const PairHttpResponse(200, '<html>')
          : ok(info),
    );
    final client = PairClient(transport: () => t, nonce: () => nonce);
    final r = await go(client, ['10.0.0.1:1', '10.0.0.2:1', '10.0.0.3:1']).result;
    expect(r.addr, '10.0.0.3:1');
  });

  test('old protocol → update_playdown; no pairing window → invalid_or_expired', () async {
    for (final (body, code) in [
      ({...info, 'proto': 1}, 'update_playdown'),
      ({'name': 'x', 'pairing': true}, 'update_playdown'),
      ({...info, 'pairing': false}, 'invalid_or_expired'),
      ({'name': 'x', 'proto': 3}, 'invalid_or_expired'),
    ]) {
      final (t, client) = computer(infoBody: body);
      expect((await failure(go(client, ['10.0.2.2:7499']))).code, code, reason: '$body');
      expect(t.calls.where((c) => c.path == '/pair'), isEmpty);
    }
  });

  test('missing name in /info → "Computer"', () async {
    final (_, client) = computer(
      infoBody: {'proto': 3, 'pairing': true},
      pair: (_) => ok({'token': 't', 'access': 'view'}),
    );
    final s = go(client, ['10.0.2.2:7499']);
    final w = await s.progress.firstWhere((p) => p is PairWaiting) as PairWaiting;
    expect(w.computerName, 'Computer');
    final r = await s.result;
    expect(r.computerName, 'Computer');
    expect(r.deviceId, nonce, reason: 'no deviceId → the nonce, as in TR/pair.rs');
    expect(r.access, 'view');
    expect((r.version, r.proto), (null, 3));
  });

  test('every /pair error answer becomes its code', () async {
    for (final (status, code) in [
      (400, 'bad_request'),
      (403, 'invalid_or_expired'),
      (403, 'declined'),
      (408, 'timeout'),
      (409, 'cancelled'),
      (409, 'full'),
      (429, 'busy'),
    ]) {
      final (_, client) = computer(pair: (_) => err(status, code));
      final e = await failure(go(client, ['10.0.2.2:7499']));
      expect(e.code, code);
      expect(e.text, PairError(code).text);
    }
  });

  test('strange /pair answers → failed', () async {
    for (final resp in [
      const PairHttpResponse(500, 'oops'),
      const PairHttpResponse(403, '{}'),
      const PairHttpResponse(200, 'not json'),
      ok({'access': 'full'}),
      ok({'token': 't'}),
      ok({'token': '', 'access': 'full'}),
    ]) {
      final (_, client) = computer(pair: (_) => resp);
      expect((await failure(go(client, ['10.0.2.2:7499']))).code, 'failed', reason: resp.body);
    }
  });

  test('our 135 s wait runs out → timeout', () async {
    final (_, client) = computer(pair: (_) => Future.error(const PairTimedOut()));
    expect((await failure(go(client, ['10.0.2.2:7499']))).code, 'timeout');
  });

  test('connection lost while waiting → cancelled_or_lost', () async {
    final (_, client) = computer(pair: (_) => Future.error(StateError('reset by peer')));
    expect((await failure(go(client, ['10.0.2.2:7499']))).code, 'cancelled_or_lost');
  });

  test('bad inputs fail before any request', () async {
    for (final (addrs, code, name, want) in [
      (<String>[], 'K7Q2-9XMF', 'Pixel', 'bad_address'),
      (List.generate(7, (i) => '10.0.0.$i:1'), 'K7Q2-9XMF', 'Pixel', 'bad_address'),
      (['10.0.2.2:7499', '8.8.8.8:7423'], 'K7Q2-9XMF', 'Pixel', 'bad_address'),
      (['example.com:80'], 'K7Q2-9XMF', 'Pixel', 'bad_address'),
      (['10.0.2.2:7499'], 'X' * 33, 'Pixel', 'bad_request'),
      (['10.0.2.2:7499'], 'K7Q2-9XMF', 'é' * 101, 'bad_request'), // 202 bytes
    ]) {
      final (t, client) = computer();
      final s = go(client, addrs, code: code, name: name);
      final events = <PairProgress>[];
      s.progress.listen(events.add);
      expect((await failure(s)).code, want);
      expect(t.calls, isEmpty);
      expect(events, isEmpty);
    }
    // Limits are inclusive.
    final (_, client) = computer();
    await go(client, ['10.0.2.2:7499'], code: 'X' * 32, name: 'n' * 200).result;
  });

  test('cancel while waiting: fails with user_cancelled at once and closes the connection', () async {
    final (t, client) = computer(pair: (_) => Completer<PairHttpResponse>().future); // nobody decides
    final s = go(client, ['10.0.2.2:7499']);
    await s.progress.firstWhere((p) => p is PairWaiting);
    s.cancel();
    final e = await failure(s);
    expect(e.code, 'user_cancelled');
    expect(e.text, 'Cancelled.');
    expect(t.closed, isTrue);
    s.cancel(); // again: nothing happens
  });

  test('cancel while reaching: no /pair is sent', () async {
    final gate = Completer<PairHttpResponse>();
    final t = FakeTransport((c) => gate.future);
    final s = go(PairClient(transport: () => t, nonce: () => nonce), ['10.0.2.2:7499', '10.0.2.3:7499']);
    await s.progress.first;
    s.cancel();
    expect((await failure(s)).code, 'user_cancelled');
    gate.complete(ok(info));
    await Future<void>.delayed(Duration.zero);
    expect(t.calls.map((c) => c.path), ['/info']);
  });

  test('cancel right after start: nothing is sent', () async {
    final (t, client) = computer();
    final s = go(client, ['10.0.2.2:7499']);
    s.cancel();
    expect((await failure(s)).code, 'user_cancelled');
    await Future<void>.delayed(Duration.zero);
    expect(t.calls, isEmpty);
  });

  test('cancel after the result: no effect', () async {
    final (_, client) = computer();
    final s = go(client, ['10.0.2.2:7499']);
    final r = await s.result;
    s.cancel();
    expect(await s.result, same(r));
  });

  test('progress: a late listener gets the latest stage first, then the stream closes', () async {
    final pending = Completer<PairHttpResponse>();
    final (_, client) = computer(pair: (_) => pending.future);
    final s = go(client, ['10.0.2.2:7499']);
    await s.progress.firstWhere((p) => p is PairWaiting);
    final late = <PairProgress>[];
    final done = Completer<void>();
    s.progress.listen(late.add, onDone: done.complete);
    await Future<void>.delayed(Duration.zero);
    expect(late.single, isA<PairWaiting>());
    pending.complete(ok(approved));
    await s.result;
    await done.future;
    // After the end: the last stage, then done.
    expect(await s.progress.toList(), [isA<PairWaiting>()]);
  });

  test('a failed run with no listener on result does not raise an unhandled error', () async {
    final (_, client) = computer(live: {});
    final s = go(client, ['10.0.2.2:1']);
    await s.progress.drain<void>();
    await Future<void>.delayed(const Duration(milliseconds: 10));
  });

  group('extra addresses from /info (S-C2)', () {
    test('allowed new ones are added after the given ones; others dropped', () async {
      final (_, client) = computer(
        infoBody: {
          ...info,
          'addrs': [
            {'addr': '10.0.2.2:7499', 'kind': 'lan'}, // already given
            {'addr': '100.88.14.7:7423', 'kind': 'tailscale'},
            {'addr': '8.8.8.8:7423', 'kind': 'lan'}, // not allowed
            {'addr': 'https://mac.tail1234.ts.net', 'kind': 'https'},
            {'addr': 'https://evil.example.com', 'kind': 'https'}, // not Tailscale
            '192.168.1.20:7423', // plain string
            {'kind': 'lan'},
            42,
          ],
        },
      );
      final r = await go(client, ['10.0.2.2:7499']).result;
      expect(r.addrs.map((a) => (a.addr, a.kind)), [
        ('10.0.2.2:7499', 'lan'),
        ('100.88.14.7:7423', 'tailscale'),
        ('https://mac.tail1234.ts.net', 'https'),
        ('192.168.1.20:7423', 'lan'),
      ]);
    });

    test('no addrs field (older companion) → only the given ones', () {
      expect(savedAddrs(['10.0.0.1:1'], null).map((a) => a.addr), ['10.0.0.1:1']);
      expect(savedAddrs(['10.0.0.1:1'], 'junk').map((a) => a.addr), ['10.0.0.1:1']);
    });

    test('capped at 12', () {
      final listed = List.generate(20, (i) => '10.1.0.$i:1');
      expect(savedAddrs(['10.0.0.1:1'], listed), hasLength(12));
    });
  });

  test('pairStarterProvider is startPairing and can be overridden', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(pairStarterProvider), same(startPairing));

    final (_, client) = computer();
    final o = ProviderContainer(
      overrides: [
        pairStarterProvider.overrideWithValue(
          ({required addrs, required code, required deviceName, required platform}) =>
              client.start(addrs: addrs, code: code, deviceName: deviceName, platform: platform),
        ),
      ],
    );
    addTearDown(o.dispose);
    final s = o.read(pairStarterProvider)(addrs: ['10.0.2.2:7499'], code: 'K7Q2-9XMF', deviceName: 'P', platform: 'A');
    expect(s.result, completion(isA<PairResult>()));
  });
}

// Live check of the pairing core against a REAL companion (playdown-remote)
// started on this host with its tests/fake_up.sh. Skipped unless PD_LIVE_DIR
// names that folder. The test plays the person at the computer through the
// companion's supervisor input ($D/ctl) and reads its events ($D/out.jsonl).
//
//   cd /tmp/pdr-mob && tests/fake_up.sh /tmp/pdr-fake.X 7591
//   PD_LIVE_DIR=/tmp/pdr-fake.X flutter test test/features/pairing/data/live_companion_test.dart
//   kill $(cat /tmp/pdr-fake.X/companion.pid /tmp/pdr-fake.X/tail.pid /tmp/pdr-fake.X/fake.pid)
//
// PD_LIVE_TIMEOUT=1 also runs the 2-minute "nobody decides" case.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/pairing/data/pairing.dart';

final String? dir = Platform.environment['PD_LIVE_DIR'];

class Companion {
  Companion(this.d) : addr = '127.0.0.1:${File('$d/port').readAsStringSync().trim()}';

  final String d;
  final String addr;
  int _seen = 0;

  void tell(Map<String, Object?> cmd) => File('$d/ctl').writeAsStringSync('${jsonEncode(cmd)}\n', mode: FileMode.append);

  List<Map<String, dynamic>> _lines() => File('$d/out.jsonl')
      .readAsLinesSync()
      .map((l) {
        try {
          return jsonDecode(l) as Map<String, dynamic>;
        } catch (_) {
          return <String, dynamic>{};
        }
      })
      .toList();

  /// Skip everything said so far.
  void mark() => _seen = _lines().length;

  /// The next event after the mark that matches.
  Future<Map<String, dynamic>> next(bool Function(Map<String, dynamic>) pred, {int secs = 15}) async {
    final end = DateTime.now().add(Duration(seconds: secs));
    while (DateTime.now().isBefore(end)) {
      final ls = _lines();
      for (var i = _seen; i < ls.length; i++) {
        if (pred(ls[i])) {
          _seen = i + 1;
          return ls[i];
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw TimeoutException('no matching companion event');
  }

  Future<String> open() async {
    mark();
    tell({'cmd': 'pair', 'open': true});
    final e = await next((e) => e['event'] == 'pairing' && e['open'] == true);
    return (e['app'] as Map)['code'] as String;
  }

  void close() => tell({'cmd': 'pair', 'open': false});
}

void main() {
  final skip = dir == null ? 'set PD_LIVE_DIR to a tests/fake_up.sh folder' : null;
  setUp(() => HttpOverrides.global = null); // flutter_test mocks HttpClient

  Future<(PairSession, PairWaiting, Map<String, dynamic>)> ask(Companion c, String code) async {
    final s = startPairing(addrs: ['127.0.0.1:1', c.addr], code: code, deviceName: 'W1-A test', platform: 'Android 14');
    final w = await s.progress.firstWhere((p) => p is PairWaiting) as PairWaiting;
    final req = await c.next((e) => e['event'] == 'request' && e.containsKey('confirm'));
    return (s, w, req);
  }

  test('approve full: same digits on both ends, Full access', () async {
    final c = Companion(dir!);
    final code = await c.open();
    final (s, w, req) = await ask(c, code.toLowerCase().replaceAll('-', ' ')); // as a person might type it
    expect(w.confirm, req['confirm'], reason: 'the app digits equal the companion request line');
    expect((w.addr, w.kind), (c.addr, 'lan'));
    c.tell({'cmd': 'decide', 'pid': req['pid'], 'approve': true, 'access': 'full'});
    final r = await s.result.timeout(const Duration(seconds: 15));
    expect(r.access, 'full');
    expect(r.token, isNotEmpty);
    expect(r.deviceId, isNotEmpty);
    expect(r.addr, c.addr);
    expect(r.addrs.first.addr, '127.0.0.1:1');
    expect(r.proto, greaterThanOrEqualTo(2));
    expect(r.version, isNotNull);
    expect(r.toSaved().lastAddr, c.addr);
    // ignore: avoid_print
    print('paired: ${r.computerName} ${r.access} device ${r.deviceId} companion ${r.version} proto ${r.proto}');
    c.close();
  }, skip: skip);

  test('approve view → View only', () async {
    final c = Companion(dir!);
    final (s, _, req) = await ask(c, await c.open());
    c.tell({'cmd': 'decide', 'pid': req['pid'], 'approve': true, 'access': 'view'});
    expect((await s.result).access, 'view');
    c.close();
  }, skip: skip);

  test('declined', () async {
    final c = Companion(dir!);
    final (s, _, req) = await ask(c, await c.open());
    c.tell({'cmd': 'decide', 'pid': req['pid'], 'approve': false});
    await expectLater(s.result, throwsA(const PairError('declined')));
    c.close();
  }, skip: skip);

  test('pairing closed on the computer while waiting → cancelled', () async {
    final c = Companion(dir!);
    final (s, _, _) = await ask(c, await c.open());
    c.close();
    await expectLater(s.result, throwsA(const PairError('cancelled')));
  }, skip: skip);

  test('Cancel in the app → the companion logs the request as left', () async {
    final c = Companion(dir!);
    final (s, _, req) = await ask(c, await c.open());
    s.cancel();
    await expectLater(s.result, throwsA(const PairError('user_cancelled')));
    final end = await c.next((e) => e['event'] == 'request' && e['pid'] == req['pid'] && e.containsKey('end'));
    expect(end['end'], 'left');
    c.close();
  }, skip: skip);

  test('wrong code → invalid_or_expired', () async {
    final c = Companion(dir!);
    final code = await c.open();
    final wrong = code.startsWith('A') ? 'BBBB-BBBB' : 'AAAA-AAAA';
    final s = startPairing(addrs: [c.addr], code: wrong, deviceName: 'W1-A test', platform: 'Android 14');
    await expectLater(s.result, throwsA(const PairError('invalid_or_expired')));
    c.close();
  }, skip: skip);

  test('no pairing window open → invalid_or_expired without asking', () async {
    final c = Companion(dir!);
    c.close();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final s = startPairing(addrs: [c.addr], code: 'K7Q2-9XMF', deviceName: 'W1-A test', platform: 'Android 14');
    await expectLater(s.result, throwsA(const PairError('invalid_or_expired')));
  }, skip: skip);

  test(
    'nobody decides → timeout',
    () async {
      final c = Companion(dir!);
      final (s, _, _) = await ask(c, await c.open());
      await expectLater(s.result, throwsA(const PairError('timeout')));
      c.close();
    },
    skip: skip ?? (Platform.environment['PD_LIVE_TIMEOUT'] == null ? 'set PD_LIVE_TIMEOUT=1 (2 minutes)' : null),
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

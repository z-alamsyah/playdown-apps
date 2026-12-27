// The leased meter engine (MET-1…3): polling only while leased, visible
// and online; warm-up; procs by/limit; stop + Force; limits fallback.

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkError;
import 'package:playdown_mobile/features/meters/data/meter_engine.dart';
import 'package:playdown_mobile/features/meters/data/meter_providers.dart';
import 'package:playdown_mobile/features/meters/meter_texts.dart';

import 'fakes.dart';

const gib = 1024 * 1024 * 1024;

Map<String, Answer> sysAnswers({List<double?>? cpu}) {
  var n = 0;
  final seq = cpu ?? [null, .37, .41, .70];
  return {
    'sys_sample': (_) {
      final c = seq[n < seq.length ? n : seq.length - 1];
      n++;
      return {'cpu_busy': c, 'cores': 10, 'mem_total': 32 * gib, 'mem_used': 21 * gib, 'pressure': null};
    },
  };
}

Map<String, Object?> procsAnswer(Map<String, Object?> args) => {
  'supported': true,
  'rows': [
    {'pid': 1, 'started': 11, 'name': 'node', 'app': 'pnpm dev', 'cpu': 6.2, 'mem': 1 * gib, 'own': false},
    {'pid': 2, 'started': 22, 'name': 'claude', 'cpu': 1.2, 'mem': 3 * gib, 'own': false},
    {'pid': 3, 'started': 33, 'name': 'Playdown', 'cpu': .4, 'mem': 2 * gib, 'own': true},
  ],
};

void main() {
  late FakeMeterClock clock;
  late FakeMeterPort port;
  late ComputerMeters m;

  ComputerMeters engine({ValueListenable<bool>? visible, String by = 'cpu'}) =>
      ComputerMeters(computer: 'A', port: port, clock: clock, visible: visible, procsBy: by);

  setUp(() {
    clock = FakeMeterClock();
    port = FakeMeterPort(answers: {...sysAnswers(), 'top_processes': procsAnswer});
  });

  tearDown(() => m.dispose());

  test('no lease, nothing read; a lease reads at once, warms up at 400 ms, then every 2 s', () async {
    m = engine();
    await clock.advance(const Duration(seconds: 10));
    expect(port.calls, isEmpty);

    final release = m.acquireSys();
    await settle();
    expect(port.count('sys_sample'), 1);
    expect(m.sys!.cpuBusy, isNull, reason: 'first reading has no CPU');
    expect(SysView.of(m).cpu, isNull);
    expect(SysView.of(m).ram, 66);
    expect(SysView.of(m).ramUsed, '21.0 / 32 GiB');

    await clock.advance(const Duration(milliseconds: 400));
    expect(port.count('sys_sample'), 2);
    expect(SysView.of(m).cpu, 37);
    expect(SysView.of(m).cores, '10 cores');
    expect(SysView.of(m).cpuWord, 'Normal');

    await clock.advance(const Duration(seconds: 2));
    expect(port.count('sys_sample'), 3);
    await clock.advance(const Duration(seconds: 2));
    expect(SysView.of(m).cpu, 70);
    expect(SysView.of(m).cpuWord, 'Busy');
    expect(m.cpuHistory, [.37, .41, .70]);

    release();
    final before = port.calls.length;
    await clock.advance(const Duration(seconds: 20));
    expect(port.calls.length, before, reason: 'polling stops when the last view leaves');
    expect(m.polling, isFalse);
  });

  test('one of a list is read every 10 s; looked at closely, every 2 s', () async {
    m = engine();
    final glance = m.acquireGlance();
    await clock.advance(const Duration(milliseconds: 400));
    expect(port.count('sys_sample'), 2);
    await clock.advance(const Duration(seconds: 9));
    expect(port.count('sys_sample'), 2);
    await clock.advance(const Duration(seconds: 1));
    expect(port.count('sys_sample'), 3);
    final close = m.acquireSys();
    await settle();
    expect(port.count('sys_sample'), 4, reason: 'at once');
    await clock.advance(const Duration(seconds: 4));
    expect(port.count('sys_sample'), 6);
    close();
    await clock.advance(const Duration(seconds: 9));
    expect(port.count('sys_sample'), 6);
    glance();
    expect(m.polling, isFalse);
  });

  test('processes without CPU shares are read again soon, once', () async {
    m = engine();
    final asked = port.answers['top_processes']!;
    port.answers['top_processes'] = (a) {
      final j = asked(a)! as Map;
      return {
        ...j,
        'rows': [
          for (final r in j['rows'] as List) {...r as Map, 'cpu': null},
        ],
      };
    };
    final release = m.acquireProcs();
    await settle();
    expect(port.count('top_processes'), 1);
    await clock.advance(const Duration(milliseconds: 700));
    expect(port.count('top_processes'), 2);
    await clock.advance(const Duration(milliseconds: 1400));
    expect(port.count('top_processes'), 2);
    release();
  });

  test('two leases share one poller; it stops only with the last', () async {
    m = engine();
    final a = m.acquireSys();
    final b = m.acquireSys();
    await settle();
    expect(port.count('sys_sample'), 1);
    a();
    a(); // a second release is a no-op
    await clock.advance(const Duration(seconds: 2));
    expect(port.count('sys_sample'), greaterThan(1));
    b();
    final n = port.count('sys_sample');
    await clock.advance(const Duration(seconds: 6));
    expect(port.count('sys_sample'), n);
  });

  test('warm-up while the first read is still out: read once more when it lands', () async {
    m = engine();
    port.hold.add('sys_sample');
    m.acquireSys();
    await clock.advance(const Duration(milliseconds: 400));
    expect(port.count('sys_sample'), 1);
    port.hold.clear();
    port.release();
    await settle();
    expect(port.count('sys_sample'), 2);
  });

  test('offline or in the background: no reads; back: reads again', () async {
    final visible = ValueNotifier(true);
    m = engine(visible: visible);
    m.acquireSys();
    await settle();
    expect(port.count('sys_sample'), 1);

    port.setOnline(false);
    expect(SysView.of(m).online, isFalse);
    expect(SysView.of(m).cpu, isNull, reason: 'no stale numbers while offline');
    var n = port.count('sys_sample');
    await clock.advance(const Duration(seconds: 10));
    expect(port.count('sys_sample'), n);

    port.setOnline(true);
    await settle();
    expect(port.count('sys_sample'), n + 1);

    visible.value = false;
    n = port.count('sys_sample');
    await clock.advance(const Duration(seconds: 10));
    expect(port.count('sys_sample'), n);
    visible.value = true;
    await settle();
    expect(port.count('sys_sample'), n + 1);
  });

  test('top processes: by + limit 10, every 3 s, sort change re-reads', () async {
    m = engine();
    m.acquireSys();
    final release = m.acquireProcs();
    await clock.advance(const Duration(milliseconds: 400));
    expect(port.of('top_processes').single.args, {'by': 'cpu', 'limit': 10});
    final v = ProcessesView.of(m);
    expect(v.rows.map((r) => r.name), ['node · pnpm dev', 'claude', 'Playdown']);
    expect(v.rows.first.percent, 62, reason: 'cpu / cores');
    expect(v.rows.last.stoppable, isFalse, reason: 'Playdown itself');

    await clock.advance(const Duration(seconds: 3));
    expect(port.count('top_processes'), 2);

    m.setProcsBy('mem');
    expect(ProcessesView.of(m).rows.first.name, 'claude', reason: 're-sorted at once');
    expect(ProcessesView.of(m).rows.first.percent, 9, reason: '3 of 32 GiB');
    await settle();
    expect(port.calls.last.args, {'by': 'mem', 'limit': 10});
    release();
  });

  test('top processes unsupported (not macOS) and an unknown command', () async {
    port.answers['top_processes'] = (_) => {'supported': false, 'rows': []};
    m = engine();
    m.acquireProcs();
    await settle();
    expect(ProcessesView.of(m).supported, isFalse);

    final p2 = FakeMeterPort(answers: sysAnswers());
    final m2 = ComputerMeters(computer: 'B', port: p2, clock: clock);
    m2.acquireProcs();
    await settle();
    expect(ProcessesView.of(m2).supported, isFalse, reason: '"not available remotely" = an older desktop');
    m2.dispose();
  });

  test('stop: SIGTERM, re-read after 700 ms, Force offered after 2.5 s, errors keep their text', () async {
    final killed = <Map<String, Object?>>[];
    port.answers['kill_process'] = (args) {
      killed.add(args);
      return null;
    };
    m = engine();
    m.acquireProcs();
    await settle();
    final node = m.procs!.rows.first;
    expect(m.forceable(node), isFalse);

    await m.kill(node, force: false);
    expect(killed.single, {'pid': 1, 'started': 11, 'force': false});
    final reads = port.count('top_processes');
    await clock.advance(const Duration(milliseconds: 700));
    expect(port.count('top_processes'), reads + 1, reason: 'list read again 700 ms later');
    expect(m.forceable(node), isFalse);
    await clock.advance(const Duration(seconds: 2));
    expect(m.forceable(node), isTrue, reason: 'still listed 2.5 s after asked to quit');

    await m.kill(node, force: true);
    expect(killed.last['force'], isTrue);
    expect(m.forceable(node), isFalse);

    port.answers['kill_process'] = (_) => throw const LinkError('the process has already ended');
    await expectLater(m.kill(node, force: false), throwsA(isA<MeterError>().having((e) => e.text, 'text', 'the process has already ended')));
  });

  test('a stopped process that left the list is forgotten', () async {
    var gone = false;
    port.answers['top_processes'] = (a) => gone ? {'supported': true, 'rows': []} : procsAnswer(a);
    port.answers['kill_process'] = (_) => null;
    m = engine();
    m.acquireProcs();
    await settle();
    final node = m.procs!.rows.first;
    await m.kill(node, force: false);
    gone = true;
    await clock.advance(const Duration(seconds: 4));
    expect(m.procs!.rows, isEmpty);
    expect(m.forceable(node), isFalse);
  });

  group('Playdown closed on a connected computer (W5V-1)', () {
    test('"Playdown is not running": the reading and the processes drop, then come back', () async {
      var closed = false;
      final sys = sysAnswers(cpu: [null, .35, .35, .50])['sys_sample']!;
      port = FakeMeterPort(
        answers: {
          'sys_sample': (a) => closed ? throw LinkError('Playdown is not running') : sys(a),
          'top_processes': (a) => closed ? throw LinkError('Playdown is not running') : procsAnswer(a),
        },
      );
      m = engine();
      final r1 = m.acquireSys(), r2 = m.acquireProcs();
      await clock.advance(const Duration(seconds: 3));
      expect(SysView.of(m).cpu, 35);
      expect(ProcessesView.of(m).rows, hasLength(3));
      expect(m.playdownClosed, isFalse);

      closed = true;
      await clock.advance(const Duration(seconds: 3));
      expect(m.playdownClosed, isTrue);
      expect(m.sys, isNull, reason: 'no frozen reading');
      expect(m.cpuHistory, isEmpty);
      final v = SysView.of(m);
      expect(v.online, isTrue);
      expect(v.playdownClosed, isTrue);
      expect(v.cpu, isNull);
      expect(v.ram, isNull);
      expect(v.known, isFalse, reason: 'P6 / T5 cards hide CPU / RAM');
      expect(m.sysSupported, isTrue, reason: 'not an older desktop: asked again');
      final p = ProcessesView.of(m);
      expect(p.playdownClosed, isTrue);
      expect(p.rows, isEmpty);

      await clock.advance(const Duration(seconds: 10));
      expect(m.sys, isNull, reason: 'still closed, still no number');

      closed = false;
      await clock.advance(const Duration(seconds: 3));
      expect(m.playdownClosed, isFalse, reason: 'the next good reading brings it back');
      expect(SysView.of(m).playdownClosed, isFalse);
      expect(m.sys, isNotNull);
      expect(SysView.of(m).ram, 66);
      expect(ProcessesView.of(m).rows, hasLength(3));
      r1();
      r2();
    });

    test('the link index says Playdown quit: dropped at once; back: read again at once', () async {
      m = engine();
      final release = m.acquireSys();
      await clock.advance(const Duration(seconds: 1));
      expect(SysView.of(m).cpu, 37);

      port.setPlaydownClosed(true);
      expect(m.playdownClosed, isTrue);
      expect(m.sys, isNull);
      expect(SysView.of(m).playdownClosed, isTrue);

      final n = port.count('sys_sample');
      port.setPlaydownClosed(false);
      await settle();
      expect(port.count('sys_sample'), n + 1, reason: 'no wait for the 2 s period');
      expect(m.playdownClosed, isFalse);
      expect(m.sys, isNotNull);
      release();
    });

    test('two failed reads in a row (timeouts) drop the reading; one does not', () async {
      var fail = false;
      final sys = sysAnswers()['sys_sample']!;
      port = FakeMeterPort(answers: {'sys_sample': (a) => fail ? throw LinkError('timed out') : sys(a)});
      m = engine();
      final release = m.acquireSys();
      await clock.advance(const Duration(seconds: 1));
      expect(m.sys, isNotNull);
      fail = true;
      await clock.advance(const Duration(seconds: 2));
      expect(m.sys, isNotNull, reason: 'one miss keeps the reading');
      await clock.advance(const Duration(seconds: 2));
      expect(m.sys, isNull);
      expect(m.playdownClosed, isFalse, reason: 'not the closed note: just no number');
      fail = false;
      await clock.advance(const Duration(seconds: 2));
      expect(m.sys, isNotNull);
      release();
    });
  });

  group('agents and limits', () {
    final term = {
      'id': 't1',
      'context_size': 200000,
      'context_used': 41200,
      'five_hour': {'used_percentage': 72, 'resets_at': DateTime(2026, 12, 25, 16, 10).millisecondsSinceEpoch ~/ 1000},
      'seven_day': {'used_percentage': 41},
      'cost_usd': .37,
      'updated_at': 1798200000,
    };

    test('no limits rpc: Claude limits from the terminals, Codex hidden', () async {
      port.terminals = ['t1', 't2'];
      port.answers['agent_meters'] = (_) => [term];
      port.answers['agent_providers'] = (_) => [
        {'id': 'claude', 'installed': true, 'connected': true},
      ];
      m = engine();
      final release = m.acquireAgents();
      await settle();
      expect(port.of('agent_meters').single.args, {
        'ids': ['t1', 't2'],
      });
      expect(port.count('limits'), 1);
      expect(m.limitsSupported, isFalse);
      final v = LimitsView.of(m);
      expect(v.fiveHour!.percent, 72);
      expect(v.fiveHour!.resets(clock.now()), 'resets in 2h 10m');
      expect(v.weekly!.percent, 41);
      expect(v.codex, isNull);
      expect(v.note, isNull);
      expect(m.termMeter('t1')!.contextUsed, 41200);

      await clock.advance(const Duration(seconds: 5));
      expect(port.count('agent_meters'), 2);
      await clock.advance(const Duration(seconds: 60));
      expect(port.count('limits'), 1, reason: 'an unsupported rpc is not asked again');
      expect(port.count('agent_providers'), 1, reason: 'asked once');
      release();
    });

    test('limits rpc (S-D11) wins and brings the Codex line', () async {
      port.answers['limits'] = (_) => {
        'claude': {
          'five_hour': {'used_percentage': 50},
          'seven_day': {'used_percentage': 10},
        },
        'codex': {'logged_in': false},
      };
      port.terminals = ['t1'];
      port.answers['agent_meters'] = (_) => [term];
      m = engine();
      m.acquireAgents();
      await settle();
      final v = LimitsView.of(m);
      expect(v.fiveHour!.percent, 50);
      expect(v.codex!.loggedIn, isFalse);
      expect(v.codex!.text, 'Codex · not logged in · ');
      expect(v.loginSupported, isTrue);

      await clock.advance(const Duration(seconds: 60));
      expect(port.count('limits'), 2, reason: 'every 60 s');

      // No S-D12 on this desktop: the line falls back to plain words.
      await expectLater(m.startLogin('codex'), throwsA(isA<MeterError>()));
      expect(LimitsView.of(m).loginSupported, isFalse);
    });

    test('nothing reported: the right note', () async {
      port.answers['agent_providers'] = (_) => [
        {'id': 'claude', 'installed': true, 'connected': false},
      ];
      m = engine();
      expect(LimitsView.of(m).note, MeterTexts.limitsWaiting);
      m.acquireAgents();
      await settle();
      expect(port.count('agent_meters'), 0, reason: 'no terminal, no call');
      expect(LimitsView.of(m).note, MeterTexts.limitsNotConnected);
    });

    test('a quick reopen reuses a limits reading younger than 10 s; an older one is read again', () async {
      port.answers['limits'] = (_) => {'claude': {'five_hour': {'used_percentage': 5}}};
      m = engine();
      var r = m.acquireAgents();
      await settle();
      r();
      await clock.advance(const Duration(seconds: 5));
      r = m.acquireAgents();
      await settle();
      expect(port.count('limits'), 1, reason: 'a 5 s old reading is still good');
      r();
      await clock.advance(const Duration(seconds: 15));
      m.acquireAgents();
      await settle();
      expect(port.count('limits'), 2, reason: 'a 20 s old reading is read again on reopen (W5A-4)');
    });

    test('after agent_login, limits is read again within seconds (W5A-4)', () async {
      var logged = false;
      port.answers['limits'] = (_) => {
        'codex': logged
            ? {
                'logged_in': true,
                'five_hour': {'used_percentage': 18},
                'seven_day': {'used_percentage': 9},
              }
            : {'logged_in': false},
      };
      port.answers['agent_login'] = (_) => null;
      m = engine();
      m.acquireAgents();
      await settle();
      expect(port.count('limits'), 1);
      expect(LimitsView.of(m).codex!.loggedIn, isFalse);

      await m.startLogin('codex');
      expect(port.of('agent_login').single.args, {'provider': 'codex'});
      logged = true; // the person finished the login in the terminal
      await clock.advance(const Duration(seconds: 8));
      expect(port.count('limits'), 2, reason: 'not the 60 s period');
      expect(LimitsView.of(m).codex!.loggedIn, isTrue);
      expect(LimitsView.of(m).codex!.text, contains('18%'));
      await clock.advance(const Duration(seconds: 32));
      expect(port.count('limits'), 4, reason: 'again at 20 s and 40 s');
      await clock.advance(const Duration(seconds: 20));
      expect(port.count('limits'), 5, reason: 'then the 60 s period');
    });

    test('a login started with the view closed: the next open reads limits at once', () async {
      port.answers['limits'] = (_) => {'codex': {'logged_in': false}};
      port.answers['agent_login'] = (_) => null;
      m = engine();
      final r = m.acquireAgents();
      await settle();
      await m.startLogin('codex');
      r();
      await clock.advance(const Duration(seconds: 4));
      expect(port.count('limits'), 1, reason: 'no view, no read');
      m.acquireAgents();
      await settle();
      expect(port.count('limits'), 2, reason: 'young reading, but a login was started since');
      await clock.advance(const Duration(seconds: 40));
      expect(port.count('limits'), 5, reason: 'the 8, 20 and 40 s follow-ups run once the view is open again');
    });
  });
}

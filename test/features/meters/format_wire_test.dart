// Wire parsing and formatting of the meters (MET-1…3).

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/meters/data/meter_format.dart';
import 'package:playdown_mobile/features/meters/data/meter_providers.dart';
import 'package:playdown_mobile/features/meters/data/meter_wire.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart' show WorkflowProgress;

const gib = 1024 * 1024 * 1024;

void main() {
  group('wire', () {
    test('sys_sample: null first CPU, pressure only when known', () {
      final s = SysSample.fromJson({'cpu_busy': null, 'cores': 10, 'mem_total': 32 * gib, 'mem_used': 21 * gib, 'pressure': null})!;
      expect(s.cpuBusy, isNull);
      expect(s.cores, 10);
      expect(s.memShare, closeTo(21 / 32, 1e-9));
      expect(s.pressure, isNull);
      final t = SysSample.fromJson({'cpu_busy': 1.7, 'cores': 8, 'pressure': 'warn'})!;
      expect(t.cpuBusy, 1.0, reason: 'clamped');
      expect(t.memShare, isNull);
      expect(t.pressure, 'warn');
      expect(SysSample.fromJson('x'), isNull);
    });

    test('top_processes rows, label and unsupported', () {
      final p = TopProcs.fromJson({
        'supported': true,
        'rows': [
          {'pid': 4312, 'started': 1700000000, 'name': 'node', 'app': 'pnpm dev', 'cpu': 2.48, 'mem': 640 << 20, 'own': false},
          {'pid': 9, 'started': 1, 'name': 'Google Chrome Helper', 'app': 'Google Chrome', 'cpu': null, 'mem': 1, 'own': false},
          {'pid': 7, 'name': 'Playdown', 'own': true},
          {'name': 'no pid'},
        ],
      })!;
      expect(p.supported, isTrue);
      expect(p.rows, hasLength(3));
      expect(p.rows[0].label, 'node · pnpm dev');
      expect(p.rows[0].key, '4312:1700000000');
      expect(p.rows[1].label, 'Google Chrome Helper', reason: 'the name already starts with the app');
      expect(p.rows[1].cpu, isNull);
      expect(p.rows[2].own, isTrue);
      expect(p.rows[0].toKillArgs(force: true), {'pid': 4312, 'started': 1700000000, 'force': true});
      expect(TopProcs.fromJson({'supported': false, 'rows': []})!.supported, isFalse);
    });

    test('agent_meters rows and limit windows', () {
      final rows = TermMeter.listFromJson([
        {
          'id': 't1',
          'context_size': 200000,
          'context_used': 41200,
          'five_hour': {'used_percentage': 72.4, 'resets_at': 1798207200},
          'seven_day': {'used_percentage': 41, 'resets_at': null},
          'cost_usd': 0.37,
          'updated_at': 1798200000,
        },
        {'id': 't2', 'context_size': 0},
        'junk',
      ]);
      expect(rows, hasLength(2));
      expect(rows[0].fiveHour!.percent, 72);
      expect(rows[0].fiveHour!.resetsAt, DateTime.fromMillisecondsSinceEpoch(1798207200 * 1000));
      expect(rows[0].sevenDay!.resetsAt, isNull);
      expect(rows[0].hasLimits, isTrue);
      expect(rows[1].contextSize, isNull, reason: '0 = unknown');
      expect(rows[1].hasLimits, isFalse);
    });

    test('limits (S-D11): claude + codex, lenient window names', () {
      final l = LimitsReading.fromJson({
        'claude': {
          'five_hour': {'used_percentage': 72, 'resets_at': 1798207200000},
          'seven_day': {'used': 0.41},
        },
        'codex': {'logged_in': false},
      })!;
      expect(l.hasClaude, isTrue);
      expect(l.claudeFiveHour!.resetsAt, DateTime.fromMillisecondsSinceEpoch(1798207200000), reason: 'ms accepted');
      expect(l.claudeSevenDay!.percent, 41);
      expect(l.codex!.loggedIn, isFalse);
      expect(LimitsReading.fromJson({'claude': null})!.hasClaude, isFalse);
    });

    test('agent_providers', () {
      final p = AgentProvider.listFromJson([
        {'id': 'claude', 'installed': true, 'logged_in': true, 'connected': false},
      ]);
      expect(p.single.connected, isFalse);
      expect(p.single.installed, isTrue);
    });
  });

  group('format', () {
    test('rings', () {
      expect(sharePercent(.234), 23);
      expect(sharePercent(1.4), 100);
      expect(coresLine(10), '10 cores');
      expect(coresLine(1), '1 core');
      expect(ramLine(25 * gib, 32 * gib), '25.0 / 32 GiB');
      expect(ramLine((21.04 * gib).round(), 32 * gib), '21.0 / 32 GiB');
      expect(ramLine(gib, (15.5 * gib).round()), '1.0 / 15.5 GiB');
      expect(ramLine(null, 32 * gib), meterNa);
      expect(levelWord(23), 'Normal');
      expect(levelWord(78), 'Busy');
      expect(levelWord(91), 'High');
    });

    test('session numbers', () {
      expect(formatTokens(950), '950');
      expect(formatTokens(41234), '41.2k');
      expect(formatTokens(240000), '240k');
      expect(formatTokens(3400000), '3.4M');
      expect(formatTokens(null), meterNa);
      expect(formatCost(.42), r'$0.42');
      expect(formatCost(.371), r'$0.37');
      expect(formatCost(null), meterNa);
      expect(formatRunning(const Duration(seconds: 45)), '45s');
      expect(formatRunning(const Duration(minutes: 12)), '12m');
      expect(formatRunning(const Duration(hours: 1, minutes: 2)), '1h 2m');
      expect(formatRunning(const Duration(days: 2, hours: 3)), '2d 3h');
    });

    test('resets in', () {
      final now = DateTime(2026, 12, 25, 14);
      expect(resetsIn(now.add(const Duration(hours: 2, minutes: 10)), now), 'resets in 2h 10m');
      expect(resetsIn(now.add(const Duration(minutes: 45)), now), 'resets in 45m');
      expect(resetsIn(now.subtract(const Duration(minutes: 5)), now), 'resets in 0m');
      expect(resetsIn(null, now), isNull);
    });

    test('process percent: CPU over the cores, RAM over the total', () {
      const sys = SysSample(cpuBusy: .3, cores: 10, memTotal: 32 * gib, memUsed: 20 * gib);
      const r = ProcRow(pid: 1, started: 1, name: 'node', cpu: 6.2, mem: 8 * gib);
      expect(processPercent(r, 'cpu', sys), 62);
      expect(processPercent(r, 'mem', sys), 25);
      expect(processPercent(const ProcRow(pid: 1, started: 1, name: 'x'), 'cpu', sys), isNull);
      expect(processPercent(const ProcRow(pid: 1, started: 1, name: 'x', cpu: .12), 'cpu', null), 12);
    });

    test('agents line from meta', () {
      expect(agentsLine(null), isNull);
      expect(agentsLine({'wfs': [], 'bg': []}), isNull);
      expect(
        agentsLine({
          'wfs': [
            {
              'ag': [for (var i = 0; i < 9; i++) ['a$i', '']],
            },
          ],
        }),
        '9 agents running in the workflow',
      );
      expect(
        agentsLine({
          'wfs': [
            {'ag': [['a', '']]},
            {'ag': [['b', '']]},
          ],
          'bg': [
            {'k': 'agent'},
            {'k': 'cmd'},
          ],
        }),
        '2 agents running in 2 workflows · 1 agent running in the background',
      );
    });
  });

  group('session meter view', () {
    final now = DateTime(2026, 12, 25, 14);

    test('chat meta without ctx / t0: no context bar, workflow time', () {
      final v = SessionMeterView.chat(
        {'tok': 41200, 'cost': .37},
        workflow: WorkflowProgress(name: 'w', current: 1, of: 3, elapsed: const Duration(minutes: 62), asOf: now),
        now: now,
      );
      expect(v.tokens, '41.2k');
      expect(v.cost, r'$0.37');
      expect(v.contextPercent, isNull);
      expect(v.running(now), '1h 2m');
      expect(v.running(now.add(const Duration(minutes: 3))), '1h 5m');
      expect(v.agentsLine, isNull);
      expect(v.shortLine, r'41.2k · $0.37');
    });

    test('chat meta with S-D10 ctx / t0', () {
      final t0 = now.subtract(const Duration(minutes: 30)).millisecondsSinceEpoch;
      final v = SessionMeterView.chat({'tok': 136000, 'cost': 1.2, 'ctx': 200000, 't0': t0}, now: now);
      expect(v.contextPercent, 68);
      expect(v.running(now), '30m');
    });

    test('meta missing: n/a, never 0', () {
      final v = SessionMeterView.chat(null, now: now);
      expect(v.tokens, meterNa);
      expect(v.cost, meterNa);
      expect(v.running(now), meterNa);
    });

    test('terminal status line', () {
      final v = SessionMeterView.terminal(
        const TermMeter(id: 't1', contextSize: 200000, contextUsed: 170000, costUsd: .5),
        now: now,
      );
      expect(v.tokens, '170k');
      expect(v.contextPercent, 85);
      expect(v.cost, r'$0.50');
      expect(SessionMeterView.terminal(null).tokens, meterNa);
    });

    test('mock numbers are the design\'s', () {
      final v = SessionMeterView.fromMock();
      expect(v.tokens, '240k');
      expect(v.running(now), '1h 2m');
      expect(v.contextPercent, 68);
      expect(v.agentsLine, '9 agents running in the workflow');
    });
  });
}

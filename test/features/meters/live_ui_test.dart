// Live meters on screen (fake computer): P7b tab (rings, limits, processes,
// sort, two-step stop + Force, view-only, polling stops on leave), P5b
// (chat meta, terminal), T4 panel, and the P6 / T5 card numbers.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/offline/offline_store.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkError;
import 'package:playdown_mobile/data/sync/clock.dart';
import 'package:playdown_mobile/features/computers/ui/computer_view.dart';
import 'package:playdown_mobile/features/computers/ui/providers.dart' show computerViewsProvider;
import 'package:playdown_mobile/features/meters/meters.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart';
import 'package:playdown_mobile/features/sessions/data/providers.dart' show liveSessionProvider;
import 'package:playdown_mobile/ui/chrome/chrome.dart' show PdMeterBar, PdSegmented;

import 'fakes.dart';

const gib = 1024 * 1024 * 1024;

FakeMeterPort fakeComputer() {
  var n = 0;
  return FakeMeterPort(
    answers: {
      'sys_sample': (_) => {
        'cpu_busy': n++ == 0 ? null : .37,
        'cores': 10,
        'mem_total': 32 * gib,
        'mem_used': 21 * gib,
        'pressure': 'normal',
      },
      'top_processes': (a) => {
        'supported': true,
        'rows': [
          {'pid': 4312, 'started': 1, 'name': 'node', 'app': 'pnpm dev', 'cpu': 6.2, 'mem': 1 * gib, 'own': false},
          {'pid': 77, 'started': 2, 'name': 'claude', 'cpu': 1.2, 'mem': 3 * gib, 'own': false},
          {'pid': 5, 'started': 3, 'name': 'Playdown', 'cpu': .9, 'mem': 2 * gib, 'own': true},
        ],
      },
      'kill_process': (_) => null,
      'agent_meters': (_) => [
        {
          'id': 't1',
          'context_size': 200000,
          'context_used': 170000,
          'cost_usd': .5,
          'five_hour': {'used_percentage': 72, 'resets_at': DateTime.now().add(const Duration(hours: 2, minutes: 10, seconds: 20)).millisecondsSinceEpoch ~/ 1000},
          'seven_day': {'used_percentage': 41},
          'updated_at': 1798200000,
        },
      ],
    },
    terminals: ['t1'],
  );
}

ComputerView view({String id = 'A', bool online = true, bool viewOnly = false}) => ComputerView(
  id: id,
  name: 'Mac $id',
  computerName: 'Mac $id',
  phase: online ? LinkPhase.online : LinkPhase.offline,
  viewOnly: viewOnly,
  statusLine: online ? 'Connected' : 'Offline',
  shortStatus: '',
  detailLine: '',
);

/// Time as the widget tests' fake clock moves it (pump).
class TesterClock extends SyncClock {
  const TesterClock(this.tester);

  final WidgetTester tester;

  @override
  DateTime now() => tester.binding.clock.now();
}

List<Override> live(FakeMeterPort port, {List<Override> extra = const [], WidgetTester? tester}) => [
  metersLiveProvider.overrideWithValue(true),
  if (tester != null) meterClockProvider.overrideWithValue(TesterClock(tester)),
  meterPortProvider.overrideWithValue(port),
  meterVisibleProvider.overrideWithValue(ValueNotifier(true)),
  ...extra,
];

Widget app(Widget home, List<Override> overrides) => ProviderScope(
  key: UniqueKey(),
  overrides: overrides,
  child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildPdTheme(), home: Scaffold(body: home)),
);

Future<void> big(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// "Top processes" is closed at first.
Future<void> openProcesses(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('processes-toggle')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

Finder stopOf(String name) =>
    find.descendant(of: find.ancestor(of: find.text(name), matching: find.byType(Row)).first, matching: find.byIcon(PdIcons.close));

void main() {
  group('P7b live tab', () {
    testWidgets('rings, limits from the terminals, processes', (tester) async {
      await big(tester);
      final port = fakeComputer();
      await tester.pumpWidget(app(ComputerMetersTab(computer: view()), live(port)));
      await tester.pump();
      expect(find.text('n/a'), findsOneWidget, reason: 'first CPU reading is null');
      expect(find.text('66%'), findsOneWidget);
      expect(find.text('21.0 / 32 GiB'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('37%'), findsOneWidget);
      expect(find.text('10 cores'), findsOneWidget);
      expect(find.text('Normal'), findsOneWidget);
      expect(find.text('Busy'), findsOneWidget);

      expect(find.textContaining('72% · resets in 2h 10m'), findsOneWidget);
      expect(find.text('41%'), findsOneWidget);
      expect(find.textContaining('Codex'), findsNothing, reason: 'no limits rpc: Codex hidden');

      expect(find.text('node · pnpm dev'), findsNothing, reason: 'closed at first');
      expect(port.count('top_processes'), 0, reason: 'and not read');
      await openProcesses(tester);
      expect(find.text('node · pnpm dev'), findsOneWidget);
      expect(find.text('62%'), findsOneWidget);
      expect(port.of('top_processes').first.args, {'by': 'cpu', 'limit': 10});
    });

    testWidgets('the switch says CPU or RAM; RAM re-reads by mem and is remembered', (tester) async {
      await big(tester);
      final port = fakeComputer();
      final asked = port.answers['top_processes']!;
      port.answers['top_processes'] = (a) {
        final j = asked(a)! as Map;
        return {...j, 'rows': a['by'] == 'mem' ? (j['rows'] as List).reversed.toList() : j['rows']};
      };
      final prefs = MemoryPrefsStore();
      await tester.pumpWidget(
        app(ComputerMetersTab(computer: view()), live(port, extra: [prefsStoreProvider.overrideWithValue(prefs)])),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await openProcesses(tester);
      PdSegmented by() => tester.widget(find.byKey(const ValueKey('processes-by')));
      expect(by().selected, 0);
      final segment = find.descendant(of: find.byKey(const ValueKey('processes-by')), matching: find.text('RAM'));
      await tester.tap(segment);
      await tester.pump(const Duration(milliseconds: 200));
      expect(by().selected, 1);
      expect(port.of('top_processes').last.args, {'by': 'mem', 'limit': 10});
      expect(prefs.get(MeterPrefs.procsBy), 'mem');
      expect(find.text('claude'), findsOneWidget);
      expect(find.text('9%'), findsOneWidget, reason: '3 of 32 GiB');
      // Sorted at once, before the computer's answer. Rows slide: claude (3 GiB) is above node (1 GiB) now.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(find.text('claude')).dy, lessThan(tester.getTopLeft(find.text('node · pnpm dev')).dy));

      // Closed again: no more reads.
      await tester.tap(find.byKey(const ValueKey('processes-toggle')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      final n = port.count('top_processes');
      await tester.pump(const Duration(seconds: 7));
      expect(port.count('top_processes'), n);
    });

    testWidgets('✕ asks it to quit at once; still there: the next ✕ force quits', (tester) async {
      await big(tester);
      final port = fakeComputer();
      await tester.pumpWidget(app(ComputerMetersTab(computer: view()), live(port, tester: tester)));
      await tester.pump(const Duration(milliseconds: 400));
      await openProcesses(tester);

      // At the far right of its row, after the number.
      expect(tester.getCenter(stopOf('node · pnpm dev')).dx, greaterThan(tester.getCenter(find.text('62%')).dx));
      await tester.tap(stopOf('node · pnpm dev'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(port.of('kill_process').single.args, {'pid': 4312, 'started': 1, 'force': false});
      expect(find.text('Asked node to quit.'), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.text(MeterTexts.stillRunning('node')), findsOneWidget);
      await tester.tap(stopOf('node · pnpm dev'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(port.of('kill_process').last.args['force'], isTrue);
      expect(find.text('Force quit node.'), findsOneWidget);

      // An error shows the computer's words.
      port.answers['kill_process'] = (_) => throw const LinkError('the process has already ended');
      await tester.tap(stopOf('claude'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('The process has already ended.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('The process has already ended.'), findsNothing, reason: 'the line clears itself');
    });

    testWidgets('a new reading moves the ring there; nothing goes away in between', (tester) async {
      await big(tester);
      final port = fakeComputer();
      await tester.pumpWidget(app(ComputerMetersTab(computer: view()), live(port)));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
      port.answers['sys_sample'] = (_) => {'cpu_busy': .9, 'cores': 10, 'mem_total': 32 * gib, 'mem_used': 21 * gib, 'pressure': 'normal'};
      double width() => tester.widget<FractionallySizedBox>(find.descendant(of: find.byType(PdMeterBar).first, matching: find.byType(FractionallySizedBox))).widthFactor!;
      expect(width(), closeTo(.72, .001));
      port.answers['limits'] = (_) => {'claude': {'five_hour': {'used_percentage': 92}}};
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('n/a'), findsNothing);
      expect(find.text('90%'), findsOneWidget);
      // A computer that starts over with a CPU share of null keeps the number.
      port.answers['sys_sample'] = (_) => {'cpu_busy': null, 'cores': 10, 'mem_total': 32 * gib, 'mem_used': 21 * gib, 'pressure': 'normal'};
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('90%'), findsOneWidget);
      expect(find.text('n/a'), findsNothing);
    });

    testWidgets('Playdown itself and a view-only device: no stop', (tester) async {
      await big(tester);
      final port = fakeComputer();
      await tester.pumpWidget(app(ComputerMetersTab(computer: view()), live(port)));
      await tester.pump(const Duration(milliseconds: 400));
      await openProcesses(tester);
      expect(stopOf('Playdown'), findsNothing);
      expect(stopOf('claude'), findsOneWidget);

      await tester.pumpWidget(app(ComputerMetersTab(computer: view(viewOnly: true)), live(port)));
      await tester.pump(const Duration(milliseconds: 400));
      await openProcesses(tester);
      expect(find.text('node · pnpm dev'), findsOneWidget);
      expect(find.byIcon(PdIcons.close), findsNothing);
    });

    testWidgets('unsupported processes and an offline computer', (tester) async {
      await big(tester);
      final port = fakeComputer()..answers['top_processes'] = (_) => {'supported': false, 'rows': []};
      await tester.pumpWidget(app(ComputerMetersTab(computer: view()), live(port)));
      await tester.pump(const Duration(milliseconds: 400));
      await openProcesses(tester);
      expect(find.text(MeterTexts.macOsOnly), findsOneWidget);

      // Never read on this device.
      await tester.pumpWidget(app(ComputerMetersTab(computer: view(online: false)), live(fakeComputer()..isOnline = false)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(ComputerTexts.noMeters), findsOneWidget);
    });

    testWidgets('goes offline: the last readings stay, no stop; also after a restart', (tester) async {
      await big(tester);
      final store = MemoryOfflineStore();
      final kept = [offlineStoreProvider.overrideWithValue(store)];
      final port = fakeComputer();
      await tester.pumpWidget(app(ComputerMetersTab(computer: view()), live(port, extra: kept)));
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('37%'), findsOneWidget);
      await openProcesses(tester);
      port.setOnline(false);
      await tester.pump(const Duration(milliseconds: 100));

      for (final p in [port, fakeComputer()..isOnline = false]) {
        await tester.pumpWidget(app(ComputerMetersTab(computer: view(online: false)), live(p, extra: kept)));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('37%'), findsOneWidget);
        expect(find.text('66%'), findsOneWidget);
        expect(find.textContaining('72% · '), findsOneWidget, reason: 'Claude limits');
        expect(find.text('41%'), findsOneWidget);
        await openProcesses(tester);
        expect(find.text('node · pnpm dev'), findsOneWidget);
        expect(find.byIcon(PdIcons.close), findsNothing);
      }
    });

    testWidgets('leaving the tab stops the polling', (tester) async {
      await big(tester);
      final port = fakeComputer();
      final show = ValueNotifier(true);
      await tester.pumpWidget(
        app(
          ValueListenableBuilder<bool>(
            valueListenable: show,
            builder: (_, on, _) => on ? ComputerMetersTab(computer: view()) : const SizedBox(),
          ),
          live(port),
        ),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(port.count('sys_sample'), greaterThan(2));
      show.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final n = port.calls.length;
      await tester.pump(const Duration(seconds: 10));
      expect(port.calls.length, n, reason: 'no reads once nothing shows the meters');
    });

    testWidgets('limits rpc: Codex line, Log in falls back on an older desktop', (tester) async {
      await big(tester);
      final port = fakeComputer()
        ..answers['limits'] = (_) => {
          'claude': {
            'five_hour': {'used_percentage': 50},
            'seven_day': {'used_percentage': 12},
          },
          'codex': {'logged_in': false},
        };
      await tester.pumpWidget(app(ComputerMetersTab(computer: view()), live(port)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('Codex · not logged in · '), findsOneWidget);
      await tester.tap(find.text('Log in'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(port.of('agent_login').single.args, {'provider': 'codex'});
      expect(find.text('Log in'), findsNothing);
      expect(find.textContaining(MeterTexts.logInOnComputer), findsOneWidget);
    });
  });

  group('P5b live', () {
    LiveSession session(String id, {required bool chat}) => LiveSession(
      key: SessionKey('A', id),
      label: chat ? 'Wave chat' : 'zsh',
      rawStatus: 'working',
      chat: chat,
      ws: 'win-1',
      computerName: 'Mac A',
    );

    testWidgets('chat: tokens, cost, context with ctx, agents line, rings, limits', (tester) async {
      await big(tester);
      final port = fakeComputer();
      final t0 = DateTime.now().subtract(const Duration(hours: 1, minutes: 2, seconds: 5)).millisecondsSinceEpoch;
      await tester.pumpWidget(
        app(
          const P5bLiveScreen(computerId: 'A', sessionId: 'c1'),
          live(
            port,
            extra: [
              liveSessionProvider.overrideWith((ref, k) => k.id == 'c1' ? session('c1', chat: true) : null),
              sessionMetaProvider.overrideWith(
                (ref, k) => {
                  'tok': 136000,
                  'cost': .42,
                  'ctx': 200000,
                  't0': t0,
                  'wfs': [
                    {
                      'ag': [
                        ['a', ''],
                        ['b', ''],
                      ],
                    },
                  ],
                },
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Wave chat · Mac A'), findsOneWidget);
      expect(find.text('136k'), findsOneWidget);
      expect(find.text(r'$0.42'), findsOneWidget);
      expect(find.text('1h 2m'), findsOneWidget);
      expect(find.text('68%'), findsOneWidget);
      expect(find.text('2 agents running in the workflow'), findsOneWidget);
      expect(find.text('37%'), findsOneWidget, reason: 'computer CPU ring');
      expect(find.textContaining('72% · resets in'), findsOneWidget);
    });

    testWidgets('chat without ctx: no context bar; terminal: its status line', (tester) async {
      await big(tester);
      await tester.pumpWidget(
        app(
          const P5bLiveScreen(computerId: 'A', sessionId: 'c1'),
          live(
            fakeComputer(),
            extra: [
              liveSessionProvider.overrideWith((ref, k) => session(k.id, chat: true)),
              sessionMetaProvider.overrideWith((ref, k) => {'tok': 41200, 'cost': .37}),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('41.2k'), findsOneWidget);
      expect(find.text('Context used'), findsNothing);

      await tester.pumpWidget(
        app(
          const P5bLiveScreen(computerId: 'A', sessionId: 't1'),
          live(fakeComputer(), extra: [liveSessionProvider.overrideWith((ref, k) => session(k.id, chat: false))]),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('170k'), findsOneWidget);
      expect(find.text(r'$0.50'), findsOneWidget);
      expect(find.text('85%'), findsOneWidget);
    });

    testWidgets('session not listed', (tester) async {
      await big(tester);
      await tester.pumpWidget(
        app(
          const P5bLiveScreen(computerId: 'A', sessionId: 'gone'),
          live(fakeComputer(), extra: [liveSessionProvider.overrideWith((ref, k) => null)]),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(MeterTexts.sessionGone), findsOneWidget);
    });
  });

  testWidgets('T4 panel live: header, session in front, limits, processes', (tester) async {
    await big(tester);
    await tester.pumpWidget(
      app(
        const SizedBox(width: 240, child: LiveMetersPanel(computerId: 'A', sessionId: 't1')),
        live(
          fakeComputer(),
          extra: [
            liveSessionProvider.overrideWith(
              (ref, k) => LiveSession(key: k, label: 'zsh', rawStatus: 'idle', chat: false, ws: 'w', computerName: 'Mac A'),
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('METERS'), findsOneWidget, reason: 'computer name unknown in this test');
    expect(find.text(r'170k · $0.50'), findsOneWidget);
    expect(find.text('85%'), findsOneWidget);
    expect(find.text('72%'), findsOneWidget);
    expect(find.textContaining('weekly 41%'), findsOneWidget);
    // CPU / RAM, then the processes, then the session.
    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(y('CPU'), lessThan(y('Top processes')));
    expect(y('Top processes'), lessThan(y('This session')));
    await openProcesses(tester);
    expect(find.text('node · pnpm dev'), findsOneWidget);
    expect(find.text('Playdown'), findsOneWidget, reason: 'all rows live (up to 10)');
  });

  test('P6 / T5 cards: CPU / RAM; an offline computer has its last reading and is not asked', () async {
    final clock = FakeMeterClock();
    final port = fakeComputer()..away.add('B');
    final store = MemoryOfflineStore();
    await store.put('B', OfflineKeys.meters, {
      'sys': [
        {'cpu_busy': .12, 'cores': 8, 'mem_total': 16 * gib, 'mem_used': 8 * gib, 'pressure': 'normal'},
        DateTime(2026, 12, 25, 13).millisecondsSinceEpoch,
      ],
    });
    final c = ProviderContainer(
      overrides: [
        ...live(port),
        offlineStoreProvider.overrideWithValue(store),
        meterClockProvider.overrideWithValue(clock),
        computerViewsProvider.overrideWithValue([view(), view(id: 'B', online: false)]),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(meteredComputerViewsProvider, (_, _) {});
    await settle();
    var l = sub.read();
    expect(l[0].cpu, isNull, reason: 'first CPU reading is null: the card waits for both');
    await clock.advance(const Duration(milliseconds: 400));
    l = c.read(meteredComputerViewsProvider);
    expect(l[0].cpu, 37);
    expect(l[0].ram, 66);
    expect(l[0].cores, '10 cores');
    expect(l[0].ramUsed, '21.0 / 32 GiB');
    expect(l[1].cpu, 12);
    expect(l[1].ram, 50);
    expect(port.calls.every((x) => x.computer == 'A'), isTrue, reason: 'offline computer not asked');
    sub.close();
    await settle();
    final n = port.calls.length;
    await clock.advance(const Duration(seconds: 10));
    expect(port.calls.length, n, reason: 'lease released with the screen');
  });

  group('Playdown closed on a connected computer (W5V-1)', () {
    FakeMeterPort closable(bool Function() closed) {
      final base = fakeComputer();
      final sys = base.answers['sys_sample']!, top = base.answers['top_processes']!;
      return base
        ..answers['sys_sample'] = ((a) => closed() ? throw LinkError('Playdown is not running') : sys(a))
        ..answers['top_processes'] = ((a) => closed() ? throw LinkError('Playdown is not running') : top(a));
    }

    testWidgets('P7b: rings and processes give way to the note, then come back', (tester) async {
      await big(tester);
      var closed = false;
      final port = closable(() => closed);
      await tester.pumpWidget(app(ComputerMetersTab(computer: view()), live(port, tester: tester)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('37%'), findsOneWidget);
      await openProcesses(tester);
      expect(find.text('node · pnpm dev'), findsOneWidget);

      closed = true;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.text('37%'), findsNothing, reason: 'no frozen CPU');
      expect(find.text('66%'), findsNothing, reason: 'no frozen RAM');
      expect(find.text('node · pnpm dev'), findsNothing);
      expect(find.text(MeterTexts.playdownClosed('Mac A')), findsNWidgets(2));

      closed = false;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.text(MeterTexts.playdownClosed('Mac A')), findsNothing);
      expect(find.text('66%'), findsOneWidget);
      expect(find.text('node · pnpm dev'), findsOneWidget);
    });

    testWidgets('P5b computer card and T4 panel: the note instead of frozen rings', (tester) async {
      await big(tester);
      final port = closable(() => true);
      await tester.pumpWidget(
        app(
          const P5bLiveScreen(computerId: 'A', sessionId: 'gone'),
          live(port, tester: tester, extra: [liveSessionProvider.overrideWith((ref, k) => null)]),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Playdown is closed on'), findsOneWidget);
      expect(find.text('n/a'), findsNothing, reason: 'no rings at all');

      await tester.pumpWidget(
        app(
          const SizedBox(width: 240, child: LiveMetersPanel(computerId: 'A', sessionId: 't1')),
          live(closable(() => true), tester: tester, extra: [liveSessionProvider.overrideWith((ref, k) => null)]),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await openProcesses(tester);
      expect(find.text(MeterTexts.playdownClosed('')), findsNWidgets(2), reason: 'CPU / RAM card and processes');
      expect(find.text('n/a'), findsNothing);
    });

    test('P6 / T5 cards: CPU / RAM hidden while Playdown is closed', () async {
      final clock = FakeMeterClock();
      var closed = false;
      final port = closable(() => closed);
      final c = ProviderContainer(
        overrides: [...live(port), meterClockProvider.overrideWithValue(clock), computerViewsProvider.overrideWithValue([view()])],
      );
      addTearDown(c.dispose);
      final sub = c.listen(meteredComputerViewsProvider, (_, _) {});
      await settle();
      await clock.advance(const Duration(milliseconds: 400));
      expect(c.read(meteredComputerViewsProvider)[0].cpu, 37);
      closed = true;
      await clock.advance(const Duration(seconds: 2));
      expect(c.read(meteredComputerViewsProvider)[0].cpu, isNull);
      expect(c.read(meteredComputerViewsProvider)[0].ram, isNull);
      sub.close();
    });
  });

  test('mock mode: the design numbers, no reads', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(computerSysProvider('macbook')).cpu, 23);
    expect(c.read(computerSysProvider('macbook')).ramUsed, '25.0 / 32 GiB');
    expect(c.read(computerLimitsProvider('macbook')).fiveHour!.resets(DateTime.now()), 'resets in 2h 10m');
    expect(c.read(computerProcessesProvider('macbook')).rows.first.name, 'node · pnpm dev');
    expect(c.read(sessionMeterViewProvider(const SessionKey('macbook', 'x'))).tokens, '240k');
  });

  test('a debug check that SysView equality filters same readings', () {
    expect(const SysView(online: true, cpu: 1), const SysView(online: true, cpu: 1));
    expect(kDebugMode, isTrue);
  });
}

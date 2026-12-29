// What the app notes about itself, and the page that draws it.

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/deps.dart';
import 'package:playdown_mobile/app/di/scope.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/features/housekeeping/device.dart';
import 'package:playdown_mobile/features/usage/data/usage_log.dart';
import 'package:playdown_mobile/features/usage/data/usage_recorder.dart';
import 'package:playdown_mobile/features/usage/data/usage_view.dart';
import 'package:playdown_mobile/features/usage/ui/usage_chart.dart';
import 'package:playdown_mobile/features/usage/ui/usage_cubit.dart';
import 'package:playdown_mobile/features/usage/ui/usage_page.dart';

import '../../data/support.dart';

class _Device implements HousekeepingDevice {
  Map<String, int>? now = {'cpu': 500, 'up': 3600000, 'mem': 100 << 20, 'rx': 1000, 'tx': 100};
  int asked = 0;

  void use({int cpu = 0, int rx = 0, int tx = 0}) =>
      now = {...now!, 'cpu': now!['cpu']! + cpu, 'rx': now!['rx']! + rx, 'tx': now!['tx']! + tx};

  @override
  Future<Map<String, int>?> usage() async {
    asked++;
    return now;
  }

  @override
  Future<bool> clearWebCache() async => false;
  @override
  Future<int?> free() async => null;
  @override
  Future<int?> ram() async => null;
  @override
  Future<int?> used() async => null;
}

/// Keeps the lines in memory: no files inside a widget test.
class _Log implements UsageLog {
  final rows = <UsageRow>[];
  int writes = 0;

  @override
  Directory get dir => throw UnimplementedError();
  @override
  Future<void> add(List<UsageRow> r) async {
    if (r.isNotEmpty) writes++;
    rows.addAll(r);
  }

  @override
  Future<void> prune(DateTime now) async {}
  @override
  Future<List<UsageRow>> since(DateTime from) async => [
    for (final r in rows)
      if (r.end > from.millisecondsSinceEpoch) r,
  ];
}

UsageRow _row(DateTime end, Duration length, {bool front = true, int cpu = 0, int mem = 0, int? rx, int? tx}) => UsageRow(
  end: end.millisecondsSinceEpoch,
  length: length.inMilliseconds,
  front: front,
  cpu: cpu,
  mem: mem,
  rx: rx,
  tx: tx,
);

void main() {
  final t0 = DateTime(2026, 12, 28, 14, 0, 30);

  group('the log', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('usage'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('keeps lines per day, skips a broken one, deletes days older than a week', () async {
      final log = UsageLog(Directory('${dir.path}/usage'));
      const m = Duration(minutes: 1);
      await log.add([
        _row(t0.subtract(const Duration(days: 9)), m, cpu: 1),
        _row(t0.subtract(const Duration(days: 1)), m, cpu: 2, front: false),
        _row(t0, m, cpu: 3, mem: 5 << 20, rx: 7, tx: 8),
      ]);
      File('${log.dir.path}/2026-12-28.csv').writeAsStringSync('17984', mode: FileMode.append);
      expect(log.dir.listSync(), hasLength(3));
      await log.prune(t0);
      expect(log.dir.listSync(), hasLength(2));
      final all = await log.since(t0.subtract(const Duration(days: 7)));
      expect(all.map((r) => r.cpu), [2, 3]);
      expect((all[0].front, all[0].rx), (false, null));
      expect((all[1].front, all[1].mem, all[1].rx, all[1].tx), (true, 5 << 20, 7, 8));
      expect((await log.since(t0.subtract(const Duration(hours: 1)))).map((r) => r.cpu), [3]);
    });
  });

  group('the recorder', () {
    late _Device dev;
    late _Log log;
    late FakeClock clock;
    late UsageRecorder r;

    Future<void> settle() => pumpEventQueue();
    void life(List<AppLifecycleState> s) => s.forEach(TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged);
    void leave() => life([AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
    void back() => life([AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      dev = _Device();
      log = _Log();
      clock = FakeClock(t0);
      r = UsageRecorder(log, device: dev, clock: clock);
    });
    tearDown(() => r.stop());

    test('on screen: every 30 s, on disk every 5 minutes', () async {
      r.start();
      await settle();
      for (var i = 0; i < 10; i++) {
        dev.use(cpu: 300, rx: 50, tx: 5);
        clock.advance(const Duration(seconds: 30));
        await settle();
        if (i == 8) expect(log.writes, 0);
      }
      expect(log.writes, 1);
      expect(log.rows, hasLength(10));
      expect(log.rows.every((x) => x.front && x.cpu == 300 && x.length == 30000 && x.rx == 50 && x.tx == 5), isTrue);
    });

    test('off screen: no timer; reads when a connection is awake, not for each computer', () async {
      r.start();
      await settle();
      clock.advance(const Duration(seconds: 10));
      dev.use(cpu: 100);
      leave();
      await settle();
      expect(log.rows.single.front, isTrue, reason: 'what was used until then was on screen, and is on disk');
      final n = dev.asked;
      clock.advance(const Duration(minutes: 10));
      await settle();
      expect(dev.asked, n);
      dev.use(cpu: 40);
      r.awake();
      r.awake();
      await settle();
      expect(dev.asked, n + 1);
      clock.advance(const Duration(hours: 2));
      dev.use(cpu: 60);
      back();
      await settle();
      final rows = await r.since(t0);
      expect(rows.map((x) => (x.front, x.cpu, x.length)), [
        (true, 100, 10000),
        (false, 40, 600000),
        (false, 60, 7200000),
      ]);
      r.awake();
      expect(dev.asked, n + 2, reason: 'on screen its own timer does it');
    });

    test('a new process: its start counts; an old one, or counters that go back, begin again', () async {
      dev.now = {'cpu': 900, 'up': 3000, 'mem': 1 << 20, 'rx': 10, 'tx': 10};
      r.start();
      await settle();
      expect((await r.since(t0.subtract(const Duration(minutes: 1)))).map((x) => (x.cpu, x.length, x.rx)), [(900, 3000, 0)]);
      dev.now = {'cpu': 100, 'up': 9000, 'mem': 1 << 20, 'rx': 0, 'tx': 0};
      clock.advance(const Duration(seconds: 30));
      await settle();
      expect(await r.since(t0.subtract(const Duration(minutes: 1))), hasLength(1));
    });

    test('a start under a second: what comes in after it is not lost', () async {
      dev.now = {'cpu': 400, 'up': 700, 'mem': 1 << 20, 'rx': 10, 'tx': 10};
      r.start();
      await settle();
      dev.use(cpu: 200, rx: 5000, tx: 30);
      clock.advance(const Duration(seconds: 30));
      await settle();
      final x = (await r.since(t0)).single;
      expect((x.cpu, x.length, x.rx, x.tx), (600, 30700, 5000, 30));
    });

    test('what the browser passes on inside the phone is not network', () async {
      var own = 0;
      final r2 = UsageRecorder(log, device: dev, clock: clock, inside: () => own)..start();
      addTearDown(r2.stop);
      await settle();
      // 5000 came in for a page, and went on to it over the proxy.
      dev.use(rx: 10000, tx: 5200);
      own = 5000;
      clock.advance(const Duration(seconds: 30));
      await settle();
      final x = (await r2.since(t0)).single;
      expect((x.rx, x.tx), (5000, 200));
    });

    test('nothing answers: nothing is noted', () async {
      dev.now = null;
      r.start();
      clock.advance(const Duration(minutes: 20));
      await settle();
      expect(await r.since(t0.subtract(const Duration(days: 1))), isEmpty);
    });
  });

  group('the view', () {
    test('a reading is shared out over the steps it covers; totals add up', () {
      final now = DateTime(2026, 12, 28, 14, 0, 30);
      final v = UsageView.of(UsageRange.hour, [
        _row(DateTime(2026, 12, 28, 13, 59, 30), const Duration(minutes: 1), cpu: 600, mem: 100, rx: 10, tx: 2),
        _row(now, const Duration(seconds: 30), front: false, cpu: 30, mem: 300, rx: 4, tx: 0),
      ], now);
      expect(v.steps, hasLength(60));
      expect(v.steps.last.end, DateTime(2026, 12, 28, 14, 1));
      expect(v.steps[57].front.cpu, 300);
      expect(v.steps[58].front.cpu, 300);
      expect(v.steps[59].back.cpu, 30);
      expect((v.front.cpu, v.front.percent, v.front.peak, v.front.net), (600, 1.0, 100, 12));
      expect((v.back.percent, v.back.peak), (0.1, 300));
      expect(v.steps.fold(0.0, (n, s) => n + s.front.cpu + s.back.cpu), closeTo(630, .001));
    });

    test('after a long sleep the memory is of the end only; what is before the window is cut off', () {
      final now = DateTime(2026, 12, 28, 14, 0, 30);
      final v = UsageView.of(UsageRange.hour, [_row(now, const Duration(hours: 2), front: false, cpu: 7200, mem: 50)], now);
      expect(v.steps[10].back.peak, 0);
      expect(v.steps.last.back.peak, 50);
      expect(v.back.peak, 50);
      expect(v.back.cpu, closeTo(3570, 1));
      expect(v.network, isFalse);
    });

    test('days: steps begin on whole hours', () {
      final from = UsageView.from(UsageRange.day, DateTime(2026, 12, 28, 14, 10));
      expect(from, DateTime(2026, 12, 27, 14, 30));
    });
  });

  test('texts and axis', () {
    expect([0.0, 50.0, 400.0, 12000.0, 192000.0, 4800000.0, 180000000.0].map(usageTime), [
      '0 s', '< 0.1 s', '0.4 s', '12 s', '3 min 12 s', '1 h 20 min', '2 d 2 h',
    ]);
    expect([0.0, .04, 4.12, 12.4].map(usagePercent), ['0.0%', '< 0.1%', '4.1%', '12%']);
    expect(niceTop(3.2, unit: 60), 5);
    expect(niceTop(45, unit: 60), 60);
    expect(niceTop(240.0 * (1 << 20), unit: 1024), 500.0 * (1 << 20));
    expect(niceTop(0), 1);
  });

  testWidgets('the page: totals, another range, a step picked and let go', (t) async {
    final log = _Log();
    final clock = FakeClock(t0);
    const m = Duration(minutes: 1);
    log.rows.addAll([
      for (var i = 1; i < 20; i++)
        _row(t0.subtract(m * i), m, front: i < 10, cpu: i < 10 ? 2000 : 100, mem: 200 << 20, rx: 1 << 20, tx: 1 << 10),
      _row(t0.subtract(const Duration(hours: 5)), m, cpu: 9000, mem: 300 << 20, rx: 0, tx: 0),
    ]);
    final r = UsageRecorder(log, device: _Device()..now = null, clock: clock);
    await t.pumpWidget(
      DepsScope(
        deps: Deps()
          ..lazy<UsageRecorder>((_) => r)
          ..lazy<UsageCubit>((deps) => UsageCubit(deps.read()), temporary: true),
        child: MaterialApp(theme: buildPdTheme(), home: const Scaffold(body: SingleChildScrollView(child: UsageSection()))),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('On screen 9 min'), findsOneWidget);
    expect(find.text('Background 10 min'), findsOneWidget);
    expect(find.text('On screen: 18 s · 3.3% of a core'), findsOneWidget);
    expect(find.text('On screen: up to 200 MB · average 200 MB'), findsOneWidget);
    expect(find.text('On screen: 9.0 MB received · 9 KB sent'), findsOneWidget);

    final chart = find.byKey(const ValueKey('usage-CPU time'));
    final bars = find.descendant(of: chart, matching: find.byType(CustomPaint)).first;
    final box = t.getRect(bars);
    final at = Offset(box.left + box.width * 57.5 / 60, box.center.dy);
    await t.tapAt(at);
    await t.pump();
    expect(find.text('13:58–13:59: on screen 2 s'), findsOneWidget);
    await t.tapAt(at);
    await t.pump();
    expect(find.textContaining('13:58–13:59'), findsNothing);

    await t.tap(find.text('24 hours'));
    await t.pumpAndSettle();
    expect(find.text('On screen: 27 s · 4.5% of a core'), findsOneWidget);
  });

  testWidgets('nothing noted yet', (t) async {
    final r = UsageRecorder(_Log(), device: _Device()..now = null, clock: FakeClock(t0));
    await t.pumpWidget(
      DepsScope(
        deps: Deps()
          ..lazy<UsageRecorder>((_) => r)
          ..lazy<UsageCubit>((deps) => UsageCubit(deps.read()), temporary: true),
        child: MaterialApp(theme: buildPdTheme(), home: const Scaffold(body: UsageSection())),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text(UsageTexts.empty), findsOneWidget);
  });
}

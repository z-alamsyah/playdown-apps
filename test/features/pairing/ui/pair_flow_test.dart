// The pairing run behind the screens (PAIR-2): stages, save on success,
// error texts, Cancel, Try again. W1-A's session is faked. Owner: W1-D.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/pairing/data/first_load.dart';
import 'package:playdown_mobile/features/pairing/data/pairing.dart';
import 'package:playdown_mobile/features/pairing/data/providers.dart';
import 'package:playdown_mobile/features/pairing/ui/pair_flow.dart';
import 'package:playdown_mobile/platform/device_name.dart';
import 'package:playdown_mobile/platform/platform.dart';

import '../../computers/ui/support.dart';
import '../data/first_load_test.dart' show FakeSource, computer;

void main() {
  late FakeStarter starter;
  late FakeStore store;
  late Directory dir;

  setUp(() {
    starter = FakeStarter();
    store = FakeStore();
    dir = Directory.systemTemp.createTempSync('pd-w1d-');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  ProviderContainer container({bool live = true, FirstLoadSource? load}) {
    final c = ProviderContainer(
      overrides: [
        pairStarterProvider.overrideWithValue(starter.call),
        if (live) ...liveOverrides(store, FakeLinks()),
        pdPlatformProvider.overrideWithValue(_Platform()),
        appSupportDirProvider.overrideWith((ref) async => dir),
        if (load != null) firstLoadProvider.overrideWithValue((_) => FirstLoad(load)),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('connecting → approve → done; the computer is saved with its token', () async {
    final c = container();
    final seen = <String>[];
    c.listen(pairFlowProvider, (_, s) => seen.add(describeStage(s)), fireImmediately: true);
    final run = c.read(pairFlowProvider.notifier).start(addrs: ['10.0.2.2:7499'], code: 'k7q2-9xmf', deviceName: ' Pixel ');
    await pumpEventQueue();
    expect(starter.starts.single.addrs, ['10.0.2.2:7499']);
    expect(starter.starts.single.code, 'k7q2-9xmf');
    expect(starter.starts.single.deviceName, 'Pixel');
    expect(starter.starts.single.platform, 'Android 14');
    starter.last.reaching(['10.0.2.2:7499']);
    await pumpEventQueue();
    starter.last.waiting(confirm: '129724');
    await pumpEventQueue();
    expect(c.read(pairFlowProvider), isA<PairApprove>());
    starter.last.succeed(pairResult());
    await run;
    expect(seen, ['idle', 'connecting 10.0.2.2:7499', 'approve 129724', 'done Mac mini']);
    expect(store.all.single.id, 'dev-1');
    expect(store.all.single.lastAddr, '10.0.2.2:7499');
    expect(store.tokens['dev-1'], 'secret-token');
    // The name is written in the background: under a loaded test run it can
    // land a moment after the flow ends.
    final nameFile = File('${dir.path}/device_name.txt');
    for (var i = 0; i < 100 && !nameFile.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(nameFile.readAsStringSync(), 'Pixel', reason: 'typed name remembered');
  });

  test('a computer answer becomes its text; Try again repeats the attempt', () async {
    final c = container();
    final run = c.read(pairFlowProvider.notifier).start(addrs: ['a:1'], code: 'CODE', deviceName: 'P');
    await pumpEventQueue();
    starter.last.fail(PairError.declined);
    await run;
    final s = c.read(pairFlowProvider);
    expect(s, isA<PairFailed>());
    expect((s as PairFailed).text, const PairError(PairError.declined).text);
    expect(c.read(pairFlowProvider.notifier).canRetry, isTrue);
    final again = c.read(pairFlowProvider.notifier).retry();
    await pumpEventQueue();
    expect(starter.starts.length, 2);
    expect(starter.starts.last.code, 'CODE');
    starter.last.succeed(pairResult(access: 'view'));
    await again;
    expect((c.read(pairFlowProvider) as PairDone).access, 'view');
  });

  test('paired: the first load is part of it, then done with what is missing', () async {
    final source = FakeSource()
      ..set(computer())
      ..fail['chat s1'] = 9;
    final c = container(load: source);
    final seen = <String>[];
    c.listen(pairFlowProvider, (_, s) => seen.add(describeStage(s)));
    final run = c.read(pairFlowProvider.notifier).start(addrs: ['a:1'], code: 'C', deviceName: 'P');
    await pumpEventQueue(times: 1);
    starter.last.succeed(pairResult());
    await run;
    expect(store.all.single.id, 'dev-1', reason: 'saved first: the load goes over its link');
    expect(seen, containsAllInOrder(['preparing 0/0 0/0', 'preparing 2/2 4/4', 'done Mac mini']));
    expect((c.read(pairFlowProvider) as PairDone).missing, 1);
  });

  test("Don't wait: done at once; leaving the screen: it does not come back", () async {
    for (final leave in [false, true]) {
      final source = FakeSource()
        ..set(computer())
        ..silent.add('chat s0');
      final c = container(load: source);
      final flow = c.read(pairFlowProvider.notifier);
      final run = flow.start(addrs: ['a:1'], code: 'C', deviceName: 'P');
      await pumpEventQueue(times: 1);
      starter.last.succeed(pairResult());
      await pumpEventQueue();
      expect(c.read(pairFlowProvider), isA<PairPreparing>());
      leave ? flow.reset() : flow.skipPreparing();
      await run;
      expect(c.read(pairFlowProvider), leave ? isA<PairIdle>() : isA<PairDone>());
      expect(source.asked, contains('chat s3'), reason: 'the rest goes on');
    }
  });

  test('every error code maps to a text (W1-A texts)', () async {
    for (final code in [
      PairError.badAddress,
      PairError.unreachable,
      PairError.updatePlaydown,
      PairError.invalidOrExpired,
      PairError.busy,
      PairError.full,
      PairError.declined,
      PairError.timeout,
      PairError.cancelled,
      PairError.cancelledOrLost,
    ]) {
      final c = container();
      final run = c.read(pairFlowProvider.notifier).start(addrs: ['a:1'], code: 'X', deviceName: 'P');
      await pumpEventQueue();
      starter.last.fail(code);
      await run;
      final s = c.read(pairFlowProvider) as PairFailed;
      expect(s.text, isNot(contains('Pairing failed')), reason: code);
    }
  });

  test('Cancel closes the session and goes back to idle (no error shown)', () async {
    final c = container();
    final run = c.read(pairFlowProvider.notifier).start(addrs: ['a:1'], code: 'X', deviceName: 'P');
    await pumpEventQueue();
    starter.last.waiting();
    await pumpEventQueue();
    c.read(pairFlowProvider.notifier).cancel();
    await run;
    expect(starter.last.cancels, 1);
    expect(c.read(pairFlowProvider), isA<PairIdle>());
    expect(store.all, isEmpty);
  });

  test('a new start cancels the run in progress', () async {
    final c = container();
    final first = c.read(pairFlowProvider.notifier).start(addrs: ['a:1'], code: 'X', deviceName: 'P');
    await pumpEventQueue();
    final second = c.read(pairFlowProvider.notifier).start(addrs: ['b:2'], code: 'Y', deviceName: 'P');
    await pumpEventQueue();
    expect(starter.sessions.first.cancels, 1);
    starter.last.succeed(pairResult());
    await Future.wait([first, second]);
    expect(c.read(pairFlowProvider), isA<PairDone>());
  });

  test('mock mode (no store): pairs without saving', () async {
    final c = container(live: false);
    final run = c.read(pairFlowProvider.notifier).start(addrs: ['a:1'], code: 'X', deviceName: 'P');
    await pumpEventQueue();
    starter.last.succeed(pairResult());
    await run;
    expect(c.read(pairFlowProvider), isA<PairDone>());
    expect(store.all, isEmpty);
  });

  test('spacedDigits', () {
    expect(spacedDigits('129724'), '129 724');
    expect(spacedDigits('12'), '12');
  });
}

class _Platform implements PdPlatform {
  @override
  Future<bool> canNotify() async => false;
  @override
  Future<String> deviceName() async => 'Pixel 8';
  @override
  Future<void> openNotificationSettings() async {}
  @override
  Future<String> platformName() async => 'Android 14';
  @override
  Future<NotifyAsk> requestNotify() async => NotifyAsk.denied;
  @override
  Future<String> seal(String v) async => v;
  @override
  Future<String?> unseal(String v) async => v;
}

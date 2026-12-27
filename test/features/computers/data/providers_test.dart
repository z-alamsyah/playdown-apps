// Riverpod surface of W1-B: saved computers, device name, notification
// permission (PAIR-1 first-open ask), and saving a finished pairing.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/computers/data/from_pair.dart';
import 'package:playdown_mobile/features/computers/data/providers.dart';
import 'package:playdown_mobile/features/pairing/data/pairing.dart' show PairResult;
import 'package:playdown_mobile/platform/device_name.dart';
import 'package:playdown_mobile/platform/fake_platform.dart';
import 'package:playdown_mobile/platform/notify.dart';
import 'package:playdown_mobile/platform/platform.dart';

SavedComputer mac(String id) => SavedComputer(
  id: id,
  name: 'Mac $id',
  addrs: [SavedAddr(addr: '10.0.0.$id:7423', kind: 'lan')],
  access: 'full',
  added: DateTime.fromMillisecondsSinceEpoch(1766671200000),
);

void main() {
  late Directory dir;
  late FakePdPlatform platform;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('pd-prov-');
    platform = FakePdPlatform();
  });
  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  ProviderContainer container({JsonComputerStore? store}) {
    final c = ProviderContainer(
      overrides: [
        pdPlatformProvider.overrideWithValue(platform),
        appSupportDirProvider.overrideWith((ref) async => dir),
        if (store != null) computerStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  group('saved computers', () {
    test('without an override the store fails loudly', () {
      final c = container();
      expect(() => c.read(computerStoreProvider), throwsA(anything));
    });

    test('savedComputersProvider follows the store', () async {
      final store = JsonComputerStore.memory(computers: [mac('1')], tokens: {'1': 't'});
      final c = container(store: store);
      final sub = c.listen(savedComputersProvider, (_, _) {});
      expect((await c.read(savedComputersProvider.future)).map((x) => x.id), ['1']);
      await store.add(mac('2'), 't2');
      await pumpEventQueue();
      expect(c.read(savedComputersProvider).value!.map((x) => x.id), ['1', '2']);
      expect(c.read(savedComputerProvider('2'))!.name, 'Mac 2');
      await store.update('2', alias: 'Studio');
      await pumpEventQueue();
      expect(c.read(savedComputerProvider('2'))!.displayName, 'Studio');
      await store.forget('2');
      await pumpEventQueue();
      expect(c.read(savedComputerProvider('2')), isNull);
      sub.close();
    });
  });

  group('device name', () {
    test('defaults to the platform name, remembers what was typed', () async {
      final c = container();
      expect(await c.read(deviceNameSettingProvider.future), 'Pixel 8');
      await c.read(deviceNameSettingProvider.notifier).set('  Zico\'s tablet\n');
      expect(c.read(deviceNameSettingProvider).value, 'Zico\'s tablet');

      // Next start.
      final c2 = container();
      expect(await c2.read(deviceNameSettingProvider.future), 'Zico\'s tablet');
      await c2.read(deviceNameSettingProvider.notifier).set('   ');
      expect(c2.read(deviceNameSettingProvider).value, 'Pixel 8', reason: 'blank goes back to the default');
      final c3 = container();
      expect(await c3.read(deviceNameSettingProvider.future), 'Pixel 8');
    });

    test('cleanDeviceName: one line, at most 200 characters', () {
      expect(cleanDeviceName(' a\r\nb\tc '), 'a b c');
      expect(cleanDeviceName('x' * 250).length, maxDeviceName);
    });
  });

  group('notification permission (PAIR-1)', () {
    test('first open asks once; a refusal does not block; later starts do not ask', () async {
      platform.askAnswer = NotifyAsk.denied;
      final c = container();
      final n = c.read(notifyPermissionProvider.notifier);
      expect(await c.read(notifyPermissionProvider.future), isFalse);
      final results = await Future.wait([n.askOnceAtFirstOpen(), n.askOnceAtFirstOpen()]);
      expect(results, [NotifyAsk.denied, null], reason: 'one dialog even when called twice');
      expect(platform.askCount, 1);
      expect(await n.askOnceAtFirstOpen(), isNull);

      final c2 = container();
      expect(await c2.read(notifyPermissionProvider.notifier).askOnceAtFirstOpen(), isNull);
      expect(platform.askCount, 1, reason: 'asked once per install');
    });

    test('iOS (no system notifications, D-15): the first open never asks', () async {
      final c = ProviderContainer(
        overrides: [
          pdPlatformProvider.overrideWithValue(platform),
          appSupportDirProvider.overrideWith((ref) async => dir),
          systemNotificationsProvider.overrideWithValue(false),
        ],
      );
      addTearDown(c.dispose);
      await c.read(notifyPermissionProvider.future);
      expect(await c.read(notifyPermissionProvider.notifier).askOnceAtFirstOpen(), isNull);
      expect(platform.askCount, 0);
    });

    test('granted at first open updates the state', () async {
      final c = container();
      await c.read(notifyPermissionProvider.future);
      expect(await c.read(notifyPermissionProvider.notifier).askOnceAtFirstOpen(), NotifyAsk.granted);
      expect(c.read(notifyPermissionProvider).value, isTrue);
    });

    test('already on: no dialog', () async {
      platform.notify = true;
      final c = container();
      await c.read(notifyPermissionProvider.future);
      expect(await c.read(notifyPermissionProvider.notifier).askOnceAtFirstOpen(), isNull);
      expect(platform.askCount, 0);
    });

    test('P9 asks again; permanently denied leads to the settings page', () async {
      platform.askAnswer = NotifyAsk.permanentlyDenied;
      final c = container();
      await c.read(notifyPermissionProvider.future);
      final n = c.read(notifyPermissionProvider.notifier);
      expect(await n.ask(), NotifyAsk.permanentlyDenied);
      expect(n.lastAnswer, NotifyAsk.permanentlyDenied);
      await n.openSettings();
      expect(platform.settingsOpened, 1);
      platform.notify = true; // turned on in the settings page
      expect(await n.refresh(), isTrue);
      expect(c.read(notifyPermissionProvider).value, isTrue);
    });
  });

  test('saveFromPair stores the pairing with its token and the address that answered', () async {
    final store = JsonComputerStore.memory();
    final now = DateTime.fromMillisecondsSinceEpoch(1766671200000);
    const r = PairResult(
      token: 'tok',
      access: 'view',
      deviceId: 'dev-1',
      computerName: 'Mac',
      addr: '10.0.2.2:7499',
      kind: 'lan',
      addrs: [
        SavedAddr(addr: '10.0.2.2:1', kind: 'lan'),
        SavedAddr(addr: '10.0.2.2:7499', kind: 'lan'),
      ],
    );
    final saved = await saveFromPair(store, r, now: now);
    expect(saved.id, 'dev-1');
    expect(saved.name, 'Mac');
    expect(saved.access, 'view');
    expect(saved.addrs.length, 2);
    expect(saved.lastAddr, '10.0.2.2:7499');
    expect(saved.dialOrder.first.addr, '10.0.2.2:7499');
    expect(saved.added, now);
    expect(await store.token('dev-1'), 'tok');
  });
}

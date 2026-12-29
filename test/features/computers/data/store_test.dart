import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/data/cubits.dart' show openComputerStore, computersFileName;
import 'package:playdown_mobile/features/computers/data/store.dart';
import 'package:playdown_mobile/platform/fake_platform.dart';

const secret = 'SECRET-TOKEN-0123456789';

SavedComputer computer(String id, String name, String addr, {String kind = 'lan', String access = 'full'}) =>
    SavedComputer(
      id: id,
      name: name,
      addrs: [SavedAddr(addr: addr, kind: kind)],
      access: access,
      added: DateTime.fromMillisecondsSinceEpoch(1766671200000),
    );

void main() {
  late Directory dir;
  late String path;
  late FakePdPlatform platform;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('pd-store-');
    path = '${dir.path}/computers.json';
    platform = FakePdPlatform();
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<JsonComputerStore> open() => JsonComputerStore.open(path: path, platform: platform);
  String raw() => File(path).readAsStringSync();

  test('a missing file is an empty store', () async {
    final s = await open();
    expect(s.all, isEmpty);
    expect(File(path).existsSync(), isFalse, reason: 'nothing written until a change');
  });

  test('survives a restart, and the token is never on disk in the clear', () async {
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.2.2:7499'), secret);
    expect(raw(), isNot(contains(secret)));
    expect(raw(), contains('"token":"sealed:'));
    expect(await s.token('a'), secret);

    final again = await open();
    expect(again.all.single.name, 'Mac');
    expect(again.all.single, s.all.single);
    expect(await again.token('a'), secret);
  });

  test('the write is atomic: no .tmp left behind, file is valid JSON', () async {
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.2.2:7499'), secret);
    expect(File('$path.tmp').existsSync(), isFalse);
    expect(jsonDecode(raw()), isA<List<Object?>>());
  });

  test('pairing again with the same computer replaces instead of duplicating', () async {
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), 't-a');
    await s.add(computer('c', 'Studio', '10.0.0.9:7423'), 't-c');
    await s.update('a', alias: 'Work', wifiToo: true);
    // Re-pair: new deviceId, same name and a shared address.
    await s.add(computer('b', 'Mac', '10.0.0.2:7423'), 't-b');
    expect(s.all.map((c) => c.id), ['b', 'c'], reason: 'keeps the old entry\'s place');
    expect(s.all.first.alias, 'Work', reason: 'a re-pair keeps the local rename');
    expect(s.all.first.wifiToo, isTrue, reason: 'and the Wi-Fi choice');
    expect(await s.token('a'), isNull);
    expect(await s.token('b'), 't-b');
    expect((await open()).all.map((c) => c.id), ['b', 'c']);
  });

  test('same name on another address, or another name on the same address, is a new entry', () async {
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), 't');
    await s.add(computer('b', 'Mac', '10.0.0.3:7423'), 't');
    await s.add(computer('c', 'Linux', '10.0.0.2:7423'), 't');
    expect(s.all.map((c) => c.id), ['a', 'b', 'c']);
  });

  test('the same id is replaced', () async {
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), 't1');
    await s.add(computer('a', 'Mac Pro', '10.0.0.5:7423'), 't2');
    expect(s.all.single.name, 'Mac Pro');
    expect(await s.token('a'), 't2');
  });

  test('a token that can never be unsealed drops that computer', () async {
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
    await s.add(computer('b', 'Studio', '10.0.0.9:7423'), 'other');
    platform.keyGone = true;
    final again = await open();
    expect(again.all, isEmpty);
    expect(jsonDecode(raw()), isEmpty, reason: 'the file is rewritten without them');
  });

  test('a passing key store failure never drops a computer', () async {
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
    final before = raw();
    platform.keyStoreDown = true;
    final again = await open();
    expect(again.all.single.id, 'a');
    expect(await again.token('a'), isNull, reason: 'not readable right now');
    expect(raw(), before, reason: 'the file is untouched');
    platform.keyStoreDown = false;
    expect(await again.token('a'), secret, reason: 'retried on the next ask');
  });

  test('a key lost after load drops the computer on the next token ask', () async {
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
    platform.keyStoreDown = true;
    final again = await open();
    platform
      ..keyStoreDown = false
      ..keyGone = true;
    expect(await again.token('a'), isNull);
    expect(again.all, isEmpty);
  });

  test('plain tokens from an older file are sealed on first load', () async {
    File(path).writeAsStringSync(
      jsonEncode([
        {
          'id': 'a',
          'name': 'Mac',
          'addrs': [
            {'addr': '10.0.0.2:7423', 'kind': 'lan'},
          ],
          'token': secret,
          'access': 'full',
          'added': 1766671200,
        },
      ]),
    );
    final s = await open();
    expect(await s.token('a'), secret);
    expect(raw(), isNot(contains(secret)));
    expect(raw(), contains('sealed:'));
  });

  test('with no usable key store the token is kept (plain) and sealed later', () async {
    platform.keyStoreDown = true;
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
    expect(await s.token('a'), secret);
    platform.keyStoreDown = false;
    final again = await open();
    expect(await again.token('a'), secret);
    expect(raw(), isNot(contains(secret)));
  });

  test('an unreadable file is kept aside and the store starts empty', () async {
    File(path).writeAsStringSync('{not json');
    final s = await open();
    expect(s.all, isEmpty);
    expect(File('$path.bad').readAsStringSync(), '{not json');
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
    expect((await open()).all.single.id, 'a');
  });

  test('broken entries are skipped, the rest load', () async {
    File(path).writeAsStringSync(
      jsonEncode([
        {'id': 'x', 'name': 'NoAddr', 'addrs': [], 'token': 't'},
        {
          'id': 'y',
          'name': 'NoToken',
          'addrs': [
            {'addr': '10.0.0.3:1', 'kind': 'lan'},
          ],
        },
        {
          'id': 'a',
          'name': 'Mac',
          'addrs': [
            {'addr': '10.0.0.2:7423', 'kind': 'lan'},
          ],
          'token': secret,
          'access': 'full',
          'added': 1,
        },
      ]),
    );
    final s = await open();
    expect(s.all.map((c) => c.id), ['a']);
  });

  group('update', () {
    test('changes only the given fields and persists them', () async {
      final s = await open();
      await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
      final seen = DateTime(2026, 12, 25, 13, 10, 42, 500);
      await s.update(
        'a',
        alias: 'Work',
        access: 'view',
        keepConnected: false,
        lastOnline: seen,
        lastAddr: '10.0.0.2:7423',
        version: '0.7.0',
        proto: 3,
      );
      final c = (await open()).all.single;
      expect(c.alias, 'Work');
      expect(c.access, 'view');
      expect(c.viewOnly, isTrue);
      expect(c.keepConnected, isFalse);
      expect(c.lastOnline, DateTime(2026, 12, 25, 13, 10, 42), reason: 'kept to the second');
      expect(c.lastAddr, '10.0.0.2:7423');
      expect(c.version, '0.7.0');
      expect(c.proto, 3);
      expect(c.name, 'Mac', reason: 'the computer\'s own name never changes');
      expect(c, s.all.single, reason: 'memory and disk agree');
    });

    test('an empty alias removes it (Rename back)', () async {
      final s = await open();
      await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
      await s.update('a', alias: 'Work');
      await s.update('a', alias: '  ');
      expect(s.all.single.alias, isNull);
      expect(s.all.single.displayName, 'Mac');
      expect((await open()).all.single.alias, isNull);
    });

    test('equal values, unknown ids and bad access values write nothing', () async {
      final s = await open();
      await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
      await s.update('a', access: 'view');
      final events = <List<SavedComputer>>[];
      final sub = s.changes().skip(1).listen(events.add);
      final stamp = File(path).lastModifiedSync();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await s.update('a', access: 'view');
      await s.update('a', access: 'admin');
      await s.update('nope', access: 'full');
      await s.update('a', addrs: const []);
      await s.update('a', lastAddr: '');
      expect(events, isEmpty);
      expect(File(path).lastModifiedSync(), stamp);
      expect(s.all.single.access, 'view');
      await sub.cancel();
    });

    test('replaces the address list', () async {
      final s = await open();
      await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
      await s.update(
        'a',
        addrs: const [
          SavedAddr(addr: '100.1.1.1:7423', kind: 'tailscale'),
          SavedAddr(addr: '10.0.0.7:7423', kind: 'lan'),
        ],
      );
      expect((await open()).all.single.addrs.map((a) => a.kind), ['tailscale', 'lan']);
    });
  });

  test('forget removes the computer and its token', () async {
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
    await s.add(computer('b', 'Studio', '10.0.0.9:7423'), 'tb');
    await s.forget('a');
    await s.forget('nope');
    expect(s.all.map((c) => c.id), ['b']);
    expect(await s.token('a'), isNull);
    final again = await open();
    expect(again.all.map((c) => c.id), ['b']);
    expect(await again.token('b'), 'tb');
  });

  test('changes() gives the current list on listen, then every change', () async {
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
    final events = <List<String>>[];
    final sub = s.changes().listen((l) => events.add([for (final c in l) c.displayName]));
    await pumpEventQueue();
    await s.update('a', alias: 'Work');
    await s.add(computer('b', 'Studio', '10.0.0.9:7423'), 'tb');
    await s.forget('a');
    await pumpEventQueue();
    expect(events, [
      ['Mac'],
      ['Work'],
      ['Work', 'Studio'],
      ['Studio'],
    ]);
    await sub.cancel();
  });

  test('changes made at the same time all reach the file, in order', () async {
    final s = await open();
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
    await Future.wait([
      for (var i = 0; i < 20; i++) s.update('a', lastOnline: DateTime.fromMillisecondsSinceEpoch(1766671200000 + i * 60000)),
      s.add(computer('b', 'Studio', '10.0.0.9:7423'), 'tb'),
      s.update('a', alias: 'Work'),
    ]);
    final again = await open();
    expect(again.all.map((c) => c.id), ['a', 'b']);
    expect(again.all.first.alias, 'Work');
    expect(again.all.first.lastOnline, DateTime.fromMillisecondsSinceEpoch(1766671200000 + 19 * 60000));
    expect(again.all, s.all);
  });

  test('add refuses an empty token', () async {
    final s = await open();
    expect(() => s.add(computer('a', 'Mac', '10.0.0.2:7423'), ''), throwsArgumentError);
  });

  test('openComputerStore uses computers.json in the given folder', () async {
    final s = await openComputerStore(platform, dir: dir.path);
    await s.add(computer('a', 'Mac', '10.0.0.2:7423'), secret);
    expect(File('${dir.path}/$computersFileName').existsSync(), isTrue);
    expect(s.path, '${dir.path}/$computersFileName');
  });

  group('memory store', () {
    test('starts filled, keeps tokens, writes nothing', () async {
      final s = JsonComputerStore.memory(
        computers: [computer('a', 'Mac', '10.0.0.2:7423')],
        tokens: {'a': 'ta'},
      );
      expect(s.all.single.id, 'a');
      expect(await s.token('a'), 'ta');
      await s.add(computer('b', 'Studio', '10.0.0.9:7423'), 'tb');
      await s.update('b', alias: 'S');
      expect(s.all.map((c) => c.displayName), ['Mac', 'S']);
      expect(s.path, isNull);
    });

    test('a computer seeded with no token answers null', () async {
      final s = JsonComputerStore.memory(computers: [computer('a', 'Mac', '10.0.0.2:7423')]);
      expect(await s.token('a'), isNull);
    });
  });

  test('close ends the change streams', () async {
    final s = await open();
    final done = Completer<void>();
    s.changes().listen((_) {}, onDone: done.complete);
    await pumpEventQueue();
    await s.close();
    await done.future.timeout(const Duration(seconds: 1));
  });
}

// The limits, what the housekeeper does about memory and disk, and the
// Storage page.

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/offline/offline_store.dart';
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/features/housekeeping/cubits.dart';
import 'package:playdown_mobile/features/housekeeping/device.dart';
import 'package:playdown_mobile/features/housekeeping/files.dart';
import 'package:playdown_mobile/features/housekeeping/housekeeper.dart';
import 'package:playdown_mobile/features/housekeeping/limits.dart';
import 'package:playdown_mobile/features/housekeeping/ui/storage_page.dart';

import '../../data/support.dart';

class FakeDevice implements HousekeepingDevice {
  int? usedNow;
  int? freeNow;
  int cleared = 0;

  @override
  Future<int?> ram() async => null;
  @override
  Future<int?> used() async => usedNow;
  @override
  Future<int?> free() async => freeNow;
  @override
  Future<Map<String, int>?> usage() async => null;
  @override
  Future<bool> clearWebCache() async => ++cleared > 0;
}

class FixedUse extends Housekeeper {
  FixedUse(this.use, Future<ChatStore> chats, FakeDevice device)
    : super(
        chats: chats,
        openChats: () => {},
        offline: MemoryOfflineStore(),
        openFiles: MemoryOfflineStore(),
        support: null,
        cache: null,
        memory: MemoryLimits.forRam(null),
        steps: const [],
        device: device,
      );

  final StorageUse use;
  int cleans = 0;

  @override
  Future<StorageUse> measure() async => use;
  @override
  Future<void> cleanNow() async => cleans++;
}

void main() {
  test('memory: a tenth of the RAM, from 250 MB to 1 GB', () {
    int total(double gb) => MemoryLimits.forRam((gb * 1024 * mb).round()).total ~/ mb;
    // What Android reports is a little under what is on the box.
    expect(
      [
        for (final gb in [1.8, 3.6, 5.5, 7.4, 11.2, 15.3]) total(gb),
      ],
      [250, 400, 600, 800, 1000, 1000],
    );
    expect(MemoryLimits.forRam(null).total, 400 * mb);
    final small = MemoryLimits.forRam(2 * 1024 * mb);
    expect((small.chats, small.terminalLines), (3, 2000));
  });

  test('disk: 1 GB only with more than 15 sessions; open files count only then', () {
    expect(DiskLimits.forSessions(15).total, 500 * mb);
    expect(DiskLimits.forSessions(16).total, 1000 * mb);
    expect(DiskLimits.few.countsOpenFiles, isFalse);
    expect(DiskLimits.many.countsOpenFiles, isTrue);
    expect(Housekeeper.chatTarget(DiskLimits.few, others: 2 * mb), 440 * mb);
    expect(Housekeeper.chatTarget(DiskLimits.few, others: 30 * mb), 420 * mb);
    expect(Housekeeper.chatTarget(DiskLimits.many, others: 60 * mb), 840 * mb);
    expect(Housekeeper.chatTarget(DiskLimits.few, others: 0, low: true), DiskLimits.lowSpaceChats);
    expect(Housekeeper.chatTarget(DiskLimits.few, others: 900 * mb), 0);
  });

  group('housekeeper', () {
    late StoreFile file;
    late FakeClock clock;
    late ChatStore store;
    late FakeDevice device;
    late Directory cache;
    late List<String> did;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      file = StoreFile();
      clock = FakeClock();
      store = await file.open(clock: clock);
      device = FakeDevice();
      cache = Directory.systemTemp.createTempSync('pd_cache_');
      did = [];
    });
    tearDown(() async {
      await store.close();
      file.delete();
      cache.deleteSync(recursive: true);
    });

    Housekeeper keeper({
      Map<String, bool> steps = const {'a': true, 'b': false, 'c': true},
      Set<String> open = const {},
    }) => Housekeeper(
      chats: Future.value(store),
      openChats: () => open,
      offline: MemoryOfflineStore(),
      openFiles: MemoryOfflineStore(),
      support: file.dir,
      cache: cache,
      memory: MemoryLimits.forRam(4 * 1024 * mb),
      steps: [
        for (final s in steps.entries)
          ({required bool hard}) {
            did.add(hard ? s.key.toUpperCase() : s.key);
            return s.value;
          },
      ],
      device: device,
      clock: clock,
    );

    test('memory: one step per look while over the limit, all at once near the top', () async {
      final h = keeper();
      device.usedNow = 300 * mb;
      expect(await h.checkMemory(), Housekeeper.every);
      expect(did, isEmpty);
      device.usedNow = 330 * mb;
      expect(await h.checkMemory(), Housekeeper.again);
      expect(did, ['a']);
      expect(await h.checkMemory(), Housekeeper.again);
      expect(did, ['a', 'b', 'c'], reason: 'b had nothing: the next one is taken');
      expect(await h.checkMemory(), Housekeeper.giveUp, reason: 'nothing left: not every few seconds');
      device.usedNow = 300 * mb;
      await h.checkMemory();
      did.clear();
      device.usedNow = 390 * mb;
      expect(await h.checkMemory(), Housekeeper.again);
      expect(did, ['A', 'B', 'C']);
    });

    test('memory: in the background only when it is a lot', () async {
      final h = keeper()..start();
      addTearDown(h.stop);
      device.usedNow = 180 * mb;
      h.didChangeAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      h.didHaveMemoryPressure(); // Android's own word for "not on screen"
      expect(did, isEmpty);
      h.didChangeAppLifecycleState(AppLifecycleState.resumed);
      h.didHaveMemoryPressure();
      expect(did, ['A', 'B', 'C']);
    });

    test('disk: little room on the device: old chats go, open ones stay', () async {
      for (var c = 0; c < 12; c++) {
        store
          ..putTurns('mac/s:$c', [
            for (var i = 0; i < 10; i++) SyncTurn(ix: i, h: '$i', json: {'d': true, 'u': 'x' * (1 * mb)}),
          ])
          ..touch('mac/s:$c');
        await store.flush();
        clock.advance(const Duration(hours: 1));
      }
      final h = keeper(open: {'mac/s:0'});
      await h.checkDisk();
      expect((await store.chats()).length, 12, reason: 'inside the limit');
      device.freeNow = 200 * mb;
      await h.checkDisk();
      final left = await store.chats();
      expect(left, containsAll(['mac/s:0', 'mac/s:11']));
      expect(left.length, inInclusiveRange(8, 10));
      expect(await store.chatBytes(), lessThanOrEqualTo(DiskLimits.lowSpaceChats));
      final u = await h.measure();
      expect(u.sessions, left.length);
      expect(u.chats, greaterThan(70 * mb));
    });

    test("the pickers' copies go; other cache files stay", () async {
      const id = '0b7c2f1e-1111-2222-3333-444455556666';
      for (final p in [
        'file_picker/1/a.pdf',
        'file_picker/2/b.pdf',
        '$id/c.jpg',
        '${id}9.jpg',
        'scaled_c.jpg',
        'WebView/x',
      ]) {
        File('${cache.path}/$p')
          ..createSync(recursive: true)
          ..writeAsStringSync('12345');
      }
      final copies = PickerCopies(cache);
      expect(await copies.bytes(), 25);
      expect(await copies.clean(age: const Duration(hours: 1)), 0, reason: 'they may still be in use');
      final before = await copies.paths();
      File('${cache.path}/file_picker/3/new.pdf').createSync(recursive: true);
      await copies.clean(except: before);
      expect(File('${cache.path}/file_picker/3/new.pdf').existsSync(), isFalse);
      expect(File('${cache.path}/file_picker/1/a.pdf').existsSync(), isTrue);
      expect(await copies.clean(), 25);
      expect(File('${cache.path}/WebView/x').existsSync(), isTrue);
    });
  });

  testWidgets('the Storage page: what counts, what does not, and Clean up now', (t) async {
    t.view.physicalSize = const Size(400, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final h = FixedUse(
      const StorageUse(
        sessions: 4,
        chats: 120 * mb,
        other: 5 * mb,
        openFiles: 3 * mb,
        attachments: 0,
        temporary: 0,
        browser: 64 * mb,
      ),
      Completer<ChatStore>().future,
      FakeDevice(),
    );
    await t.pumpWidget(
      AppScope(
        setups: [put(AppHousekeeper(h))],
        child: MaterialApp(
          theme: buildPdTheme(),
          home: const Scaffold(body: SingleChildScrollView(child: StorageSection())),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('125 MB of 500 MB used'), findsOneWidget, reason: 'without open files and the browser');
    expect(find.textContaining('7 days'), findsNothing);
    expect(find.text('64 MB'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('storage-clean')));
    await t.pumpAndSettle();
    expect(h.cleans, 1);
    expect(find.text(StorageTexts.cleaned), findsOneWidget);
  });
}

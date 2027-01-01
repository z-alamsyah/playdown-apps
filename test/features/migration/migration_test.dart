// REL-1: migration of the paired computers and alert prefs from the Tauri app.
// Real files in a temp folder stand in for the Tauri data folder and the
// Flutter store; FakePdPlatform stands in for the Keystore (same alias on the
// phone, so whatever the Tauri app sealed, `pd/platform` unseals).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/data/computer_color.dart';
import 'package:playdown_mobile/features/computers/data/store.dart';
import 'package:playdown_mobile/features/migration/cubits.dart';
import 'package:playdown_mobile/features/migration/tauri_files.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/settings/data/muted_projects.dart';
import 'package:playdown_mobile/features/settings/data/settings_prefs.dart';
import 'package:playdown_mobile/platform/fake_platform.dart';

const tokA = 'TOKEN-A-0123456789abcdef';
const tokB = 'TOKEN-B-fedcba9876543210';

/// A Tauri `computers.json` entry exactly as serde writes TR/store.rs `Computer`.
Map<String, Object?> tauriEntry(String id, String name, List<List<String>> addrs, String token,
        {String access = 'full', int added = 1766000000}) =>
    {
      'id': id,
      'name': name,
      'addrs': [
        for (final a in addrs) {'addr': a[0], 'kind': a[1]},
      ],
      'token': token,
      'access': access,
      'added': added,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory tauriDir; // Tauri: <dataDir>
  late String storePath; // Flutter: <dataDir>/files/computers.json
  late FakePdPlatform platform;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('w7a-');
    tauriDir = root;
    storePath = '${root.path}/files/computers.json';
    platform = FakePdPlatform();
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  Future<void> writeTauri({List<Map<String, Object?>>? computers, String? raw, Map<String, Object?>? prefs}) async {
    if (computers != null || raw != null) {
      await File('${tauriDir.path}/computers.json').writeAsString(raw ?? jsonEncode(computers));
    }
    if (prefs != null) {
      await File('${tauriDir.path}/prefs.json').writeAsString(const JsonEncoder.withIndent('  ').convert(prefs));
    }
  }

  bool tauriFile(String name) => File('${tauriDir.path}/$name').existsSync();

  /// What the Android WebView of the Tauri app leaves in `<dataDir>`, plus
  /// this app's own neighbours that must survive.
  Future<void> writeWebViewLeftovers() async {
    Future<void> put(String rel, String text) async {
      final f = File('${tauriDir.path}/$rel');
      await f.parent.create(recursive: true);
      await f.writeAsString(text);
    }

    await put('app_webview/Default/Local Storage/leveldb/000003.log', 'recent folders, device name');
    await put('app_webview/variations_seed_new', 'seed');
    await put('shared_prefs/WebViewChromiumPrefs.xml', '<map/>');
    await put('shared_prefs/AwOriginVisitLoggerPrefs.xml', '<map/>');
    // Must stay:
    await put('shared_prefs/FlutterSharedPreferences.xml', '<map/>');
    await put('shared_prefs/WebViewChromiumPrefs.xml.bak', '<map/>');
    await put('app_flutter/flutter_assets/x', 'x');
    await put('files/other.json', '{}');
  }

  void expectWebViewGone() {
    expect(Directory('${tauriDir.path}/app_webview').existsSync(), isFalse);
    expect(tauriFile('shared_prefs/WebViewChromiumPrefs.xml'), isFalse);
    expect(tauriFile('shared_prefs/AwOriginVisitLoggerPrefs.xml'), isFalse);
  }

  void expectNeighboursKept() {
    expect(tauriFile('shared_prefs/FlutterSharedPreferences.xml'), isTrue);
    expect(tauriFile('shared_prefs/WebViewChromiumPrefs.xml.bak'), isTrue, reason: 'only the exact names');
    expect(tauriFile('app_flutter/flutter_assets/x'), isTrue);
    expect(tauriFile('files/other.json'), isTrue);
  }

  Future<JsonComputerStore> openStore() => JsonComputerStore.open(path: storePath, platform: platform);

  Future<String> sealed(String t) => platform.seal(t);

  group('parseTauriComputers', () {
    test('reads the Tauri file as is', () async {
      final f = parseTauriComputers(jsonEncode([
        tauriEntry('d-1', 'Mac', [
          ['100.88.14.7:7423', 'tailscale'],
          ['192.168.1.5:7423', 'lan'],
        ], 'sealed:AAAA'),
        tauriEntry('d-2', 'Studio', [
          ['10.0.0.9:7423', 'lan'],
        ], 'plain-token', access: 'view'),
      ]));
      expect(f.readable, isTrue);
      expect(f.invalid, 0);
      expect(f.entries.map((e) => e.computer.id), ['d-1', 'd-2']);
      final a = f.entries[0].computer;
      expect(a.name, 'Mac');
      expect(a.addrs, const [SavedAddr(addr: '100.88.14.7:7423', kind: 'tailscale'), SavedAddr(addr: '192.168.1.5:7423', kind: 'lan')]);
      expect(a.access, 'full');
      expect(a.added, DateTime.fromMillisecondsSinceEpoch(1766000000 * 1000));
      expect(a.keepConnected, isTrue, reason: 'new phone field takes its default');
      expect(a.alias, isNull);
      expect(f.entries[0].storedToken, 'sealed:AAAA');
      expect(f.entries[1].computer.access, 'view');
      expect(f.entries[1].storedToken, 'plain-token');
    });

    test('skips broken entries, keeps the last of a repeated id', () {
      final f = parseTauriComputers(jsonEncode([
        {'id': 'x', 'name': 'NoAddr', 'addrs': [], 'token': 't', 'access': 'full', 'added': 1},
        {'id': 'y', 'name': 'NoToken', 'addrs': [{'addr': '1.2.3.4:1', 'kind': 'lan'}], 'access': 'full', 'added': 1},
        {'name': 'NoId', 'addrs': [{'addr': '1.2.3.4:1', 'kind': 'lan'}], 'token': 't'},
        'junk',
        tauriEntry('d-1', 'Mac', [['1.1.1.1:1', 'lan']], 'first'),
        tauriEntry('d-1', 'Mac', [['1.1.1.1:1', 'lan']], 'second'),
      ]));
      expect(f.readable, isTrue);
      expect(f.entries.length, 1);
      expect(f.entries.single.storedToken, 'second');
      expect(f.invalid, 5);
    });

    test('not a list = unreadable', () {
      expect(parseTauriComputers('{').readable, isFalse);
      expect(parseTauriComputers('{"a":1}').readable, isFalse);
      expect(parseTauriComputers('').readable, isFalse);
      expect(parseTauriComputers(null).readable, isFalse);
      expect(parseTauriComputers('[]').readable, isTrue);
    });
  });

  group('TauriPrefs.parse', () {
    test('full file', () {
      final p = TauriPrefs.parse(jsonEncode({
        'keep_connected': true,
        'notify_blocked': false,
        'notify_done': false,
        'show_text_on_lock': true,
        'muted': ['/p/x', '/p/x', '', '/p/y'],
      }))!;
      expect(p.keepConnected, isTrue);
      expect(p.notifyBlocked, isFalse);
      expect(p.notifyDone, isFalse);
      expect(p.showTextOnLock, isTrue);
      expect(p.muted, ['/p/x', '/p/y']);
    });

    test('missing fields take the Tauri defaults (serde default)', () {
      final p = TauriPrefs.parse('{"notify_done": false}')!;
      expect(p.keepConnected, isFalse);
      expect(p.notifyBlocked, isTrue);
      expect(p.notifyDone, isFalse);
      expect(p.showTextOnLock, isFalse);
      expect(p.muted, isEmpty);
    });

    test('garbage = null', () {
      expect(TauriPrefs.parse('nope'), isNull);
      expect(TauriPrefs.parse('[1]'), isNull);
      expect(TauriPrefs.parse(null), isNull);
    });
  });

  group('TauriMigration', () {
    test('no Tauri data: nothing happens', () async {
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: MemoryPrefsStore()).run();
      expect(r.outcome, MigrationOutcome.nothing);
      expect(store.all, isEmpty);
      expect(File(storePath).existsSync(), isFalse);
    });

    test('imports every computer into an empty store, tokens sealed, Tauri files dropped, prefs carried over', () async {
      await writeTauri(
        computers: [
          tauriEntry('d-1', 'Mac', [
            ['100.88.14.7:7423', 'tailscale'],
            ['192.168.1.5:7423', 'lan'],
          ], await sealed(tokA)),
          tauriEntry('d-2', 'Studio', [
            ['10.0.0.9:7423', 'lan'],
          ], await sealed(tokB), access: 'view'),
        ],
        prefs: {'keep_connected': false, 'notify_blocked': true, 'notify_done': false, 'show_text_on_lock': true, 'muted': ['/Users/me/a']},
      );
      await File('${tauriDir.path}/computers.json.tmp').writeAsString('half');
      final store = await openStore();
      final prefs = MemoryPrefsStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: prefs).run();

      expect(r.outcome, MigrationOutcome.done);
      expect(r.imported, ['d-1', 'd-2']);
      expect(r.lost, 0);
      expect(r.prefsApplied, isTrue);
      expect(r.dropped.toSet(), {'computers.json', 'computers.json.tmp', 'prefs.json'});
      expect(tauriFile('computers.json'), isFalse);
      expect(tauriFile('computers.json.tmp'), isFalse);
      expect(tauriFile('prefs.json'), isFalse);

      expect(store.all.map((c) => c.id), ['d-1', 'd-2']);
      expect(store.all[0].addrs.length, 2);
      expect(store.all[1].access, 'view');
      expect(await store.token('d-1'), tokA);
      expect(await store.token('d-2'), tokB);

      // On disk: sealed, never the raw token; and it survives a restart.
      await store.close();
      final text = await File(storePath).readAsString();
      expect(text, contains('sealed:'));
      expect(text, isNot(contains(tokA)));
      expect(text, isNot(contains(tokB)));
      final again = await openStore();
      expect(again.all.map((c) => c.id), ['d-1', 'd-2']);
      expect(await again.token('d-1'), tokA);

      // Prefs.
      expect(prefs.get(SettingsPrefs.keepConnected), isFalse);
      expect(prefs.get(SettingsPrefs.notifyNeedsYou), isTrue);
      expect(prefs.get(SettingsPrefs.notifyFinished), isFalse);
      expect(prefs.get(SettingsPrefs.lockScreenDetails), isTrue);
      final mutes = MutedProjects(prefs);
      expect(mutes.isMuted('d-1', '/Users/me/a'), isTrue);
      expect(mutes.isMuted('d-2', '/Users/me/a'), isTrue);
      expect(prefs.get(TauriMigration.doneKey), isTrue);
      expect(r.summary, 'Moved 2 computers from the previous version');
    });

    test('an older Tauri file with plain tokens: imported and sealed', () async {
      await writeTauri(computers: [
        tauriEntry('d-1', 'Mac', [['10.0.0.2:7423', 'lan']], tokA),
      ]);
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: MemoryPrefsStore()).run();
      expect(r.imported, ['d-1']);
      expect(await store.token('d-1'), tokA);
      await store.close();
      final text = await File(storePath).readAsString();
      expect(text, contains('"token":"sealed:'));
      expect(text, isNot(contains(tokA)));
    });

    test('computers the store already has are skipped (same id, or same name + a shared address)', () async {
      final store = await openStore();
      await store.add(
        SavedComputer(id: 'new-id', name: 'Mac', addrs: const [SavedAddr(addr: '10.0.0.2:7423', kind: 'lan')], access: 'full', added: DateTime(2026), alias: 'Work'),
        'NEWER-TOKEN',
      );
      await store.add(
        SavedComputer(id: 'd-2', name: 'Studio', addrs: const [SavedAddr(addr: '10.0.0.9:7423', kind: 'lan')], access: 'full', added: DateTime(2026)),
        'STUDIO-NEW',
      );
      await writeTauri(
        computers: [
          tauriEntry('d-1', 'Mac', [['10.0.0.2:7423', 'lan']], await sealed(tokA)),
          tauriEntry('d-2', 'Studio', [['10.0.0.9:7423', 'lan']], await sealed(tokB)),
          tauriEntry('d-3', 'Laptop', [['10.0.0.7:7423', 'lan']], await sealed('TOKEN-C')),
        ],
        prefs: {'muted': ['/p/x']},
      );
      final prefs = MemoryPrefsStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: prefs).run();
      expect(r.outcome, MigrationOutcome.done);
      expect(r.alreadyThere, 2);
      expect(r.imported, ['d-3']);
      expect(store.all.map((c) => c.id), ['new-id', 'd-2', 'd-3']);
      expect(await store.token('new-id'), 'NEWER-TOKEN', reason: 'the newer pairing wins');
      expect(await store.token('d-2'), 'STUDIO-NEW');
      expect(store.all.first.alias, 'Work');
      final mutes = MutedProjects(prefs);
      expect(mutes.isMuted('new-id', '/p/x'), isTrue, reason: 'mutes follow the store entry that stands for the Tauri one');
      expect(mutes.isMuted('d-2', '/p/x'), isTrue);
      expect(mutes.isMuted('d-3', '/p/x'), isTrue);
      expect(r.summary, 'Moved 1 computer from the previous version');
    });

    test('a token whose key is gone drops that computer (pair again), as the Tauri app did', () async {
      await writeTauri(computers: [
        tauriEntry('d-1', 'Mac', [['10.0.0.2:7423', 'lan']], await sealed(tokA)),
      ]);
      platform.keyGone = true;
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: MemoryPrefsStore()).run();
      expect(r.outcome, MigrationOutcome.done);
      expect(r.lost, 1);
      expect(r.imported, isEmpty);
      expect(store.all, isEmpty);
      expect(tauriFile('computers.json'), isFalse);
      expect(r.summary, '1 needs pairing again');
    });

    test('key store not usable right now: nothing dropped, the next start finishes', () async {
      await writeTauri(
        computers: [
          tauriEntry('d-1', 'Mac', [['10.0.0.2:7423', 'lan']], await sealed(tokA)),
          tauriEntry('d-2', 'Studio', [['10.0.0.9:7423', 'lan']], await sealed(tokB)),
        ],
        prefs: {'notify_done': false},
      );
      final prefs = MemoryPrefsStore();
      platform.keyStoreDown = true;
      final store = await openStore();
      final r1 = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: prefs).run();
      expect(r1.outcome, MigrationOutcome.retryLater);
      expect(r1.error, 'unseal: unavailable');
      expect(tauriFile('computers.json'), isTrue);
      expect(tauriFile('prefs.json'), isTrue);
      expect(prefs.get(TauriMigration.doneKey), isFalse);
      expect(prefs.get(SettingsPrefs.notifyFinished), isTrue, reason: 'prefs wait for the run that finishes');

      platform.keyStoreDown = false;
      final r2 = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: prefs).run();
      expect(r2.outcome, MigrationOutcome.done);
      expect(r2.imported, ['d-1', 'd-2']);
      expect(prefs.get(SettingsPrefs.notifyFinished), isFalse);
      expect(tauriFile('computers.json'), isFalse);
    });

    test('after a finished run, leftover Tauri files are only deleted: a forgotten computer never comes back', () async {
      await writeTauri(computers: [
        tauriEntry('d-1', 'Mac', [['10.0.0.2:7423', 'lan']], await sealed(tokA)),
      ], prefs: {'notify_done': false});
      final prefs = MemoryPrefsStore({TauriMigration.doneKey.name: true});
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: prefs).run();
      expect(r.outcome, MigrationOutcome.cleanedUp);
      expect(store.all, isEmpty);
      expect(prefs.get(SettingsPrefs.notifyFinished), isTrue);
      expect(tauriFile('computers.json'), isFalse);
      expect(tauriFile('prefs.json'), isFalse);
      expect(platform.unsealCount, 0);
    });

    test('an unreadable Tauri file is dropped (the Tauri app read it as empty)', () async {
      await writeTauri(raw: '{not json');
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: MemoryPrefsStore()).run();
      expect(r.outcome, MigrationOutcome.done);
      expect(r.unreadable, isTrue);
      expect(store.all, isEmpty);
      expect(tauriFile('computers.json'), isFalse);
    });

    test('a file that is not UTF-8 or too big counts as unreadable', () async {
      await File('${tauriDir.path}/computers.json').writeAsBytes([0xff, 0xfe, 0x00, 0x80]);
      final store = await openStore();
      var r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: MemoryPrefsStore()).run();
      expect(r.unreadable, isTrue);
      expect(tauriFile('computers.json'), isFalse);

      await File('${tauriDir.path}/computers.json').writeAsString('[${' ' * (TauriFiles.maxBytes + 1)}]');
      r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: MemoryPrefsStore()).run();
      expect(r.outcome, MigrationOutcome.done);
      expect(r.unreadable, isTrue);
      expect(tauriFile('computers.json'), isFalse);
    });

    test('without a prefs store the computers move and prefs.json is kept', () async {
      await writeTauri(computers: [
        tauriEntry('d-1', 'Mac', [['10.0.0.2:7423', 'lan']], await sealed(tokA)),
      ], prefs: {'notify_done': false});
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform).run();
      expect(r.outcome, MigrationOutcome.done);
      expect(r.imported, ['d-1']);
      expect(r.prefsApplied, isFalse);
      expect(tauriFile('computers.json'), isFalse);
      expect(tauriFile('prefs.json'), isTrue);
    });

    test('only prefs.json left (every computer forgotten in Tauri): prefs move, file dropped', () async {
      await writeTauri(prefs: {'keep_connected': true, 'muted': ['/p/x']});
      final prefs = MemoryPrefsStore();
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: prefs).run();
      expect(r.outcome, MigrationOutcome.done);
      expect(r.prefsApplied, isTrue);
      expect(prefs.get(SettingsPrefs.keepConnected), isTrue);
      expect(MutedProjects(prefs).count, 0);
      expect(tauriFile('prefs.json'), isFalse);
    });

    test('a store write failure stops the run without dropping anything', () async {
      await writeTauri(computers: [
        tauriEntry('d-1', 'Mac', [['10.0.0.2:7423', 'lan']], await sealed(tokA)),
      ]);
      final prefs = MemoryPrefsStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: _FailingStore(), platform: platform, prefs: prefs).run();
      expect(r.outcome, MigrationOutcome.failed);
      expect(r.error, 'store: FileSystemException');
      expect(tauriFile('computers.json'), isTrue);
      expect(prefs.get(TauriMigration.doneKey), isFalse);
    });

    test('once the computers are moved, the Tauri WebView data goes too; files/, app_flutter/ and other prefs stay', () async {
      await writeTauri(computers: [
        tauriEntry('d-1', 'Mac', [['10.0.0.2:7423', 'lan']], await sealed(tokA)),
      ], prefs: {'notify_done': false});
      await writeWebViewLeftovers();
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: MemoryPrefsStore()).run();
      expect(r.outcome, MigrationOutcome.done);
      expect(r.imported, ['d-1']);
      expect(r.dropped.toSet(), {
        'computers.json',
        'prefs.json',
        'app_webview',
        'shared_prefs/WebViewChromiumPrefs.xml',
        'shared_prefs/AwOriginVisitLoggerPrefs.xml',
      });
      expectWebViewGone();
      expectNeighboursKept();
      expect(await store.token('d-1'), tokA);
      await store.close();
      expect(File(storePath).existsSync(), isTrue, reason: 'the Flutter store in files/ is untouched');
    });

    test('a later start that only cleans up also drops the WebView data', () async {
      await writeTauri(prefs: {'notify_done': false});
      await writeWebViewLeftovers();
      final prefs = MemoryPrefsStore({TauriMigration.doneKey.name: true});
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: prefs).run();
      expect(r.outcome, MigrationOutcome.cleanedUp);
      expect(r.dropped, containsAll(TauriFiles.webview));
      expectWebViewGone();
      expectNeighboursKept();
    });

    test('a run that stops before the computers are moved keeps the WebView data', () async {
      await writeTauri(computers: [
        tauriEntry('d-1', 'Mac', [['10.0.0.2:7423', 'lan']], await sealed(tokA)),
      ]);
      await writeWebViewLeftovers();
      platform.keyStoreDown = true;
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: MemoryPrefsStore()).run();
      expect(r.outcome, MigrationOutcome.retryLater);
      expect(Directory('${tauriDir.path}/app_webview').existsSync(), isTrue);
      expect(tauriFile('shared_prefs/WebViewChromiumPrefs.xml'), isTrue);
      expect(tauriFile('shared_prefs/AwOriginVisitLoggerPrefs.xml'), isTrue);
    });

    test('the WebView only data alone is not a migration (nothing to read)', () async {
      await writeWebViewLeftovers();
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: MemoryPrefsStore()).run();
      expect(r.outcome, MigrationOutcome.nothing);
      expect(Directory('${tauriDir.path}/app_webview').existsSync(), isTrue);
    });

    test('the report never holds a token', () async {
      await writeTauri(computers: [
        tauriEntry('d-1', 'Mac', [['10.0.0.2:7423', 'lan']], tokA),
      ]);
      final store = await openStore();
      final r = await TauriMigration(source: FileTauriSource(tauriDir.path), store: store, platform: platform, prefs: MemoryPrefsStore()).run();
      expect(r.toString(), isNot(contains(tokA)));
      expect(r.summary, isNot(contains(tokA)));
    });
  });

  group('ChannelTauriSource', () {
    const channel = MethodChannel('pd/migration');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('read and drop over the channel', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'read':
            return {'dir': '/data/user/0/com.zico.playdown.mobile', 'computers': '[]', 'prefs': null, 'oversize': ['prefs.json']};
          case 'drop':
            return (call.arguments as Map)['names'];
        }
        return null;
      });
      final s = ChannelTauriSource(android: true, fallback: () async => fail('no fallback'));
      final d = (await s.read())!;
      expect(d.dir, '/data/user/0/com.zico.playdown.mobile');
      expect(d.computers, '[]');
      expect(d.prefs, isNull);
      expect(d.hasPrefsFile, isTrue);
      expect(d.hasComputersFile, isTrue);
      final dropped = await s.drop(['computers.json', '../etc/passwd', 'prefs.json', 'files/computers.json']);
      expect(dropped, ['computers.json', 'prefs.json']);
      expect(calls.last.arguments, {'names': ['computers.json', 'prefs.json']}, reason: 'only Tauri names are sent');
    });

    test('the WebView names are sent over the channel, nothing near them', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return (call.arguments as Map)['names'];
      });
      final s = ChannelTauriSource(android: true, fallback: () async => fail('no fallback'));
      final dropped = await s.drop([
        ...TauriFiles.webview,
        'shared_prefs/FlutterSharedPreferences.xml',
        'shared_prefs',
        'app_flutter',
        'app_webview/../files',
      ]);
      expect(dropped, TauriFiles.webview);
      expect(calls.single.arguments, {'names': TauriFiles.webview});
    });

    test('nothing there = null', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      expect(await ChannelTauriSource(android: true).read(), isNull);
    });

    test('channel not registered: falls back to file access on the data folder', () async {
      await File('${root.path}/computers.json').writeAsString('[]');
      final s = ChannelTauriSource(android: true, fallback: () async => FileTauriSource(root.path));
      final d = (await s.read())!;
      expect(d.computers, '[]');
      expect(await s.drop(['computers.json']), ['computers.json']);
      expect(File('${root.path}/computers.json').existsSync(), isFalse);
    });

    test('not Android: nothing to migrate, the channel is never called', () async {
      var called = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        called = true;
        return null;
      });
      final s = ChannelTauriSource(android: false);
      expect(await s.read(), isNull);
      expect(await s.drop(['computers.json']), isEmpty);
      expect(called, isFalse);
    });
  });

  group('FileTauriSource.drop', () {
    test('the WebView tree goes without following links; a Tauri file name that is a folder stays', () async {
      final outside = await Directory.systemTemp.createTemp('w7v1-outside-');
      addTearDown(() async {
        if (await outside.exists()) await outside.delete(recursive: true);
      });
      await File('${outside.path}/keep.txt').writeAsString('keep');
      await Directory('${root.path}/app_webview/Default').create(recursive: true);
      await File('${root.path}/app_webview/Default/Cookies').writeAsString('c');
      await Link('${root.path}/app_webview/Default/out').create(outside.path);
      await Directory('${root.path}/computers.json').create();

      final dropped = await FileTauriSource(root.path).drop(['app_webview', 'computers.json', 'files']);
      expect(dropped, ['app_webview']);
      expect(Directory('${root.path}/app_webview').existsSync(), isFalse);
      expect(File('${outside.path}/keep.txt').existsSync(), isTrue, reason: 'a link inside is removed, not followed');
      expect(Directory('${root.path}/computers.json').existsSync(), isTrue);
    });

    test('app_webview that is itself a link: only the link goes', () async {
      final outside = await Directory.systemTemp.createTemp('w7v1-outside-');
      addTearDown(() async {
        if (await outside.exists()) await outside.delete(recursive: true);
      });
      await File('${outside.path}/keep.txt').writeAsString('keep');
      await Link('${root.path}/app_webview').create(outside.path);
      expect(await FileTauriSource(root.path).drop(['app_webview']), ['app_webview']);
      expect(FileSystemEntity.typeSync('${root.path}/app_webview', followLinks: false), FileSystemEntityType.notFound);
      expect(File('${outside.path}/keep.txt').existsSync(), isTrue);
    });
  });

  group('runTauriMigrationAtStart', () {
    test('never throws and never holds the start past the limit', () async {
      final store = await openStore();
      final r = await runTauriMigrationAtStart(
        store: store,
        platform: platform,
        source: _HangingSource(),
        limit: const Duration(milliseconds: 50),
      );
      expect(r.outcome, MigrationOutcome.failed);
      expect(r.error, 'timeout');
    });

    test('a channel error is a failed report', () async {
      final store = await openStore();
      final r = await runTauriMigrationAtStart(store: store, platform: platform, source: _ThrowingSource());
      expect(r.outcome, MigrationOutcome.failed);
      expect(r.error, 'read: io');
    });

    test('end to end with a real file source', () async {
      await writeTauri(computers: [
        tauriEntry('d-1', 'Mac', [['10.0.2.2:7499', 'lan']], await sealed(tokA)),
      ]);
      final store = await openStore();
      final prefs = MemoryPrefsStore();
      final r = await runTauriMigrationAtStart(store: store, platform: platform, prefs: prefs, source: FileTauriSource(tauriDir.path));
      expect(r.outcome, MigrationOutcome.done);
      expect(store.all.single.addrs.single.addr, '10.0.2.2:7499');
      expect(await store.token('d-1'), tokA);
    });
  });
}

class _HangingSource implements TauriSource {
  @override
  Future<TauriData?> read() => Completer<TauriData?>().future;

  @override
  Future<List<String>> drop(List<String> names) async => const [];
}

class _ThrowingSource implements TauriSource {
  @override
  Future<TauriData?> read() async => throw PlatformException(code: 'io');

  @override
  Future<List<String>> drop(List<String> names) async => const [];
}

class _FailingStore implements ComputerStore {
  @override
  List<SavedComputer> get all => const [];

  @override
  Stream<List<SavedComputer>> changes() => const Stream.empty();

  @override
  Future<void> add(SavedComputer c, String token) async => throw const FileSystemException('disk full');

  @override
  Future<String?> token(String id) async => null;

  @override
  Future<void> update(String id,
          {String? alias,
          ComputerColor? color,
          String? access,
          bool? keepConnected,
          bool? wifiToo,
          DateTime? lastOnline,
          String? lastAddr,
          String? version,
          int? proto,
          List<SavedAddr>? addrs,
          String? node}) async {}

  @override
  Future<void> setMembers(String master, List<Member> members) async {}

  @override
  Future<void> forget(String id) async {}
}

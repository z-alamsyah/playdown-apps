// Offline copies: what is fetched and what is not, breaks, no room, what the
// screens read from them while the computer is offline, and the switch.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/features/downloads/data/download_source.dart';
import 'package:playdown_mobile/features/editor/data/doc_store.dart';
import 'package:playdown_mobile/features/editor/data/editor_link.dart';
import 'package:playdown_mobile/features/files/ui/files_providers.dart';
import 'package:playdown_mobile/features/files/ui/memory_files_port.dart';
import 'package:playdown_mobile/features/housekeeping/device.dart';
import 'package:playdown_mobile/features/housekeeping/limits.dart' show mb;
import 'package:playdown_mobile/features/offline_copy/data/copy_source.dart';
import 'package:playdown_mobile/features/offline_copy/data/copy_store.dart';
import 'package:playdown_mobile/features/offline_copy/data/offline_copies.dart';
import 'package:playdown_mobile/features/offline_copy/ui/copy_dialog.dart';
import 'package:playdown_mobile/features/offline_copy/ui/copy_strip.dart';
import 'package:playdown_mobile/features/offline_copy/ui/copy_texts.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const project = FilesRoot('m1', '/w/app');

/// The computer: files by relative path.
class Computer {
  final files = <String, (String, int)>{};
  final refused = <String, DownloadRefusal>{};
  final asked = <String>[];
  int lists = 0;
  Object? noList;

  /// Connections for `b.txt` break after this many bytes in all.
  int? breakAfter;
  Completer<void>? hold;

  void write(String rel, String text, [int at = 1]) => files[rel] = (text, at);
}

class FakeCopySource implements CopySource {
  FakeCopySource(this.on);
  final Computer on;
  bool closed = false;

  @override
  Future<CopyList> list(String root) async {
    on.lists++;
    if (on.noList != null) throw on.noList!;
    return CopyList([
      for (final e in on.files.entries) CopyFile(rel: e.key, size: utf8.encode(e.value.$1).length, changed: e.value.$2),
    ]);
  }

  @override
  Future<DownloadPart> open(String path, {int from = 0, String? tag}) async {
    final rel = path.substring('/w/app/'.length);
    on.asked.add(from == 0 ? rel : '$rel@$from');
    await on.hold?.future;
    if (closed) throw const SocketException('closed');
    if (on.refused[rel] case final why?) throw DownloadRefused(why);
    final f = on.files[rel];
    if (f == null) throw const DownloadRefused(DownloadRefusal.gone);
    final all = utf8.encode(f.$1);
    final now = '"${all.length.toRadixString(16)}-${f.$2.toRadixString(16)}"';
    final start = tag == now ? from : 0;
    Stream<List<int>> bytes() async* {
      for (var i = start; i < all.length; i++) {
        if (on.breakAfter case final n? when rel == 'b.txt') {
          if (n == 0) throw const SocketException('broken');
          on.breakAfter = n - 1;
        }
        yield [all[i]];
      }
    }

    return DownloadPart(from: start, total: all.length, tag: now, bytes: bytes());
  }

  @override
  void close() => closed = true;
}

class Device implements HousekeepingDevice {
  int? freeNow;
  @override
  Future<int?> ram() async => null;
  @override
  Future<int?> used() async => null;
  @override
  Future<int?> free() async => freeNow;
  @override
  Future<Map<String, int>?> usage() async => null;
  @override
  Future<bool> clearWebCache() async => false;
}

class OfflineLink implements EditorLink {
  const OfflineLink();
  @override
  bool get online => false;
  @override
  bool get viewOnly => false;
  @override
  Future<Object?> rpc(String cmd, Map<String, dynamic> args, {Duration timeout = const Duration(seconds: 30)}) async =>
      throw StateError('offline');
  @override
  void Function() on(String ev, void Function(Map<String, dynamic> ev) fn) => () {};
}

void main() {
  late Directory dir;
  late CopyStore store;
  late Computer mac;
  late MemoryFilesPort port;
  late Device device;
  late ProviderContainer c;

  Future<CopyStore> reopen() => CopyStore.open(dir, factory: databaseFactoryFfi);

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
      copyStoreProvider.overrideWithValue(store),
      copySourceProvider.overrideWith((ref, _) => () => FakeCopySource(mac)),
      copyDeviceProvider.overrideWithValue(device),
      copyTimesProvider.overrideWithValue(const CopyTimes(
        start: Duration.zero,
        settle: Duration.zero,
        apart: Duration.zero,
        pause: Duration.zero,
        again: Duration(milliseconds: 20),
        part: 16,
      )),
      filesPortProvider.overrideWith((ref, _) => port),
      filesComputerNameProvider.overrideWith((ref, _) => 'Mac'),
      editorLinkProvider.overrideWith((ref, _) => const OfflineLink()),
    ]);
    c.listen(offlineCopiesProvider, (_, _) {});
    return c;
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('pd_copies_');
    store = await reopen();
    mac = Computer()
      ..write('README.md', '# app')
      ..write('src/a.dart', 'aaaa')
      ..write('src/deep/b.dart', 'é')
      ..write('src2/c.txt', '');
    port = MemoryFilesPort();
    device = Device();
    c = container();
  });
  tearDown(() async {
    c.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await store.close();
    dir.deleteSync(recursive: true);
  });

  OfflineCopy? now() => c.read(offlineCopyProvider(project));
  Future<void> until(bool Function() ok, String what) async {
    for (var i = 0; i < 400; i++) {
      if (ok()) return;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    fail('$what: ${now()?.phase} ${now()?.problem}');
  }

  Future<void> synced() => until(() => now()?.phase == CopyPhase.synced, 'synced');
  Future<String?> text(String rel) async => (await store.fileAt('m1', '/w/app/$rel'))?.text();
  int onDisk() => dir.listSync(recursive: true).whereType<File>().where((f) => !f.path.contains('copies.db')).length;

  test('a project is fetched once, then only what changed', () async {
    final copies = c.read(offlineCopiesProvider.notifier);
    final plan = await copies.measure(project);
    expect((plan.files, plan.bytes, plan.fits), (4, 11, true));
    expect(now(), isNull, reason: 'asking for the size keeps nothing');
    await copies.keep(project);
    await synced();
    expect((now()!.files, now()!.bytes), (4, 11));
    expect(await text('src/deep/b.dart'), 'é');
    expect((await store.fileAt('m1', '/w/app/src/a.dart'))!.stamp, '1-4', reason: "the computer's own stamp");

    mac.asked.clear();
    mac.write('src/a.dart', 'new', 2);
    mac.write('src/d.dart', 'd');
    mac.files.remove('README.md');
    final lists = mac.lists;
    port.emitChange(['/w/app/node_modules/x/y.js']);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(mac.lists, lists, reason: 'not part of the copy');
    port.emitChange(['/w/app/src/a.dart']);
    await until(() => mac.lists > lists && now()?.phase == CopyPhase.synced && now()!.bytes == 6, 'the change');
    expect(mac.asked.toSet(), {'src/a.dart', 'src/d.dart'});
    expect(await text('src/a.dart'), 'new');
    expect(await text('README.md'), isNull);
    expect(onDisk(), 4, reason: 'the old version and the deleted file are gone');
  });

  test('a break: what came stays, the rest follows, a file goes on where it stopped', () async {
    mac
      ..files.clear()
      ..write('a.txt', 'abc')
      ..write('b.txt', 'x' * 50)
      ..breakAfter = 20;
    await c.read(offlineCopiesProvider.notifier).keep(project);
    await until(() => mac.asked.any((a) => a.startsWith('b.txt@')), 'goes on');
    port.setOnline(false);
    await until(() => now()?.phase == CopyPhase.behind, 'behind');
    expect(now()!.left, 1);
    expect(await text('a.txt'), 'abc');
    expect(await text('b.txt'), isNull, reason: 'never half a file');
    // The app starts again with the computer still away.
    c.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    c = container();
    await until(() => now() != null, 'known after a restart');
    expect(now()!.phase, CopyPhase.waiting);
    mac
      ..breakAfter = null
      ..asked.clear();
    port.setOnline(true);
    await synced();
    expect(mac.asked, ['b.txt@20'], reason: 'where it stopped');
    expect(onDisk(), 2);
  });

  test('a big file goes on where it stopped, also after a restart; a changed one starts over', () async {
    mac
      ..files.clear()
      ..write('b.txt', 'x' * 100)
      ..breakAfter = 40;
    await c.read(offlineCopiesProvider.notifier).keep(project);
    await until(() => mac.breakAfter == 0, 'broke');
    port.setOnline(false);
    await until(() => now()?.phase == CopyPhase.behind, 'behind');
    expect(await text('b.txt'), isNull, reason: 'not to be read before it is whole');
    c.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await store.close();
    store = await reopen();
    expect((await store.partsOf((await store.all()).single.id)).single.done, 40);
    mac
      ..breakAfter = null
      ..asked.clear();
    c = container();
    await until(() => now() != null, 'known');
    // 60 bytes are missing, not 100.
    device.freeNow = OfflineCopies.reserve + 70;
    port.setOnline(true);
    await synced();
    expect(mac.asked, ['b.txt@40']);
    expect(await text('b.txt'), 'x' * 100);
    expect((onDisk(), (await store.partsOf(1)).length), (1, 0));

    // Again, and it changes on the computer meanwhile.
    device.freeNow = null;
    mac
      ..write('b.txt', 'y' * 100, 2)
      ..breakAfter = 40;
    port.emitChange(['/w/app/b.txt']);
    await until(() => mac.breakAfter == 0, 'broke again');
    port.setOnline(false);
    await until(() => now()?.phase == CopyPhase.behind, 'behind again');
    expect(await text('b.txt'), 'x' * 100, reason: 'the version before stays until then');
    mac
      ..write('b.txt', 'z' * 90, 3)
      ..breakAfter = null
      ..asked.clear();
    port.setOnline(true);
    await until(() => now()?.phase == CopyPhase.synced && now()!.bytes == 90, 'the new one');
    expect(mac.asked, ['b.txt']);
    expect(await text('b.txt'), 'z' * 90);
    expect(onDisk(), 1);
  });

  test('the app goes while a big file is on its way: what came stays', () async {
    mac
      ..files.clear()
      ..write('b.txt', 'x' * 100)
      ..breakAfter = 40;
    await c.read(offlineCopiesProvider.notifier).keep(project);
    await until(() => mac.breakAfter == 0, 'broke');
    c.dispose(); // in the middle of its tries
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((await store.partsOf(1)).single.done, 40);
    expect(onDisk(), 1);
    c = container();
  });

  test('the text of the copy is searched as the computer does', () async {
    mac
      ..write('src/a.dart', 'one\n  Needle here\nnothing')
      ..write('src/deep/b.dart', 'needle ${'x' * 300}')
      ..write('src2/c.txt', 'NEEDLE');
    await c.read(offlineCopiesProvider.notifier).keep(project);
    await synced();
    final all = (await store.search('m1', '/w/app', 'needle'))!;
    expect(
      [for (final h in all) (h.path, h.line)],
      [('/w/app/src/a.dart', 1), ('/w/app/src/deep/b.dart', 0), ('/w/app/src2/c.txt', 0)],
    );
    expect(all.first.text, 'Needle here');
    expect(all[1].text.length, 200);
    expect([for (final h in (await store.search('m1', '/w/app/src', 'NEEDLE'))!) h.path], hasLength(2));
    expect(await store.search('m1', '/w/app', 'nowhere'), isEmpty);
    expect(await store.search('m1', '/w/other', 'needle'), isNull);
    expect(await store.search('m2', '/w/app', 'needle'), isNull);
  });

  test('copies kept by an older version of the app are still there', () async {
    final old = Directory('${dir.path}/old')..createSync();
    final db = await databaseFactoryFfi.openDatabase('${old.path}/copies.db');
    await db.execute(
      'CREATE TABLE copies(id INTEGER PRIMARY KEY AUTOINCREMENT, computer TEXT NOT NULL, root TEXT NOT NULL, '
      'synced INTEGER, skipped INTEGER NOT NULL DEFAULT 0, UNIQUE(computer, root))',
    );
    await db.execute(
      'CREATE TABLE files(copy INTEGER NOT NULL, dir TEXT NOT NULL, name TEXT NOT NULL, size INTEGER NOT NULL, '
      'changed INTEGER NOT NULL, file INTEGER NOT NULL, PRIMARY KEY(copy, dir, name)) WITHOUT ROWID',
    );
    await db.execute("INSERT INTO copies(computer, root, synced) VALUES ('m1', '/w/app', 5)");
    await db.execute("INSERT INTO files VALUES (1, '', 'a', 1, 1, 7)");
    await db.setVersion(1);
    await db.close();
    final s = await CopyStore.open(old, factory: databaseFactoryFfi);
    expect((await s.all()).single.files, 1);
    expect(await s.partsOf(1), isEmpty);
    expect(await s.newFile(1), 8);
    await s.close();
  });

  test('no room, an unreadable file, a folder that is gone, an old companion', () async {
    final copies = c.read(offlineCopiesProvider.notifier);
    device.freeNow = 100 * mb;
    expect((await copies.measure(project)).fits, isFalse);
    await copies.keep(project);
    await until(() => now()?.phase == CopyPhase.noSpace, 'no space');
    expect(mac.asked, isEmpty);
    expect(now()!.need, 100 * mb + 11);
    device.freeNow = 900 * mb;
    mac.refused['src/a.dart'] = DownloadRefusal.unreadable;
    copies.syncNow(project);
    await synced();
    expect((now()!.skipped, now()!.files), (1, 3));
    mac.noList = const DownloadRefused(DownloadRefusal.gone);
    copies.syncNow(project);
    await until(() => now()?.phase == CopyPhase.failed, 'gone');
    expect(now()!.problem, CopyProblem.gone);
    expect(await text('README.md'), '# app', reason: 'the copy stays');
    mac.noList = const DownloadRefused(DownloadRefusal.old);
    await expectLater(copies.measure(project), throwsA(isA<CopyError>().having((e) => e.problem, 'why', CopyProblem.old)));
  });

  test('turned off while it syncs: nothing of it stays', () async {
    mac.hold = Completer();
    final copies = c.read(offlineCopiesProvider.notifier);
    await copies.keep(project);
    await until(() => mac.asked.isNotEmpty, 'started');
    await copies.remove(project);
    mac.hold!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(now(), isNull);
    expect(onDisk(), 0);
    expect(await store.all(), isEmpty);
    // And again from nothing; then the computer is forgotten.
    mac.hold = null;
    await copies.keep(project);
    await synced();
    await copies.forget('m1');
    expect((now(), onDisk()), (null, 0));
  });

  test('offline: folders and files are read from the copy', () async {
    await c.read(offlineCopiesProvider.notifier).keep(project);
    await synced();
    port.setOnline(false);
    Future<List<String>> names(String path) async {
      final at = FilesDir('m1', '/w/app', path);
      final sub = c.listen(filesFolderProvider(at), (_, _) {});
      await until(() => c.read(filesFolderProvider(at)).loaded, 'listed');
      final all = [for (final e in c.read(filesFolderProvider(at)).entries) e.isDir ? '${e.name}/' : e.name];
      sub.close();
      return all;
    }

    expect(await names('/w/app'), ['src/', 'src2/', 'README.md']);
    expect(await names('/w/app/src'), ['deep/', 'a.dart']);
    expect(await store.pathsUnder('m1', '/w/app/src'), ['/w/app/src/a.dart', '/w/app/src/deep/b.dart']);

    final docs = c.read(editorDocsProvider('m1'));
    final d = docs.open('/w/app/src/a.dart', root: '/w/app');
    await until(() => d.ready, 'opened');
    expect((d.content, d.stamp, d.keptAt != null), ('aaaa', '1-4', true));
    final none = docs.open('/w/app/ignored.env', root: '/w/app');
    await until(() => none.state == DocState.failed, 'not kept');
  });

  test('the list of the computer: names that leave the project are not taken', () {
    final l = parseCopyList({
      'files': [
        ['a/b.txt', 3, 1700000000000000001],
        ['../up.txt', 1, 1],
        ['/etc/passwd', 1, 1],
        ['a//b', 1, 1],
        ['', 1, 1],
      ],
      'skipped': 2,
    });
    expect(l.files.single.stamp, '1700000000000000001-3');
    expect(l.skipped, 2);
    expect(versionOf('"3-17979cfe362a0001"'), (size: 3, changed: 0x17979cfe362a0001));
    expect(versionOf('junk'), isNull);
  });

  testWidgets('the switch asks with the size first; the strip says how far it is', (t) async {
    final fake = _FakeCopies();
    port.online = true;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          offlineCopiesProvider.overrideWith(() => fake),
          filesPortProvider.overrideWith((ref, _) => port),
          filesComputerNameProvider.overrideWith((ref, _) => 'Mac'),
        ],
        child: MaterialApp(
          theme: buildPdTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  const CopyStrip(project),
                  TextButton(onPressed: () => showCopyDialog(context, project), child: const Text('open')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('copy-strip')), findsNothing);
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('copy-switch')));
    await t.pumpAndSettle();
    expect(find.textContaining('240.0 MB in total (1,200 files)'), findsOneWidget);
    expect(find.textContaining('12.0 GB free'), findsOneWidget);
    expect(find.textContaining('mobile data'), findsOneWidget);
    await t.tap(find.text(CopyTexts.cancel));
    await t.pumpAndSettle();
    expect(fake.state, isEmpty);
    await t.tap(find.byKey(const ValueKey('copy-switch')));
    await t.pumpAndSettle();
    await t.tap(find.text(CopyTexts.keep));
    await t.pumpAndSettle();
    expect(find.text('Syncing · 340 of 1,200 files'), findsNWidgets(2), reason: 'in the dialog and the strip');
    expect(find.byType(CopyProgress), findsNWidgets(2));
    await t.tap(find.byKey(const ValueKey('copy-switch')));
    await t.pumpAndSettle();
    await t.tap(find.text(CopyTexts.remove));
    await t.pumpAndSettle();
    expect(fake.state, isEmpty);
    expect(t.takeException(), isNull);
  });

  test('the words for every state', () {
    final at = DateTime(2026, 12, 27, 12);
    String s(OfflineCopy c, {bool online = true}) =>
        CopyTexts.state(c, online: online, computer: 'Mac', now: at.add(const Duration(minutes: 5)));
    expect(s(const OfflineCopy()), 'Waiting to sync');
    expect(s(OfflineCopy(phase: CopyPhase.synced, synced: at)), 'Synced · 5 min ago');
    expect(s(OfflineCopy(phase: CopyPhase.synced, synced: at), online: false), 'Computer offline · last synced 5 min ago');
    expect(s(OfflineCopy(phase: CopyPhase.synced, synced: at, skipped: 3)), 'Synced · 3 files skipped');
    expect(s(const OfflineCopy(phase: CopyPhase.behind, left: 12)), 'Out of date · 12 files to sync');
    expect(s(const OfflineCopy(phase: CopyPhase.noSpace, need: 240 * mb)), 'Not enough space · needs 240.0 MB more');
    expect(s(const OfflineCopy(phase: CopyPhase.failed, problem: CopyProblem.old)), contains('Update playdown-remote on Mac'));
  });
}

class _FakeCopies extends OfflineCopies {
  @override
  Map<FilesRoot, OfflineCopy> build() => const {};
  @override
  Future<CopyPlan> measure(FilesRoot project) async =>
      const CopyPlan(files: 1200, bytes: 240 * mb, free: 12 * 1024 * mb);
  @override
  Future<void> keep(FilesRoot project) async => state = {
    project: const OfflineCopy(phase: CopyPhase.syncing, done: 340, total: 1200, doneBytes: 60 * mb, totalBytes: 240 * mb),
  };
  @override
  Future<void> remove(FilesRoot project) async => state = const {};
}

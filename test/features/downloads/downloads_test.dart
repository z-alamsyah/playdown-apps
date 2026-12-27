import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/features/downloads/data/download_source.dart';
import 'package:playdown_mobile/features/downloads/data/downloads.dart';
import 'package:playdown_mobile/features/downloads/data/file_saver.dart';
import 'package:playdown_mobile/features/downloads/ui/download_texts.dart';
import 'package:playdown_mobile/features/downloads/ui/downloads_overlay.dart';
import 'package:playdown_mobile/features/files/ui/files_providers.dart';

class MemorySaver implements FileSaver {
  final files = <int, List<int>>{};
  final names = <int, String>{};
  final kept = <String, List<int>>{};
  final opened = <String>[];
  int discarded = 0;
  SaveError? broken;
  bool opens = true;

  @override
  Future<int> create(String name) async {
    final id = names.length + 1;
    names[id] = name;
    files[id] = [];
    return id;
  }

  @override
  Future<void> write(int id, Uint8List bytes) async {
    if (broken != null) throw broken!;
    files[id]!.addAll(bytes);
  }

  @override
  Future<SavedFile> finish(int id) async {
    kept[names[id]!] = files.remove(id)!;
    return SavedFile(uri: 'content://${names[id]}', name: names[id]!, place: 'Download/Playdown');
  }

  @override
  Future<void> discard(int id) async {
    discarded++;
    files.remove(id);
  }

  @override
  Future<bool> open(String uri) async {
    opened.add(uri);
    return opens;
  }

  @override
  Future<bool> share(String uri) async => true;
}

typedef Answer = FutureOr<DownloadPart> Function(int from, String? tag);

class FakeSource implements DownloadSource {
  FakeSource(this.answers, this.asked);
  final List<Answer> answers;
  final List<(int, String?)> asked;
  bool closed = false;

  @override
  Future<DownloadPart> open(String path, {int from = 0, String? tag}) async {
    asked.add((from, tag));
    if (answers.isEmpty) throw const SocketException('gone');
    return answers.removeAt(0)(from, tag);
  }

  @override
  void close() => closed = true;
}

void main() {
  late MemorySaver saver;
  late List<Answer> answers;
  late List<(int, String?)> asked;
  late List<FakeSource> sources;

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
      fileSaverProvider.overrideWithValue(saver),
      downloadPauseProvider.overrideWithValue(Duration.zero),
      filesComputerNameProvider.overrideWith((ref, _) => 'Mac'),
      downloadSourceProvider.overrideWith((ref, _) => () {
        final s = FakeSource(answers, asked);
        sources.add(s);
        return s;
      }),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    saver = MemorySaver();
    answers = [];
    asked = [];
    sources = [];
  });

  Stream<List<int>> broken(List<int> first) async* {
    yield first;
    throw const HttpException('closed');
  }

  Answer whole(List<int> b, {String tag = 'v1'}) =>
      (from, _) => DownloadPart(from: from, total: b.length, tag: tag, bytes: Stream.value(b.sublist(from)));

  Future<void> over(ProviderContainer c) async {
    for (var i = 0; i < 200 && c.read(downloadsProvider).any((d) => !d.over); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }

  test('goes on where it stopped, and is there only when whole', () async {
    final c = container();
    answers = [(_, _) => DownloadPart(from: 0, total: 6, tag: 'v1', bytes: broken([1, 2])), whole([1, 2, 3, 4, 5, 6])];
    c.read(downloadsProvider.notifier).start('m', '/p/app.apk');
    await over(c);
    expect(asked, [(0, null), (2, 'v1')]);
    expect(saver.kept, {'app.apk': [1, 2, 3, 4, 5, 6]});
    expect(c.read(downloadsProvider).single.phase, DownloadPhase.done);
    expect(sources.single.closed, isTrue);
  });

  test('a file that changed meanwhile starts over; an empty one is fine', () async {
    final c = container();
    answers = [
      (_, _) => DownloadPart(from: 0, total: 6, tag: 'v1', bytes: broken([1, 2])),
      (_, _) => DownloadPart(from: 0, total: 1, tag: 'v2', bytes: Stream.value([9])),
    ];
    c.read(downloadsProvider.notifier).start('m', '/p/a.txt');
    await over(c);
    expect(saver.kept['a.txt'], [9]);
    expect(saver.discarded, 1);
    answers = [whole([])];
    c.read(downloadsProvider.notifier).start('m', '/p/empty');
    await over(c);
    expect(saver.kept['empty'], isEmpty);
    expect(c.read(downloadsProvider).single.path, '/p/empty', reason: 'the finished one made room');
  });

  test('gives up after a while, and leaves nothing behind', () async {
    final c = container();
    c.read(downloadsProvider.notifier).start('m', '/p/a');
    await over(c);
    expect(asked.length, Downloads.tries);
    expect(c.read(downloadsProvider).single.phase, DownloadPhase.failed);
    answers = [(_, _) => throw const DownloadRefused(DownloadRefusal.gone)];
    c.read(downloadsProvider.notifier).retry(1);
    await over(c);
    expect(c.read(downloadsProvider).single.error, DownloadRefusal.gone);
    saver.broken = const SaveError('full');
    answers = [whole([1])];
    c.read(downloadsProvider.notifier).start('m', '/p/a');
    await over(c);
    expect((c.read(downloadsProvider).single.error! as SaveError).code, 'full');
    expect(saver.files, isEmpty);
    expect(saver.kept, isEmpty);
  });

  test('cancelled: the connection ends and the piece goes', () async {
    final c = container();
    final more = StreamController<List<int>>();
    answers = [(_, _) => DownloadPart(from: 0, total: 9, bytes: more.stream)];
    final all = c.read(downloadsProvider.notifier)..start('m', '/p/a');
    more.add([1]);
    await pumpEventQueue();
    all.remove(1);
    expect(sources.single.closed, isTrue);
    more.addError(const HttpException('closed')); // as a closed client does
    await pumpEventQueue();
    expect(saver.discarded, 1);
    expect(c.read(downloadsProvider), isEmpty);
    expect(asked.length, 1);
  });

  test('three at once, the same file once', () async {
    final c = container();
    final hold = Completer<DownloadPart>();
    answers = [for (var i = 0; i < 5; i++) (_, _) => hold.future];
    final all = c.read(downloadsProvider.notifier);
    for (final p in ['/a', '/b', '/c', '/d', '/a']) {
      all.start('m', p);
    }
    expect(c.read(downloadsProvider).length, 4);
    expect(sources.length, 3);
  });

  test('what the computer answers', () {
    expect(refusalOf(403, 'outside the folders open in Playdown'), DownloadRefusal.notAllowed);
    expect(refusalOf(403, 'this computer does not let Playdown read it'), DownloadRefusal.unreadable);
    expect(refusalOf(503, ''), isNull);
  });

  testWidgets('the card: how far, cancel, then where it is', (t) async {
    final c = container();
    final more = StreamController<List<int>>();
    answers = [(_, _) => DownloadPart(from: 0, total: 4096, bytes: more.stream)];
    final popups = OpenPopups();
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      // Above the navigator, as in app.dart: no Overlay there.
      child: MaterialApp(
        home: const SizedBox.expand(),
        navigatorObservers: [popups],
        builder: (_, child) => DownloadsOverlay(popups: popups, child: child!),
      ),
    ));
    expect(find.byType(DownloadCard), findsNothing, reason: 'nothing by itself');
    c.read(downloadsProvider.notifier).start('m', '/p/film.mp4');
    await t.pump();
    await t.pump();
    expect(find.text('film.mp4'), findsOneWidget);
    expect(find.textContaining(' of '), findsOneWidget);
    expect(find.text(DownloadTexts.cancel), findsOneWidget);
    // Over everything, so out of the way of a sheet.
    final nav = t.state<NavigatorState>(find.byType(Navigator));
    unawaited(showModalBottomSheet<void>(context: nav.context, builder: (_) => const Text('sheet')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('sheet'), findsOneWidget);
    expect(find.byType(DownloadCard).hitTestable(), findsNothing);
    nav.pop();
    await t.pump();
    expect(find.text('film.mp4').hitTestable(), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byIcon(PdIcons.down));
    await t.pump();
    expect(find.byType(DownloadCard), findsNothing);
    more.add(List.filled(4096, 1));
    unawaited(more.close());
    await t.runAsync(pumpEventQueue); // a stream's end needs the real clock
    await t.pump();
    expect(find.text('Saved in Download/Playdown'), findsOneWidget);
    saver.opens = false;
    await t.tap(find.text(DownloadTexts.open));
    await t.pump();
    expect(saver.opened, ['content://film.mp4']);
    expect(find.text(DownloadTexts.noApp), findsOneWidget);
    await t.tap(find.byIcon(PdIcons.close));
    await t.pump();
    expect(find.byType(DownloadCard), findsNothing);
  });
}

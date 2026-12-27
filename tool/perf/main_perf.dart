// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
// The app driving itself, for measuring on a device or emulator (profile
// build): starts, opens long chats, scrolls, changes pages, and prints how
// long each step and its frames took.
//
//   --dart-define=PERF_ADDR=10.0.2.2:7533 --dart-define=PERF_DT=<device token>

import 'dart:async';
import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:playdown_mobile/data/providers.dart' show chatStoreProvider, chatSyncHubProvider;
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/features/browser/data/browser_controller.dart';
import 'package:playdown_mobile/features/editor/data/doc_store.dart';
import 'package:playdown_mobile/features/files/ui/files_providers.dart';
import 'package:playdown_mobile/features/housekeeping/device.dart';
import 'package:playdown_mobile/features/housekeeping/limits.dart';
import 'package:playdown_mobile/features/housekeeping/providers.dart';
import 'package:playdown_mobile/features/offline_copy/data/offline_copies.dart';
import 'package:playdown_mobile/main.dart' as app;
import 'package:sqflite/sqflite.dart';

const _addr = String.fromEnvironment('PERF_ADDR');
const _dt = String.fromEnvironment('PERF_DT');
/// Which parts run: `adb shell setprop debug.pdperf heavy,busy` (empty = all
/// of normal, heavy, monster, busy, pages).
Set<String> _parts = const {};
bool _part(String p) => _parts.isEmpty || _parts.contains(p);

final _frames = <FrameTiming>[];
final _clock = Stopwatch()..start();
void _say(String s) => debugPrint('PERF $s');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  final f = File('${dir.path}/computers.json');
  if (!f.existsSync()) {
    f.writeAsStringSync(jsonEncode([
      {
        'id': 'perf',
        'name': 'Perf Mac',
        'addrs': [
          {'addr': _addr, 'kind': 'lan'},
        ],
        'token': _dt,
        'access': 'full',
        'added': 1798000000,
      },
    ]));
  }
  SchedulerBinding.instance.addTimingsCallback(_frames.addAll);
  final t = _clock.elapsedMilliseconds;
  await app.main();
  _say('main() took ${_clock.elapsedMilliseconds - t} ms');
  unawaited(_run());
}

Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

Element? _find(bool Function(Widget w) test) {
  Element? hit;
  void visit(Element e) {
    if (e.widget case final Offstage o when o.offstage) return;
    if (e.widget case final TickerMode m when !m.enabled) return;
    if (test(e.widget)) hit = e; // the last one is on top
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return hit;
}

List<String> _all(bool Function(Widget w) test) {
  final out = <String>[];
  void visit(Element e) {
    if (e.widget case final TickerMode m when !m.enabled) return;
    if (test(e.widget)) {
      final up = <String>[];
      e.visitAncestorElements((a) {
        final n = '${a.widget.runtimeType}';
        if (a is StatefulElement && !n.startsWith('_')) up.add(n);
        return up.length < 4;
      });
      out.add('${e.widget.runtimeType} < ${up.join(' < ')}');
    }
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return out;
}

Element? _text(String s) => _find((w) => (w is Text && w.data == s) || (w is RichText && w.text.toPlainText() == s));

Future<bool> _until(bool Function() ok, {int ms = 20000}) async {
  final end = _clock.elapsedMilliseconds + ms;
  while (_clock.elapsedMilliseconds < end) {
    if (ok()) return true;
    await _wait(8);
  }
  return false;
}

int _ptr = 900;
Future<void> _tapAt(Offset at) async {
  final p = ++_ptr;
  final b = GestureBinding.instance;
  b.handlePointerEvent(PointerDownEvent(pointer: p, position: at));
  await _wait(20);
  b.handlePointerEvent(PointerUpEvent(pointer: p, position: at));
}

Future<bool> _tap(String text) async {
  if (!await _until(() => _text(text) != null, ms: 15000)) {
    _say('!! no "$text" on screen');
    return false;
  }
  await Scrollable.ensureVisible(_text(text)!, alignment: .4);
  await _wait(50);
  final box = _text(text)!.renderObject! as RenderBox;
  await _tapAt(box.localToGlobal(box.size.center(Offset.zero)));
  return true;
}

Future<void> _fling(Offset at, double dy) async {
  final p = ++_ptr;
  final b = GestureBinding.instance;
  var pos = at;
  var t = Duration(milliseconds: _clock.elapsedMilliseconds);
  b.handlePointerEvent(PointerDownEvent(pointer: p, position: pos, timeStamp: t));
  for (var i = 0; i < 10; i++) {
    await _wait(8);
    t = Duration(milliseconds: _clock.elapsedMilliseconds);
    pos += Offset(0, dy / 10);
    b.handlePointerEvent(PointerMoveEvent(pointer: p, position: pos, delta: Offset(0, dy / 10), timeStamp: t));
  }
  b.handlePointerEvent(PointerUpEvent(pointer: p, position: pos, timeStamp: t));
}

/// Runs [act], waits for [ready], then prints the wall time and the frames.
Future<void> _step(String name, Future<void> Function() act, {bool Function()? ready, int settle = 1200}) async {
  await _wait(300);
  _frames.clear();
  final from = Timeline.now, t0 = _clock.elapsedMilliseconds;
  await act();
  final ok = ready == null || await _until(ready);
  await SchedulerBinding.instance.endOfFrame;
  final wall = _clock.elapsedMilliseconds - t0;
  await _wait(settle);
  final to = Timeline.now;
  await _wait(1100); // timings come in batches of up to a second
  final ui = [for (final f in _frames) f.buildDuration.inMicroseconds / 1000]..sort();
  final gpu = [for (final f in _frames) f.rasterDuration.inMicroseconds / 1000]..sort();
  String q(List<double> v) =>
      v.isEmpty ? '-' : 'p50 ${v[v.length ~/ 2].toStringAsFixed(1)} p90 ${v[v.length * 9 ~/ 10].toStringAsFixed(1)} max ${v.last.toStringAsFixed(0)}';
  final sum = ui.fold(0.0, (a, b) => a + b);
  if (SchedulerBinding.instance.transientCallbackCount > 0) {
    _say('   still animating: ${_all((w) => w is ProgressIndicator || w is AnimatedWidget && w.listenable is AnimationController && (w.listenable as AnimationController).isAnimating).join(', ')}');
  }
  _say('${name.padRight(26)} ready ${ok ? wall : 'NEVER'} ms | ui ${q(ui)} sum ${sum.toStringAsFixed(0)} '
      'late ${ui.where((x) => x > 16).length}/${ui.length} | raster ${q(gpu)} | rss ${ProcessInfo.currentRss ~/ 1048576} MB | us $from $to');
}

/// The sessions list with its idle ones unfolded.
bool _listed() {
  if (_text('Heavy chat') != null) return true;
  final show = _text('Show');
  if (show != null && !_showing) {
    _showing = true;
    unawaited(_tap('Show').then((_) => _wait(400)).whenComplete(() => _showing = false));
  }
  return false;
}

bool _showing = false;

/// An offline copy of `PERF_ROOT`: the first one, one after changes on the
/// computer ("copy synced" is the sign to make them), and what is read once
/// the computer is gone ("copy again" is the sign to end the companion).
Future<void> _copy() async {
  const root = String.fromEnvironment('PERF_ROOT');
  final c = ProviderScope.containerOf(_find((w) => w is Navigator)!);
  const project = FilesRoot('perf', root);
  final copies = c.read(offlineCopiesProvider.notifier);
  OfflineCopy? now() => c.read(offlineCopyProvider(project));
  await copies.remove(project);
  final t = Stopwatch()..start();
  final plan = await copies.measure(project);
  _say('copy size: ${plan.files} files, ${plan.bytes ~/ 1024} KB, free ${(plan.free ?? 0) ~/ mb} MB, asked in ${t.elapsedMilliseconds} ms');
  Future<void> round(String what, Future<void> Function() go) async {
    final was = now()?.synced;
    _frames.clear();
    t.reset();
    await go();
    while (now()?.synced == was && t.elapsed.inSeconds < 90 && now()?.phase != CopyPhase.failed) {
      await _wait(20);
    }
    final ms = t.elapsedMilliseconds;
    await _wait(1200);
    final late = _frames.where((f) => f.totalSpan.inMilliseconds > 32).length;
    final n = now()!;
    _say('copy $what: ${n.phase.name} ${n.problem?.name ?? ''} ${n.files} files, ${n.bytes ~/ 1024} KB, skipped ${n.skipped}, '
        '$ms ms, frames ${_frames.length}, late $late, worst ${_frames.fold(0, (m, f) => f.totalSpan.inMilliseconds > m ? f.totalSpan.inMilliseconds : m)} ms');
  }

  await round('synced', () => copies.keep(project));
  await _wait(4000);
  await round('again', () async => copies.syncNow(project));
  final port = c.read(filesPortProvider('perf'));
  while (port.online && t.elapsed.inSeconds < 60) {
    await _wait(100);
  }
  _say('copy offline: online ${port.online}');
  Future<void> dir(String path) async {
    final at = FilesDir('perf', root, path);
    final s = c.listen(filesFolderProvider(at), (_, _) {});
    t.reset();
    while (c.read(filesFolderProvider(at)).loading) {
      await _wait(5);
    }
    final f = c.read(filesFolderProvider(at));
    _say('copy folder ${path.substring(root.length)}/: ${f.entries.length} entries, ${f.error ?? 'ok'}, ${t.elapsedMilliseconds} ms, '
        'first ${[for (final e in f.entries.take(4)) e.name]}');
    s.close();
  }

  await dir(root);
  await dir('$root/copy/d1');
  final docs = c.read(editorDocsProvider('perf'));
  final d = docs.open('$root/copy/d1/f7.txt', root: root);
  while (d.state == DocState.loading) {
    await _wait(5);
  }
  _say('copy file: ${d.state.name} ${d.error ?? ''} "${d.content.split('\n').first}" stamp ${d.stamp}');
}

/// Everything at once, against the limits, and the clean-up itself. Needs a
/// page server on the computer: `PERF_WEB=http://localhost:7560/`.
Future<void> _house() async {
  const web = String.fromEnvironment('PERF_WEB');
  const device = ChannelHousekeepingDevice();
  final c = ProviderScope.containerOf(_find((w) => w is Navigator)!);
  final limits = c.read(memoryLimitsProvider);
  final keeper = c.read(housekeeperProvider)!;
  final hub = c.read(chatSyncHubProvider);
  Future<void> say(String what) async {
    final t = Stopwatch()..start();
    final used = await device.used();
    _say('house $what: used ${(used ?? 0) ~/ mb} MB (asked in ${t.elapsedMilliseconds} ms), rss ${ProcessInfo.currentRss ~/ mb} MB, '
        'images ${PaintingBinding.instance.imageCache.currentSizeBytes ~/ mb} MB, chats ${hub.chatKeys.length}');
  }

  _say('house ram ${(await device.ram() ?? 0) ~/ mb} MB, limit ${limits.total ~/ mb} MB, free ${(await device.free() ?? 0) ~/ mb} MB');
  await say('start');
  if (web.isNotEmpty) {
    final b = c.read(browserProvider.notifier);
    await b.open('perf', url: Uri.parse('${web}0'));
    for (var i = 1; i < 6; i++) {
      await _wait(1500);
      b.newTab(Uri.parse('$web$i'));
    }
    await _wait(4000);
    final s = c.read(browserProvider);
    _say('house browser ${s.phase.name}: ${s.tabs.length} tabs, loaded ${s.tabs.where((t) => b.pageOf(t.id) != null).length}, '
        'titles ${[for (final t in s.tabs) t.title].join(' ')}, problems ${s.tabs.where((t) => t.problem != null).length}');
    await say('browser');
  }
  for (final h in [false, true]) {
    for (final s in keeper.steps) {
      s(hard: h);
    }
    await _wait(6000);
    await say(h ? 'after all steps' : 'after the light steps');
  }

  final store = await c.read(chatStoreProvider);
  final dir = await getApplicationSupportDirectory();
  final db = File('${dir.path}/${ChatStore.fileName}');
  var t = Stopwatch()..start();
  final text = String.fromCharCodes([for (var i = 0; i < 1000000; i++) 97 + (i * 7919) % 26]);
  for (var n = 0; n < 55; n++) {
    store
      ..putTurns('perf/s:big$n', [for (var i = 0; i < 9; i++) SyncTurn(ix: i, h: 'h', json: {'d': true, 'u': text})])
      ..touch('perf/s:big$n');
    await store.flush();
  }
  _say('house wrote ${await store.chatBytes() ~/ mb} MB of chats in ${t.elapsedMilliseconds} ms, file ${db.lengthSync() ~/ mb} MB');
  await say('after writing');
  // As if opened long ago but for 10: the 500 MB case.
  final raw = await openDatabase(db.path, singleInstance: true);
  _say('house auto_vacuum ${(await raw.rawQuery('PRAGMA auto_vacuum')).first.values.first}');
  await raw.rawUpdate("UPDATE chats SET updated = updated - 864000000 WHERE chat LIKE 'perf/s:big%' AND CAST(substr(chat, 11) AS INTEGER) < 45");
  _frames.clear();
  t = Stopwatch()..start();
  await keeper.checkDisk();
  await _wait(1200);
  final late = _frames.where((f) => f.buildDuration.inMilliseconds > 16).length;
  final u = await keeper.measure();
  _say('house cleaned in ${t.elapsedMilliseconds - 1200} ms: chats ${u.chats ~/ mb} MB of ${u.limits.chats ~/ mb}, sessions ${u.sessions}, '
      'file ${db.lengthSync() ~/ mb} MB, left ${(await store.chats()).length} chats, late frames $late/${_frames.length}, '
      'browser ${u.browser ~/ 1024} KB, other ${u.other ~/ 1024} KB');
  t = Stopwatch()..start();
  await keeper.clearWebCache();
  _say('house browser cache cleared in ${t.elapsedMilliseconds} ms');
}

Future<void> _run() async {
  final prop = '${(await Process.run('getprop', ['debug.pdperf'])).stdout}'.trim();
  _parts = {for (final p in prop.split(',')) if (p.isNotEmpty) p};
  await _until(() => _text('Idle') != null, ms: 30000);
  _say('sessions listed ${_clock.elapsedMilliseconds} ms after start, rss ${ProcessInfo.currentRss ~/ 1048576} MB');
  await _wait(2500);
  await _until(_listed);
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  final tablet = size.shortestSide >= 600;
  final mid = Offset(size.width * .6, size.height * .45);

  // What the end of a heavy turn shows.
  bool shown() => _find((w) => w is RichText && w.text.toPlainText() == 'Hasil') != null;
  Future<void> home() async {
    if (tablet) {
      await _tap('Sessions');
    } else {
      await WidgetsBinding.instance.handlePopRoute();
    }
  }

  for (final (title, tag) in [('Normal chat', 'normal'), ('Heavy chat', 'heavy'), ('Monster turn', 'monster')]) {
    if (!_part(tag)) continue;
    await _until(_listed);
    await _step('$tag open', () => _tap(title), ready: shown);
    for (var i = 1; i <= 2; i++) {
      await _step('$tag scroll up $i', () => _fling(mid, 420), settle: 1500);
    }
    await _step('$tag leave', home, ready: () => _text('Idle') != null);
    await _until(_listed);
    await _step('$tag open again', () => _tap(title), ready: shown);
    await _step('$tag leave 2', home, ready: () => _text('Idle') != null);
  }
  if (_part('busy')) {
    // Claude at work in a long turn: the computer sends it again 4 times a second.
    await _until(_listed);
    await _step('busy open', () => _tap('Busy chat'), ready: () => _find((w) => w is RichText && w.text.toPlainText().startsWith('Sekarang')) != null);
    await _step('busy watch', () => _wait(100), settle: 4000);
    await _step('busy scroll up', () => _fling(mid, 420), settle: 2000);
    if (!tablet) {
      await _step('busy leave', home, ready: () => _text('Idle') != null);
      await _step('list, busy lingers', () => _wait(100), settle: 3000);
    }
  }
  if (tablet && _part('pages')) {
    await _step('to Computers', () => _tap('Computers'));
    await _step('to Settings', () => _tap('Settings'));
    await _step('to Space', () => _tap('Space'));
    await _step('Files panel', () => _tap('Files'));
    await _step('Meters panel', () => _tap('Meters'));
    await _step('to Sessions', () => _tap('Sessions'));
  }
  if (_parts.contains('house')) await _house();
  if (_parts.contains('copy')) await _copy();
  _say('DONE rss ${ProcessInfo.currentRss ~/ 1048576} MB max ${ProcessInfo.maxRss ~/ 1048576} MB');
}

// Housekeeping: keeps the app inside its limits for disk and memory
// (limits.dart), and is the only place that cleans up by itself.
//
// Disk, checked a while after the start, after 20 MB of new chat data, and
// when the app goes to the background:
//   1. files the pickers left;
//   2. folder listings and open files over their own limits;
//   3. chats, the least recently opened first, whole ones, until they are
//      under their own limit and everything together under the total.
// With little room left on the device, less is kept.
//
// Memory, checked every minute while the app is in front (one small question
// to Android), and when the system says memory is short: over the limit it
// takes one step per check, the cheapest to get back first; close to the top
// all of them at once.
//
// Never removed: messages and files not sent, drafts, unsaved edits,
// pairings, settings, sign-ins of the browser, chats in memory, projects kept
// for offline. Browser data has no limit; the Storage page can clear its cache.

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../data/offline/offline_store.dart';
import '../../data/sync/clock.dart';
import '../../data/sync/store.dart';
import '../offline_copy/data/copy_store.dart' show CopyStore;
import 'device.dart';
import 'files.dart';
import 'limits.dart';

/// Something in memory that can go. [hard]: as much as possible, else what is
/// not missed soon. True when something went.
typedef MemoryStep = bool Function({required bool hard});

/// What the Storage page shows, in bytes.
@immutable
class StorageUse {
  const StorageUse({
    required this.sessions,
    required this.chats,
    required this.other,
    required this.openFiles,
    required this.attachments,
    required this.temporary,
    required this.browser,
  });

  /// Opened here in the last 7 days.
  final int sessions;
  final int chats;

  /// Folder listings, meters, drafts, settings.
  final int other;
  final int openFiles;

  // Outside of the limit.
  final int attachments;
  final int temporary;
  final int browser;

  DiskLimits get limits => DiskLimits.forSessions(sessions);
  int get counted => chats + other + (limits.countsOpenFiles ? openFiles : 0);
}

class Housekeeper with WidgetsBindingObserver {
  Housekeeper({
    required this.chats,
    required this.openChats,
    required this.offline,
    required this.openFiles,
    required this.support,
    required this.cache,
    required this.memory,
    required this.steps,
    this.beforeBackground,
    this.outOfMemory,
    this.device = const ChannelHousekeepingDevice(),
    this.clock = const SyncClock(),
  });

  final Future<ChatStore> chats;

  /// Store keys of the chats in memory.
  final Set<String> Function() openChats;
  final OfflineStore offline;
  final OfflineStore openFiles;

  /// The app's own folder, and its cache folder; null = not known.
  final Directory? support;
  final Directory? cache;
  final MemoryLimits memory;

  /// The cheapest to get back first.
  final List<MemoryStep> steps;

  /// The app goes to the background: what must be on disk goes there now.
  final void Function()? beforeBackground;

  /// The system has no memory left, whoever uses it: also pages of the
  /// browser go, which are not in the app's own limit. Else the system ends
  /// their process, and the app with it.
  final void Function()? outOfMemory;

  final HousekeepingDevice device;
  final SyncClock clock;

  static const firstDisk = Duration(seconds: 20);
  static const every = Duration(minutes: 1);

  /// While over the limit.
  static const again = Duration(seconds: 10);

  /// When there was nothing left to let go.
  static const giveUp = Duration(minutes: 5);
  static const diskAfterWriting = 20 * mb;

  /// Between two chats that are removed, unless it is urgent.
  static const pause = Duration(milliseconds: 100);

  /// A page may still be uploading a picked file.
  static const copyAge = Duration(hours: 1);

  Timer? _timer;
  Timer? _first;
  int _step = 0;
  bool _front = true;
  bool _stopped = false;
  Future<void>? _disk;

  void start() {
    PaintingBinding.instance.imageCache.maximumSizeBytes = memory.images;
    WidgetsBinding.instance.addObserver(this);
    // Nothing of an earlier run still needs its copies.
    unawaited(_copies?.clean());
    _first = clock.timer(firstDisk, () => unawaited(checkDisk()));
    _next(every);
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
    _first?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }

  PickerCopies? get _copies => cache == null ? null : PickerCopies(cache!);

  void _next(Duration d) {
    _timer?.cancel();
    if (_stopped || !_front) return;
    _timer = clock.timer(d, () async {
      final wait = await checkMemory();
      _next(wait);
      try {
        if ((await chats).written > diskAfterWriting) await checkDisk();
      } catch (_) {} // no store
    });
  }

  // ---- memory ----

  /// One look at the memory in use; when to look again.
  @visibleForTesting
  Future<Duration> checkMemory() async {
    final used = await device.used();
    if (used == null || _stopped) return every;
    if (used < memory.start) {
      _step = 0;
      return every;
    }
    if (used >= memory.urgent) return _all() ? again : giveUp;
    while (_step < steps.length) {
      if (steps[_step++](hard: false)) return again;
    }
    // Every step was taken and it is still over.
    _step = 0;
    return giveUp;
  }

  bool _all() {
    var any = false;
    for (final s in steps) {
      if (s(hard: true)) any = true;
    }
    return any;
  }

  @override
  void didHaveMemoryPressure() {
    // Android also says so each time the app leaves the screen: that is
    // handled below.
    if (!_front) return;
    _all();
    outOfMemory?.call();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_front) return;
      _front = true;
      _next(every);
    } else if (state == AppLifecycleState.paused && _front) {
      _front = false;
      _timer?.cancel();
      beforeBackground?.call();
      unawaited(_background());
    }
  }

  Future<void> _background() async {
    // A small app is less likely to be ended while it waits.
    var used = await device.used();
    if (used != null && used > MemoryLimits.background && !_front) {
      for (final s in steps) {
        s(hard: false);
      }
      // Freed memory goes back a little later.
      await Future<void>.delayed(const Duration(seconds: 5));
      used = await device.used();
      if (used != null && used > MemoryLimits.background && !_front) _all();
    }
    if (!_front) await checkDisk();
  }

  // ---- disk ----

  /// Cleans what is over its limit. One at a time.
  Future<void> checkDisk() => _disk ??= _checkDisk().whenComplete(() => _disk = null);

  Future<void> _checkDisk() async {
    try {
      await _copies?.clean(age: copyAge);
      final store = await chats;
      final sessions = await store.openedSince(clock.now().subtract(DiskLimits.sessionWindow));
      final limits = DiskLimits.forSessions(sessions);
      final free = await device.free();
      final low = free != null && free < DiskLimits.lowSpace;

      await offline.shrink(low ? DiskLimits.lowSpaceOffline : null);
      await openFiles.shrink();

      final chatsNow = await store.chatBytes();
      final others = await _others() + (limits.countsOpenFiles ? await openFiles.bytes() : 0);
      final target = chatTarget(limits, others: others, low: low);
      if (_stopped) return;
      final urgent = low || chatsNow + others >= limits.urgent;
      final gone = await store.shrink(target, keep: openChats(), pause: urgent ? Duration.zero : pause);
      if (gone > 0) debugPrint('housekeeping: ${gone ~/ 1024} KB of old chats removed');
    } catch (e) {
      debugPrint('housekeeping: $e');
    }
  }

  /// How much the chats may take while everything else counted takes [others].
  static int chatTarget(DiskLimits l, {required int others, bool low = false}) {
    var n = l.start - others;
    if (n > l.chats) n = l.chats;
    if (low && n > DiskLimits.lowSpaceChats) n = DiskLimits.lowSpaceChats;
    return n < 0 ? 0 : n;
  }

  /// Folder listings, meters, drafts, settings.
  Future<int> _others() async {
    final dir = support;
    if (dir == null) return offline.bytes();
    var n = 0;
    try {
      await for (final e in dir.list(followLinks: false)) {
        final name = e.path.split(Platform.pathSeparator).last;
        if (name.startsWith(ChatStore.fileName) || name.startsWith(SqfliteOfflineStore.openFilesName)) continue;
        if (name == CopyStore.folderName) continue;
        n += await bytesOf(e);
      }
    } catch (_) {}
    return n;
  }

  // ---- the Storage page ----

  Future<StorageUse> measure() async {
    var sessions = 0, chatN = 0, files = 0;
    try {
      final s = await chats;
      sessions = await s.openedSince(clock.now().subtract(DiskLimits.sessionWindow));
      chatN = await s.chatBytes();
      files = await s.attachmentBytes();
    } catch (_) {}
    // Android keeps web data beside the app's own folder.
    final web = support == null ? null : Directory('${support!.parent.path}/app_webview');
    final webCache = cache == null ? null : Directory('${cache!.path}/WebView');
    return StorageUse(
      sessions: sessions,
      chats: chatN,
      other: await _others(),
      openFiles: await openFiles.bytes(),
      attachments: files,
      temporary: await _copies?.bytes() ?? 0,
      browser: (web == null ? 0 : await bytesOf(web)) + (webCache == null ? 0 : await bytesOf(webCache)),
    );
  }

  /// The button: everything that can be made again without asking for it.
  Future<void> cleanNow() async {
    await _copies?.clean();
    await offline.shrink(0);
    await checkDisk();
    _all();
  }

  Future<bool> clearWebCache() => device.clearWebCache();
}

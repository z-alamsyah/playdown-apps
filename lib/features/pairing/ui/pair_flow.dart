// The pairing run behind the Add / Scanner / progress screens (PAIR-2):
// Connecting → Waiting (digits) → Done / Error, Cancel, Try again. A port of
// the Tauri flow in PD/src/tablet/TabletApp.svelte (startPair, cancelPair).
//
// Owner: W1-D (pairing + computers UI).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../platform/device_name.dart' show deviceNameSettingProvider;
import '../../../platform/platform.dart' show pdPlatformProvider;
import '../../computers/data/from_pair.dart';
import '../../computers/ui/providers.dart' show computersLiveProvider;
import '../../computers/ui/wiring.dart';
import '../data/first_load.dart';
import '../data/pairing.dart';
import '../data/providers.dart';

/// Where a pairing run stands.
sealed class PairStage {
  const PairStage();
}

/// Nothing running (the Add screen).
class PairIdle extends PairStage {
  const PairIdle();
}

/// "Connecting… Reaching a or b".
class PairConnecting extends PairStage {
  const PairConnecting(this.addrs);

  final List<String> addrs;
}

/// "Approve on "{computerName}"" with the six digits.
class PairApprove extends PairStage {
  const PairApprove({required this.confirm, required this.addr, required this.kind, required this.computerName});

  final String confirm;
  final String addr;
  final String kind;
  final String computerName;
}

/// Paired and saved; what the screens need is brought here ([load]).
class PairPreparing extends PairStage {
  const PairPreparing({required this.computerName, required this.load});

  final String computerName;
  final FirstLoadState load;
}

/// "Paired with X".
class PairDone extends PairStage {
  const PairDone({required this.computerId, required this.computerName, required this.access, this.missing = 0});

  /// Parts of the first load that did not come.
  final int missing;

  final String computerId;
  final String computerName;

  /// 'full' | 'view'.
  final String access;
}

/// "Couldn't pair" + [text].
class PairFailed extends PairStage {
  const PairFailed(this.text);

  final String text;
}

/// The pairing run. Kept alive across the pairing routes.
final pairFlowProvider = NotifierProvider<PairFlow, PairStage>(PairFlow.new);

class PairFlow extends Notifier<PairStage> {
  PairSession? _session;
  StreamSubscription<PairProgress>? _sub;
  ({List<String> addrs, String code, String deviceName})? _last;
  Completer<void>? _skip;

  /// The last attempt can be repeated ("Try again").
  bool get canRetry => _last != null;

  @override
  PairStage build() {
    ref.onDispose(_stop);
    return const PairIdle();
  }

  /// Starts pairing with [addrs] and [code] under [deviceName]. Any run in
  /// progress is cancelled first.
  Future<void> start({required List<String> addrs, required String code, required String deviceName}) async {
    _stop();
    final name = deviceName.trim();
    _last = (addrs: List.unmodifiable(addrs), code: code.trim(), deviceName: name);
    state = PairConnecting(addrs);
    final live = ref.read(computersLiveProvider);
    if (live) {
      // Remember the typed name for next time (Tauri: pd-device-name).
      unawaited(ref.read(deviceNameSettingProvider.notifier).set(name).catchError((_) {}));
    }
    final String platform;
    try {
      platform = live ? await ref.read(pdPlatformProvider).platformName() : fallbackPlatformName();
    } catch (_) {
      return _begin(addrs, code.trim(), name, fallbackPlatformName());
    }
    return _begin(addrs, code.trim(), name, platform);
  }

  Future<void> _begin(List<String> addrs, String code, String deviceName, String platform) async {
    if (state is! PairConnecting) return; // cancelled while reading the platform name
    final PairSession session;
    try {
      session = ref.read(pairStarterProvider)(addrs: addrs, code: code, deviceName: deviceName, platform: platform);
    } on PairError catch (e) {
      state = PairFailed(e.text);
      return;
    } catch (e) {
      state = PairFailed('Pairing failed ($e).');
      return;
    }
    _session = session;
    _sub = session.progress.listen((p) {
      if (_session != session) return;
      final now = state;
      if (p is PairReaching && now is PairConnecting && listEquals(now.addrs, p.addrs)) return;
      state = switch (p) {
        PairReaching(:final addrs) => PairConnecting(addrs),
        PairWaiting w => PairApprove(confirm: w.confirm, addr: w.addr, kind: w.kind, computerName: w.computerName),
      };
    }, onError: (_) {});
    PairResult r;
    try {
      r = await session.result;
    } on PairError catch (e) {
      if (_session != session) return;
      _stop();
      state = e.code == PairError.userCancelled ? const PairIdle() : PairFailed(e.text);
      return;
    } catch (e) {
      if (_session != session) return;
      _stop();
      state = PairFailed('Pairing failed ($e).');
      return;
    }
    if (_session != session) return;
    _stop();
    final store = ref.read(computerStoreSeamProvider);
    try {
      if (store != null) await saveFromPair(store, r);
    } catch (e) {
      state = PairFailed("Couldn't save the computer on this device ($e).");
      return;
    }
    final missing = await _prepare(r);
    if (missing == null) return;
    state = PairDone(computerId: r.deviceId, computerName: r.computerName, access: r.access, missing: missing);
  }

  /// The first load, until it ends or is not waited for. The parts missing,
  /// or null when the screen was left meanwhile.
  Future<int?> _prepare(PairResult r) async {
    final start = ref.read(firstLoadProvider);
    if (start == null) return 0;
    final load = start(r.deviceId);
    final skip = _skip = Completer<void>();
    void show() {
      if (_skip == skip) state = PairPreparing(computerName: r.computerName, load: load.state.value);
    }

    show();
    load.state.addListener(show);
    await Future.any([load.done, skip.future]);
    load.state.removeListener(show);
    if (_skip != skip) return null;
    _skip = null;
    return load.state.value.missing;
  }

  /// Does not wait for the first load: it goes on by itself.
  void skipPreparing() {
    final s = _skip;
    if (s != null && !s.isCompleted) s.complete();
  }

  /// Cancel (button, Back): closes the connection so the computer's dialog
  /// goes away, and returns to the Add screen.
  void cancel() {
    _stop();
    state = const PairIdle();
  }

  /// "Try again" with the same addresses, code and name.
  Future<void> retry() async {
    final l = _last;
    if (l == null) return;
    await start(addrs: l.addrs, code: l.code, deviceName: l.deviceName);
  }

  /// Back to idle after Done / Back on the error screen.
  void reset() {
    _stop();
    state = const PairIdle();
  }

  void _stop() {
    final skip = _skip;
    _skip = null;
    if (skip != null && !skip.isCompleted) skip.complete();
    final s = _session;
    _session = null;
    unawaited(_sub?.cancel());
    _sub = null;
    if (s != null) {
      try {
        s.cancel();
      } catch (_) {}
    }
  }
}

/// A text shared by the pairing screens.
class PairText extends Notifier<String> {
  @override
  String build() => '';

  void set(String v) => state = v;
}

/// The device name typed on the Add screen (the scanner pairs under it too).
final pairDeviceNameProvider = NotifierProvider<PairText, String>(PairText.new);

/// What the scanner leaves for the Add screen ("not a pairing code", camera
/// errors); cleared when a scan starts.
final pairScanNoteProvider = NotifierProvider<PairText, String>(PairText.new);

/// "123 456".
String spacedDigits(String s) => s.length == 6 ? '${s.substring(0, 3)} ${s.substring(3)}' : s;

/// For tests: a [PairStage] in words.
@visibleForTesting
String describeStage(PairStage s) => switch (s) {
  PairIdle() => 'idle',
  PairConnecting(:final addrs) => 'connecting ${addrs.join(',')}',
  PairApprove(:final confirm) => 'approve $confirm',
  PairPreparing(:final load) =>
    'preparing ${load.foldersDone}/${load.folders} ${load.sessionsDone}/${load.sessions}',
  PairDone(:final computerName) => 'done $computerName',
  PairFailed(:final text) => 'failed $text',
};

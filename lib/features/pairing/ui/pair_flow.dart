// The pairing run behind the Add / Scanner / progress screens (PAIR-2):
// Connecting → Waiting (digits) → Done / Error, Cancel, Try again. A port of
// the Tauri flow in PD/src/tablet/TabletApp.svelte (startPair, cancelPair).
//
// Owner: W1-D (pairing + computers UI).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../app/di/di.dart';
import '../../../platform/device_name.dart';
import '../../../platform/platform.dart';
import '../../computers/data/from_pair.dart';
import '../../computers/ui/cubits.dart';
import '../../computers/ui/wiring.dart';
import '../data/cubits.dart';
import '../data/first_load.dart';
import '../data/pairing.dart';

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
class PairFlowCubit extends AppCubit<PairStage> {
  PairFlowCubit(this.deps) : super(const PairIdle()) {
    onClose(_stop);
  }

  final Deps deps;

  PairSession? _session;
  StreamSubscription<PairProgress>? _sub;
  ({List<String> addrs, String code, String deviceName})? _last;
  Completer<void>? _skip;

  /// The last attempt can be repeated ("Try again").
  bool get canRetry => _last != null;

  /// Starts pairing with [addrs] and [code] under [deviceName]. Any run in
  /// progress is cancelled first.
  Future<void> start({required List<String> addrs, required String code, required String deviceName}) async {
    _stop();
    final name = deviceName.trim();
    _last = (addrs: List.unmodifiable(addrs), code: code.trim(), deviceName: name);
    emit(PairConnecting(addrs));
    final live = deps.read<ComputersLive>().it;
    if (live) {
      // Remember the typed name for next time (Tauri: pd-device-name).
      unawaited(deps.read<DeviceNameSettingCubit>().set(name).catchError((_) {}));
    }
    final String platform;
    try {
      platform = live ? await deps.read<PdPlatform>().platformName() : fallbackPlatformName();
    } catch (_) {
      return _begin(addrs, code.trim(), name, fallbackPlatformName());
    }
    return _begin(addrs, code.trim(), name, platform);
  }

  Future<void> _begin(List<String> addrs, String code, String deviceName, String platform) async {
    if (state is! PairConnecting) return; // cancelled while reading the platform name
    final PairSession session;
    try {
      session = deps.read<PairStart>().it(addrs: addrs, code: code, deviceName: deviceName, platform: platform);
    } on PairError catch (e) {
      emit(PairFailed(e.text));
      return;
    } catch (e) {
      emit(PairFailed('Pairing failed ($e).'));
      return;
    }
    _session = session;
    _sub = session.progress.listen((p) {
      if (_session != session) return;
      final now = state;
      if (p is PairReaching && now is PairConnecting && listEquals(now.addrs, p.addrs)) return;
      emit(switch (p) {
        PairReaching(:final addrs) => PairConnecting(addrs),
        PairWaiting w => PairApprove(confirm: w.confirm, addr: w.addr, kind: w.kind, computerName: w.computerName),
      });
    }, onError: (_) {});
    PairResult r;
    try {
      r = await session.result;
    } on PairError catch (e) {
      if (_session != session) return;
      _stop();
      emit(e.code == PairError.userCancelled ? const PairIdle() : PairFailed(e.text));
      return;
    } catch (e) {
      if (_session != session) return;
      _stop();
      emit(PairFailed('Pairing failed ($e).'));
      return;
    }
    if (_session != session) return;
    _stop();
    final store = deps.read<ComputerStoreSeam>().it;
    try {
      if (store != null) await saveFromPair(store, r);
    } catch (e) {
      emit(PairFailed("Couldn't save the computer on this device ($e)."));
      return;
    }
    final missing = await _prepare(r);
    if (missing == null) return;
    emit(PairDone(computerId: r.deviceId, computerName: r.computerName, access: r.access, missing: missing));
  }

  /// The first load, until it ends or is not waited for. The parts missing,
  /// or null when the screen was left meanwhile.
  Future<int?> _prepare(PairResult r) async {
    final start = deps.read<FirstLoadStart>().it;
    if (start == null) return 0;
    final load = start(r.deviceId);
    final skip = _skip = Completer<void>();
    void show() {
      if (_skip == skip) emit(PairPreparing(computerName: r.computerName, load: load.state.value));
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
    emit(const PairIdle());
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
    emit(const PairIdle());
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

/// The device name as typed, shared by the pairing screens.
class PairDeviceNameCubit extends AppCubit<String> {
  PairDeviceNameCubit(Deps deps) : super('');

  void set(String v) => emit(v);
}

/// What the scanner says about the last code.
class PairScanNoteCubit extends AppCubit<String> {
  PairScanNoteCubit(Deps deps) : super('');

  void set(String v) => emit(v);
}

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

void registerPairingPairFlow(Deps deps) {
  deps.lazy<PairFlowCubit>(PairFlowCubit.new);
  deps.lazy<PairDeviceNameCubit>(PairDeviceNameCubit.new);
  deps.lazy<PairScanNoteCubit>(PairScanNoteCubit.new);
}

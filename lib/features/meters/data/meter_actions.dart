// Meter actions (writes and settings): sort the top processes, stop a
// process (kill_process, write), start an agent login (S-D12).
//
// Owner: W5-A (meters).

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../prefs/prefs_store.dart';
import 'meter_engine.dart';
import 'meter_providers.dart';
import 'meter_wire.dart';

/// What the meter screens call; one per container.
class MeterActions {
  MeterActions(this._ref);

  final Ref _ref;

  ComputerMeters _m(String computer) => _ref.read(computerMetersProvider(computer));

  /// The "CPU ▾" picker: 'cpu' or 'mem', kept for next time (every
  /// computer's list).
  Future<void> setProcsBy(String computer, String by) async {
    final b = normalizeBy(by);
    _m(computer).setProcsBy(b);
    await _ref.read(prefsStoreProvider).set(MeterPrefs.procsBy, b);
  }

  /// True when the next stop of [row] is a Force quit (asked to quit more
  /// than 2.5 s ago and still listed).
  bool forceable(String computer, ProcRow row) => _m(computer).forceable(row);

  /// Stops the process; throws a [MeterError] with the computer's text.
  Future<void> stop(String computer, ProcRow row, {required bool force}) => _m(computer).kill(row, force: force);

  /// Opens the provider's login in a terminal on the computer (S-D12).
  Future<void> login(String computer, String provider) => _m(computer).startLogin(provider);
}

final meterActionsProvider = Provider<MeterActions>(MeterActions.new);

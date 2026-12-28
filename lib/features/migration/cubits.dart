// The report and the start-up hook for REL-1 (migration from the Tauri
// app). Owner: W7-A.
//
// main.dart runs the migration after the computer store and the prefs are
// open and before the container is made (so the links start with
// the migrated computers and the start route sees them):
//
//   final migration = await runTauriMigrationAtStart(
//     store: store, platform: platform, prefs: prefs);
//   ...
//   appDeps([
//     put<MigrationReport>(migration),
//     ...
//   ])
//   ...
//   initialLocation: store.all.isEmpty ? Routes.welcome : Routes.sessions,  // unchanged, now after
//
// It never throws and never blocks the start for long (default 10 s cap).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../app/di/di.dart';
import '../../platform/platform.dart';
import '../computers/data/computer.dart';
import '../prefs/prefs_store.dart';
import 'migration.dart';
import 'tauri_source.dart';

export 'migration.dart' show MigrationOutcome, MigrationReport, TauriMigration;
export 'tauri_source.dart' show ChannelTauriSource, FileTauriSource, TauriSource, TauriData, TauriFiles;

/// Runs [TauriMigration] once at start. Returns [MigrationReport.none]-like
/// `failed` reports instead of throwing; [limit] caps the wait so a stuck
/// key store never holds the first frame.
Future<MigrationReport> runTauriMigrationAtStart({
  required ComputerStore store,
  required PdPlatform platform,
  PrefsStore? prefs,
  TauriSource? source,
  Duration limit = const Duration(seconds: 10),
}) async {
  final m = TauriMigration(source: source ?? ChannelTauriSource(), store: store, platform: platform, prefs: prefs);
  MigrationReport r;
  try {
    r = await m.run().timeout(limit);
  } on TimeoutException {
    r = const MigrationReport(outcome: MigrationOutcome.failed, error: 'timeout');
  } catch (e) {
    r = MigrationReport(outcome: MigrationOutcome.failed, error: e.runtimeType.toString());
  }
  if (r.outcome != MigrationOutcome.nothing) debugPrint('migration: $r');
  return r;
}

void registerMigration(Deps deps) {
  // Where the Tauri data is read from. Tests override it with a
  // [FileTauriSource] on a temp folder.
  deps.lazy<TauriSource>((deps) => ChannelTauriSource());
  // What the start-up migration did ([MigrationReport.none] when it did not
  // run). main.dart overrides it with the result of
  // [runTauriMigrationAtStart]; a screen may show [MigrationReport.summary]
  // once.
  deps.lazy<MigrationReport>((deps) => MigrationReport.none);
}

// REL-1: move the paired computers (and the alert prefs) from the Tauri app
// into this app, once, on the first start after the update.
//
// Rule (FEATURE_MAP 2.9, made crash-safe):
// - Nothing from the Tauri app on this phone → nothing to do.
// - Each Tauri computer the Flutter store does not already have (same id, or
//   same name and a shared address = the store's own re-pair rule) is added
//   with its token. The token is unsealed with the same Keystore alias
//   (`playdown-tokens`) and sealed again by the store, so it is never on disk
//   in the clear. When the store starts empty this imports every computer.
// - A token whose key is gone (unseal → null) drops that computer, as the
//   Tauri app itself did (TR/store.rs `load_with`): it must be paired again.
// - The key store not usable right now (PlatformException) stops the run
//   without dropping anything; the next start goes on where it stopped.
// - prefs.json → SettingsPrefs (Needs you, Finished, lock-screen details,
//   Keep connected) and the muted roots → MutedProjects for every migrated
//   computer.
// - Then the marker `migration.tauriImported` is set and the Tauri files are
//   deleted. A later start that still finds them (the delete failed) only
//   deletes them: a computer forgotten here never comes back.
//
// The recent / seen folders and device name in the Tauri WebView's
// localStorage are not migrated (FEATURE_MAP REL-1). The WebView's data
// (`app_webview/` and its two `shared_prefs/` files, [TauriFiles.webview]) is
// deleted with the Tauri files once the computers are moved (done or
// cleanedUp), best effort: this app never opens a WebView.
//
// Owner: W7-A.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;

import '../../platform/platform.dart';
import '../computers/data/computer.dart';
import '../prefs/prefs_store.dart';
import '../settings/data/muted_projects.dart';
import '../settings/data/settings_prefs.dart';
import 'tauri_files.dart';
import 'tauri_source.dart';

/// How a migration run ended.
enum MigrationOutcome {
  /// No Tauri data on this phone (fresh install, debug build, iOS).
  nothing,

  /// The Tauri data was read, what could be moved was moved, and the Tauri
  /// files were deleted (or the delete is retried next start).
  done,

  /// An earlier run finished; this one only deleted leftover Tauri files.
  cleanedUp,

  /// The key store could not be used right now: nothing was deleted, the
  /// next start continues.
  retryLater,

  /// Something unexpected (store write failed, channel error, timeout):
  /// nothing was deleted, the next start tries again.
  failed,
}

/// What a migration run did. Never holds a token.
@immutable
class MigrationReport {
  const MigrationReport({
    required this.outcome,
    this.imported = const [],
    this.alreadyThere = 0,
    this.lost = 0,
    this.invalid = 0,
    this.unreadable = false,
    this.prefsApplied = false,
    this.dropped = const [],
    this.error,
  });

  static const none = MigrationReport(outcome: MigrationOutcome.nothing);

  final MigrationOutcome outcome;

  /// Ids of the computers added to the store by this run, in Tauri order.
  final List<String> imported;

  /// Tauri computers the store already had (skipped).
  final int alreadyThere;

  /// Tauri computers whose token could not be unsealed (key gone): they must
  /// be paired again.
  final int lost;

  /// Tauri entries without id / name / address / token.
  final int invalid;

  /// The Tauri `computers.json` was not a JSON list (or too big).
  final bool unreadable;

  /// prefs.json was carried over into the settings prefs.
  final bool prefsApplied;

  /// Tauri file names deleted by this run (including what the Tauri WebView
  /// left, [TauriFiles.webview]).
  final List<String> dropped;

  /// Short reason for [MigrationOutcome.failed] / [MigrationOutcome.retryLater]
  /// (an exception type or code; never a token).
  final String? error;

  /// A line the app may show once ("Moved 2 computers from the previous
  /// version"), null when there is nothing to tell.
  String? get summary {
    if (imported.isEmpty && lost == 0) return null;
    final parts = <String>[];
    if (imported.isNotEmpty) {
      parts.add('Moved ${imported.length} computer${imported.length == 1 ? '' : 's'} from the previous version');
    }
    if (lost > 0) {
      parts.add('$lost need${lost == 1 ? 's' : ''} pairing again');
    }
    return parts.join('. ');
  }

  @override
  String toString() =>
      'MigrationReport(${outcome.name}, imported ${imported.length}, already $alreadyThere, lost $lost, '
      'invalid $invalid${unreadable ? ', unreadable' : ''}${prefsApplied ? ', prefs' : ''}, '
      'dropped $dropped${error == null ? '' : ', error $error'})';
}

/// Runs REL-1 once. See the top of this file.
class TauriMigration {
  TauriMigration({required this.source, required this.store, required this.platform, this.prefs});

  /// Set after a run that finished; then only leftovers are deleted.
  static final doneKey = PrefKeys.flag('migration.tauriImported');

  final TauriSource source;
  final ComputerStore store;
  final PdPlatform platform;

  /// The app prefs; null = the prefs are not carried over and prefs.json is
  /// kept (and no marker is written).
  final PrefsStore? prefs;

  static bool _standsFor(SavedComputer have, SavedComputer tauri) =>
      have.id == tauri.id || (have.name == tauri.name && have.addrs.any(tauri.addrs.contains));

  SavedComputer? _match(SavedComputer tauri) {
    for (final c in store.all) {
      if (_standsFor(c, tauri)) return c;
    }
    return null;
  }

  List<String> _present(TauriData d) => [
    if (d.hasComputersFile) TauriFiles.computers,
    // Tauri's half-written file, if it crashed mid-write: always try.
    TauriFiles.computersTmp,
    if (d.hasPrefsFile && prefs != null) TauriFiles.prefs,
    // The Tauri WebView's own data: dead once the computers are moved.
    ...TauriFiles.webview,
  ];

  Future<MigrationReport> run() async {
    final TauriData? data;
    try {
      data = await source.read();
    } on PlatformException catch (e) {
      return MigrationReport(outcome: MigrationOutcome.failed, error: 'read: ${e.code}');
    }
    if (data == null) return MigrationReport.none;

    final p = prefs;
    if (p != null && p.get(doneKey)) {
      final dropped = await _drop(_present(data));
      return MigrationReport(outcome: MigrationOutcome.cleanedUp, dropped: dropped);
    }

    // ---- computers ----
    final imported = <String>[];
    final targets = <String>{}; // store ids that stand for a Tauri computer now
    var already = 0, lost = 0, invalid = 0;
    var unreadable = false;
    if (data.hasComputersFile) {
      final file = parseTauriComputers(data.computers);
      unreadable = !file.readable;
      invalid = file.invalid;
      for (final e in file.entries) {
        final have = _match(e.computer);
        if (have != null) {
          already++;
          targets.add(have.id);
          continue;
        }
        String? token;
        if (isSealed(e.storedToken)) {
          try {
            token = await platform.unseal(e.storedToken);
          } on PlatformException catch (x) {
            return MigrationReport(
              outcome: MigrationOutcome.retryLater,
              imported: List.unmodifiable(imported),
              alreadyThere: already,
              lost: lost,
              invalid: invalid,
              error: 'unseal: ${x.code}',
            );
          }
          if (token == null || token.isEmpty) {
            lost++;
            continue;
          }
        } else {
          token = e.storedToken; // an older Tauri file with a plain token
        }
        try {
          await store.add(e.computer, token);
        } catch (x) {
          return MigrationReport(
            outcome: MigrationOutcome.failed,
            imported: List.unmodifiable(imported),
            alreadyThere: already,
            lost: lost,
            invalid: invalid,
            error: 'store: ${x.runtimeType}',
          );
        }
        imported.add(e.computer.id);
        targets.add(e.computer.id);
      }
    }

    // ---- prefs ----
    var prefsApplied = false;
    if (p != null) {
      try {
        final tp = data.hasPrefsFile ? TauriPrefs.parse(data.prefs) : null;
        if (tp != null) {
          await p.set(SettingsPrefs.notifyNeedsYou, tp.notifyBlocked);
          await p.set(SettingsPrefs.notifyFinished, tp.notifyDone);
          await p.set(SettingsPrefs.lockScreenDetails, tp.showTextOnLock);
          await p.set(SettingsPrefs.keepConnected, tp.keepConnected);
          final mutes = MutedProjects(p);
          for (final cid in targets) {
            for (final root in tp.muted) {
              await mutes.setMuted(cid, root, true);
            }
          }
          prefsApplied = true;
        }
        await p.set(doneKey, true);
        await p.flush();
      } catch (x) {
        return MigrationReport(
          outcome: MigrationOutcome.failed,
          imported: List.unmodifiable(imported),
          alreadyThere: already,
          lost: lost,
          invalid: invalid,
          unreadable: unreadable,
          error: 'prefs: ${x.runtimeType}',
        );
      }
    }

    final dropped = await _drop(_present(data));
    return MigrationReport(
      outcome: MigrationOutcome.done,
      imported: List.unmodifiable(imported),
      alreadyThere: already,
      lost: lost,
      invalid: invalid,
      unreadable: unreadable,
      prefsApplied: prefsApplied,
      dropped: dropped,
    );
  }

  Future<List<String>> _drop(List<String> names) async {
    try {
      return List.unmodifiable(await source.drop(names));
    } on PlatformException {
      return const []; // left in place; the next start deletes them
    }
  }
}

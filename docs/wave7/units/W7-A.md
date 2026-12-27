# W7-A: migration from the Tauri app (REL-1)

Status: done, not wired in yet (parallel-coding mode). 26/26 unit tests pass. The analyzer
reports 0 issues. The Kotlin compiles in a throwaway APK build.

## Contract (defined by W7-A)

```dart
// lib/features/migration/providers.dart
Future<MigrationReport> runTauriMigrationAtStart({
  required ComputerStore store, required PdPlatform platform,
  PrefsStore? prefs, TauriSource? source, Duration limit = const Duration(seconds: 10)});
final tauriSourceProvider     = Provider<TauriSource>(...);       // ChannelTauriSource()
final migrationReportProvider = Provider<MigrationReport>(...);   // MigrationReport.none until overridden

// lib/features/migration/migration.dart
enum MigrationOutcome { nothing, done, cleanedUp, retryLater, failed }
class MigrationReport { outcome; List<String> imported; int alreadyThere, lost, invalid;
  bool unreadable, prefsApplied; List<String> dropped; String? error; String? summary; }
class TauriMigration { TauriMigration({source, store, platform, PrefsStore? prefs});
  static final doneKey = PrefKeys.flag('migration.tauriImported'); Future<MigrationReport> run(); }
```

Channel **`pd/migration`** (Kotlin `com.zico.playdown.mobile.migration.TauriMigrationChannel`):

| Method | Args | Returns |
|---|---|---|
| `read` | none | `null` when neither Tauri file exists. Otherwise `{dir: String, computers: String?, prefs: String?, oversize: List<String>}`. Files over 1 MiB are not read; their names go in `oversize`. A file that is not UTF-8 is returned as `""`. |
| `drop` | `{names: List<String>}` | `List<String>`: the names it deleted. Only `computers.json`, `computers.json.tmp` and `prefs.json` are accepted; any other name is ignored. |

Errors: `io` (exception class name as the message). Work runs off the main thread.

Pref key it adds: `migration.tauriImported` (bool). It writes these existing W5-B keys:
`settings.notifyNeedsYou`, `settings.notifyFinished`, `settings.lockScreenDetails`,
`settings.keepConnected` and `settings.mutedProjects` (through `MutedProjects.setMuted`).

## Where the Tauri app kept its data (checked in code)

- Tauri `app_data_dir()` on Android is `Context.getDataDir()`. Source: tauri 2.13.1 `PathPlugin.getDataDir`, used by `path/android.rs app_data_dir`. Files (`TR/lib.rs:180-190`):
  - `/data/user/0/com.zico.playdown.mobile/computers.json`, written with an atomic `.json.tmp`;
  - `/data/user/0/com.zico.playdown.mobile/prefs.json` (`alerts::Prefs`, snake_case, `serde(default)`).
- The Flutter store is at `<dataDir>/files/computers.json` (`getApplicationSupportDirectory` = `getFilesDir`, path_provider_android 2.3.1). The two paths never collide.
- Tokens: `"sealed:" + base64(iv12 ‖ AES-256-GCM)`, Keystore alias `playdown-tokens` (`Alerts.kt:57-93`). W1-B's `pd/platform` uses the same alias, parameters and format. So after an update with the same id and signing key, `unseal` reads the Tauri tokens unchanged. The migration unseals each token and `ComputerStore.add` seals it again (new IV, same key), so no token is ever on disk in the clear.
- Not migrated (as FEATURE_MAP says): WebView localStorage (recent and seen folders, `pd-device-name`).

## Behaviour

1. `read()`. Returns `null` on a fresh install, on the `.dev` debug build (different data folder) and on iOS. Result: `nothing`.
2. If `migration.tauriImported` is already set, it only deletes leftover Tauri files (`cleanedUp`). A computer forgotten in the Flutter app never comes back.
3. Each Tauri computer the store does not already have is added with its token, in Tauri order. "Already has" uses the store's own re-pair rule: same id, or same name and a shared address. A newer Flutter pairing wins. When the store starts empty, every computer is imported, which is the FEATURE_MAP rule. Computers keep `id, name, addrs[{addr,kind}], access, added`. The new fields take their defaults (`keepConnected` true).
4. Plain tokens from an old Tauri file are imported as they are, and the store seals them.
5. `unseal` returns null (the key is gone): that computer is dropped and counted in `lost`. This is what Tauri did.
6. `unseal` throws `PlatformException` (Keystore not usable right now): the result is `retryLater`. Nothing is deleted and no marker is written. The next start carries on, and the computers it already added are skipped.
7. A store write fails: `failed`, with nothing deleted.
8. `prefs.json` sets these keys: `notify_blocked` → `settings.notifyNeedsYou`, `notify_done` → `settings.notifyFinished`, `show_text_on_lock` → `settings.lockScreenDetails`, `keep_connected` → `settings.keepConnected`. Tauri matched `muted` roots on the root only, on every computer, so they become `MutedProjects` entries for every computer that now stands for a Tauri one.
9. Marker set, `prefs.flush()`, then `drop([computers.json, computers.json.tmp, prefs.json])`. Result: `done`. A `computers.json` that is not readable or too big is dropped too, because Tauri read it as empty. With no `PrefsStore` passed in, `prefs.json` is kept and no marker is written.
10. `runTauriMigrationAtStart` never throws. It stops waiting after `limit` (10 s) and returns `failed` / `timeout`. The run keeps going in the background, and the store's `changes()` stream updates the UI. Logs show counts only, never tokens.
11. If `pd/migration` is not registered (`MissingPluginException`) on Android, it falls back to plain file access on `dirname(getApplicationSupportDirectory())`, which is the same folder.

## Files

| File | What |
|---|---|
| `lib/features/migration/tauri_source.dart` | `TauriFiles`, `TauriData`, `TauriSource`, `FileTauriSource`, `ChannelTauriSource` (with the file fallback) |
| `lib/features/migration/tauri_files.dart` | `parseTauriComputers` / `TauriComputersFile` / `TauriComputer`, `TauriPrefs.parse` |
| `lib/features/migration/migration.dart` | `TauriMigration`, `MigrationReport`, `MigrationOutcome` |
| `lib/features/migration/providers.dart` | `runTauriMigrationAtStart`, `tauriSourceProvider`, `migrationReportProvider` (re-exports) |
| `native_wip/W7-A/android/app/src/main/kotlin/com/zico/playdown/mobile/migration/TauriMigrationChannel.kt` | the `pd/migration` channel |
| `test_wip/W7-A/migration_test.dart` | 26 tests |

Manifest: **no entries needed** (no permission, receiver or service). No new packages.

## Tests and results

- `flutter test test_wip/W7-A/` → **26 passed**. They cover:
  - parsers (the real serde shape, broken entries, a repeated id, not-a-list, prefs defaults);
  - import into an empty store: tokens readable, file holds `sealed:` and never the raw token, survives a restart;
  - plain-token file; already-present computers (by id, and by name + address), with mutes following the store entry;
  - key gone; key store down then up (retry); marker set (cleanup only); unreadable, not-UTF-8 and oversize files;
  - no prefs store; prefs file only; store write failure; no token in the report;
  - channel read/drop with name filtering; channel missing → file fallback; non-Android; start helper timeout and channel error; end to end.
- `flutter analyze lib/features/migration test_wip/W7-A lib/main.dart`, run in a copy with the analyzer exclusion removed and main.dart wired → **0 issues**.
- Kotlin: in `../wip-check-W7-A` (deleted afterwards), with the channel file plus the MainActivity registration below plus the main.dart wiring, `flutter build apk --debug --target-platform android-arm64` → **built**. `TauriMigrationChannel` and `pd/migration` are in the APK's dex files.
- Not run: the live REL-1 check, because it needs emulators (integrator).

## Integration steps (exact)

1. **Kotlin:** copy `native_wip/W7-A/android/app/src/main/kotlin/com/zico/playdown/mobile/migration/TauriMigrationChannel.kt` to `android/app/src/main/kotlin/com/zico/playdown/mobile/migration/TauriMigrationChannel.kt`.
2. **MainActivity.kt** is W6-B's file. Apply these changes to whichever version lands. If W6-B moves engine setup somewhere else, register the channel next to `PdPlatformChannel`:
   ```kotlin
   import com.zico.playdown.mobile.migration.TauriMigrationChannel
   // field
   private var migration: TauriMigrationChannel? = null
   // in configureFlutterEngine, after PdPlatformChannel(...)
   migration?.dispose()
   migration = TauriMigrationChannel(this, flutterEngine.dartExecutor.binaryMessenger)
   // in cleanUpFlutterEngine, before super
   migration?.dispose()
   migration = null
   ```
   The constructor takes any `Context` (it uses the application context), so a service-owned engine works too.
3. **lib/main.dart:**
   - add `import 'features/migration/providers.dart';`;
   - after `prefs = await SqflitePrefsStore.open()` and before the `ProviderContainer`, add:
     ```dart
     final migration = await runTauriMigrationAtStart(store: store, platform: platform, prefs: prefs);
     ```
   - add the override `migrationReportProvider.overrideWithValue(migration),`.
   - Leave `initialLocation: store.all.isEmpty ? …` as it is: it is now worked out after the migration, so migrated users start on P1.
4. **analysis_options.yaml:** remove `- lib/features/migration/**` from `analyzer.exclude`.
5. **Tests:** move `test_wip/W7-A/migration_test.dart` to `test/features/migration/migration_test.dart`. Imports are package imports, so no change is needed.
6. Optional UI: show `ref.read(migrationReportProvider).summary` once, for example as a snackbar on P1 ("Moved 2 computers from the previous version" / "1 needs pairing again"). The design does not draw it, so it is not wired.
7. **Live REL-1 (integrator):**
   - uninstall `com.zico.playdown.mobile`, install the Tauri 1.0.0 APK and pair L0;
   - `adb shell run-as com.zico.playdown.mobile ls` should show `computers.json` at the data root;
   - install the Flutter **release** APK over it. It needs the same id and the **same signing key as Tauri**; release is signed with debug keys today, so this blocks the check until signing is done;
   - expect: the computer is listed and connects without pairing; `run-as … ls` no longer shows `computers.json` / `prefs.json` at the root; `files/computers.json` holds `sealed:`;
   - logcat shows `migration: MigrationReport(done, imported 1, …)`.

## Notes for other units

- **W6-B:** the Tauri app's notification channels `alerts` (high importance) and `watching` (min importance) are still registered after the update. Reuse those ids, or delete the ones you do not use (`NotificationManager.deleteNotificationChannel`). The migration does not touch them.
- **W5-B:** the migration writes your `SettingsPrefs` keys and uses `MutedProjects.setMuted` (read-only use of your API, no change requested). `lib/features/settings/**` has to be wired by the time this lands.
- **Integrator (signing):** the Keystore key is per app UID. Only an update signed with the Tauri key keeps it. A reinstall or a different key loses it, and then every computer counts as `lost` (pair again), which is the intended safe outcome.

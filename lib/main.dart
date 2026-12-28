import 'dart:async';
import 'dart:io' show Directory;

import 'package:flutter/material.dart';
import 'features/settings/data/settings_providers.dart' show mutedProjectsJanitorProvider;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/di/bridge.dart';
import 'app/di/scope.dart';
import 'features/alerts/data/alerts_providers.dart' show alertCenterProvider, alertPosterProvider, alertsLiveProvider;
import 'features/alerts/data/poster.dart' show NoopAlertPoster;
import 'features/alerts/platform/alerts_platform_providers.dart'
    show alertAnswerSendProvider, alertsPlatformProvider, alertsPlatformWiringProvider;
import 'app/files_routes.dart';
import 'app/live.dart';
import 'app/router.dart';
import 'features/computers/data/providers.dart';
import 'features/background/background_providers.dart' show backgroundPolicyProvider, backgroundServiceProvider;
import 'data/offline/offline_store.dart';
import 'features/composer/drafts.dart';
import 'features/composer/unsent_files.dart';
import 'features/housekeeping/device.dart';
import 'features/housekeeping/limits.dart';
import 'features/housekeeping/providers.dart';
import 'features/migration/providers.dart';
import 'features/offline_copy/data/copy_store.dart';
import 'features/offline_copy/data/offline_copies.dart' show offlineCopiesProvider;
import 'features/computers/ui/wiring.dart';
import 'features/prefs/prefs_store.dart';
import 'features/pairing/data/first_load.dart' show firstLoadProvider, liveFirstLoad;
import 'features/usage/data/usage_recorder.dart';
import 'features/sessions/data/providers.dart' show sessionRootLookupProvider, sessionsIndexProvider;
import 'platform/platform.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Edge-to-edge, light status/navigation icons on the dark background.
  // No orientation lock: portrait and landscape on phones and tablets.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  ));

  // What is read before the first frame is opened at the same time.
  final prefsF = _openPrefs(), draftsF = _openDrafts(), offlineF = _openOffline(SqfliteOfflineStore.open);
  final openFilesF = _openOffline(SqfliteOfflineStore.openFiles, maxItem: OfflineStore.maxOpenItem);
  final ramF = const ChannelHousekeepingDevice().ram();
  final supportF = _folder(getApplicationSupportDirectory), cacheF = _folder(getTemporaryDirectory);

  // The saved computers are read before the first frame: the start screen
  // depends on them (P0 while there are none), and the links start at once.
  final platform = ChannelPdPlatform();
  ComputerStore store;
  try {
    store = await openComputerStore(platform);
  } catch (e) {
    // Should not happen (an unreadable file is moved aside to .bad). Keep
    // the app usable; pairings of this run are not kept.
    debugPrint('computers: could not open the store ($e)');
    store = JsonComputerStore.memory();
  }

  // Preferences are read synchronously by screens, so they load first too.
  final prefs = await prefsF;

  // REL-1 (W7-A): computers paired in the Tauri app (1.0.x, same app id and
  // Keystore key) move into the store before the links start and before the
  // start route is chosen, so a migrated user starts on P1. Never throws;
  // capped at 10 s.
  final migration = await runTauriMigrationAtStart(store: store, platform: platform, prefs: prefs);

  // Composer drafts (W3-B): kept per computer + chat across restarts.
  final drafts = await draftsF;

  // The last state of files and meters, for computers that are offline.
  final offline = await offlineF;
  // The files open in the editor, with edits not saved yet.
  final openFiles = await openFilesF;
  for (final s in [offline, openFiles]) {
    unawaited(s.keepOnly({for (final c in store.all) c.id}).catchError((Object _) {}));
  }
  // Projects kept for offline.
  final copies = await _openCopies(await supportF);
  unawaited(copies?.keepOnly({for (final c in store.all) c.id}).catchError((Object _) {}));
  final place = await supportF;
  final unsent = UnsentFiles(place == null ? null : UnsentFiles.placeIn(place));
  unawaited(unsent.keepOnly({for (final c in store.all) c.id}).catchError((Object _) {}));
  final ram = await ramF, support = await supportF, cache = await cacheF;

  final container = ProviderContainer(
    overrides: [
      prefsStoreProvider.overrideWithValue(prefs),
      draftStoreProvider.overrideWithValue(drafts),
      unsentFilesProvider.overrideWithValue(unsent),
      offlineStoreProvider.overrideWithValue(offline),
      openFilesStoreProvider.overrideWithValue(openFiles),
      copyStoreProvider.overrideWithValue(copies),
      memoryLimitsProvider.overrideWithValue(MemoryLimits.forRam(ram)),
      housekeeperProvider.overrideWith((ref) => appHousekeeper(ref, support: support, cache: cache)),
      pdPlatformProvider.overrideWithValue(platform),
      computerStoreProvider.overrideWithValue(store),
      migrationReportProvider.overrideWithValue(migration),
      // Live data on P0, P6, P7, T5 and pairing (null = mock fixtures, tests).
      computerStoreSeamProvider.overrideWith((ref) => ref.watch(computerStoreProvider)),
      firstLoadProvider.overrideWith(liveFirstLoad),
      // Files, editor and search (wave 4) over one files repo per computer.
      ...liveFilesOverrides(),
      // Wave 6: one `pd/alerts` object (W6-B) posts the system notifications
      // (W6-A), switches the "Keep connected" service (W6-C) and hands
      // notification taps / Allow / Deny back to Dart. iOS: NoAlertsPlatform.
      alertPosterProvider.overrideWith(
        (ref) => ref.watch(alertsLiveProvider) ? ref.watch(alertsPlatformProvider) : const NoopAlertPoster(),
      ),
      backgroundServiceProvider.overrideWith((ref) => ref.watch(alertsPlatformProvider)),
      // Allow / Deny on a notification goes through the alert center, which
      // also closes the matching in-app banner.
      alertAnswerSendProvider.overrideWith(
        (ref) => (r) => ref
            .read(alertCenterProvider)
            .answer(computer: r.computer, session: r.session, req: r.req, act: r.act),
      ),
    ],
  );
  // Saved computers → links, and what the links learn → the store.
  container.read(computerLinkFeederProvider);
  // Which computers stay connected in the background, and the foreground
  // service that keeps the app alive for them (W6-C, D-7).
  container.read(backgroundPolicyProvider);
  // The sessions index listens from the start, so no link's hello (home
  // folder, Playdown running) goes by before a screen asks for sessions.
  container.read(sessionsIndexProvider);
  // Alerts (W6-A): one tracker per computer from the first list on, so the
  // first `sessions` after each connect is the baseline.
  container.read(alertCenterProvider);
  // Android notifications (W6-B): `pd/alerts` handlers, a tap that started
  // the app (cold start), and stale "needs you" notifications of an earlier run.
  container.read(alertsPlatformWiringProvider);

  container.listen(mutedProjectsJanitorProvider, (_, _) {});
  // Keeps disk and memory inside their limits.
  container.read(housekeeperProvider)?.start();
  // What the app uses (Settings, Resource usage).
  final deps = bridgedDeps(container);
  if (support != null) {
    registerUsage(deps, support);
    deps<UsageRecorder>().start();
  }
  // Projects kept for offline are looked at a few seconds from now.
  container.read(offlineCopiesProvider);

  runApp(UncontrolledProviderScope(
    container: container,
    child: DepsScope(
      deps: deps,
      child: PlaydownApp(
        initialLocation: store.all.isEmpty ? Routes.welcome : Routes.sessions,
        needsWelcome: () => store.all.isEmpty,
        // Phone → tablet: a live session's location opens its folder.
        sessionRoot: (cid, sid) => container.read(sessionRootLookupProvider)(cid, sid),
      ),
    ),
  ));
}

Future<PrefsStore> _openPrefs() async {
  try {
    return await SqflitePrefsStore.open();
  } catch (e) {
    debugPrint('prefs: could not open the store ($e)');
    return MemoryPrefsStore();
  }
}

Future<DraftStore> _openDrafts() async {
  try {
    return await SqfliteDraftStore.open();
  } catch (e) {
    debugPrint('drafts: could not open the store ($e)');
    return MemoryDraftStore();
  }
}

Future<OfflineStore> _openOffline(
  Future<OfflineStore> Function() open, {
  int maxItem = OfflineStore.maxItem,
}) async {
  try {
    return await open();
  } catch (e) {
    debugPrint('offline: could not open the store ($e)');
    return MemoryOfflineStore(maxItem: maxItem);
  }
}

Future<CopyStore?> _openCopies(Directory? support) async {
  if (support == null) return null;
  try {
    return await CopyStore.open(CopyStore.placeIn(support));
  } catch (e) {
    debugPrint('offline copies: could not open the store ($e)');
    return null;
  }
}

Future<Directory?> _folder(Future<Directory> Function() get) async {
  try {
    return await get();
  } catch (_) {
    return null;
  }
}

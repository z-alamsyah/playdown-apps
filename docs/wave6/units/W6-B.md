# W6-B: Android notifications, the background service and opening from a notification

Status: done (parallel-coding mode). Nothing in `android/`, `ios/` or any existing file was
changed. The native code is in `native_wip/W6-B/`. The Dart code is in
`lib/features/alerts/platform/`, which the analyzer skips for now. The tests are in
`test_wip/W6-B/`. Nothing is committed.

Features: NOTIF-3 (system notifications, Allow / Deny buttons, opening the session from a
notification), and the native part of NOTIF-4 (the "Watching N computers" foreground service
that keeps the Dart engine alive, D-7). Decisions applied: D-1 (native channel, no package),
D-7, D-12 and D-15.

## 0. Contracts this unit defines (read these first)

### 0.1 The `pd/alerts` method channel

The channel is bound to the process's Flutter engine, not to the activity. It keeps working
while no screen is attached. `pd/platform` is created per activity and disappears when the
activity is destroyed, so it cannot carry background calls.

| Direction | Method | Arguments | Answer |
|---|---|---|---|
| Dart → Android | `postAlert` | `{key, kind: needsYou\|finished, title, text, publicTitle, publicText, lockVisible, computer, ws, session, root, req}`. This is exactly W6-A `AlertPost.toArgs()`. | `'posted'` \| `'visible'` (activity resumed, nothing posted) \| `'off'` (notifications off) \| `'bad'` (no key) |
| Dart → Android | `cancelAlert` | `{key}` | null |
| Dart → Android | `cancelAllAlerts` | none | null. The "Watching" notification stays. |
| Dart → Android | `activeAlerts` | none | `List<{key, kind}>` |
| Dart → Android | `canPostAlerts` | none | bool |
| Dart → Android | `appVisible` | none | bool (`MainActivity` is resumed) |
| Dart → Android | `service` | `{on: bool, text: String, count: int}`. This is exactly W6-C `BackgroundService.set`. | bool. `false` means Android refused to start the service from the background (Android 12+), so ask again on resume. `on:false` always answers `true`. |
| Dart → Android | `serviceRunning` | none | bool |
| Dart → Android | `takeOpen` | none | `{id, computer, session, ws, root}` or null. This is the newest notification tap not yet given to Dart (cold start). |
| Android → Dart | `open` | `{id, computer, session, ws, root}` | `true` when handled. Without a Dart handler the tap is kept for `takeOpen`. |
| Android → Dart | `action` | `{key, computer, session, req, act: allow\|deny}` | `true` when the answer was sent. Android then removes the notification. On `false` it stays, and a tap on it opens the session. |

- **Key:** `"{computer}/{session}"`. It is the notification tag; the id is the key's hash.
  Posting the same key replaces the notification.
- **Channels:**
  - `alerts` (Needs you): high importance. It has the same id as the Tauri channel, so the
    user's channel settings carry over.
  - `finished`: default importance.
  - `watching`: minimum importance, silent, secret on the lock screen.
- **Lock screen:** the notification is private unless `lockVisible` is true. The public
  version shows only `publicTitle` / `publicText` ("A session needs you").
- **Buttons:** Allow / Deny appear only when `req` is non-empty and `kind` is `needsYou`. W6-A
  `composePost` leaves `req` empty for questions, plans and view-only devices. On Android 12+
  `setAuthenticationRequired(true)` makes the user unlock first (D-12).
- **No double alert:** Android never posts while the activity is resumed. W6-A also checks
  the Dart foreground state.

### 0.2 Dart API (`lib/features/alerts/platform/`)

- `AlertsPlatform` is the interface. It **implements W6-A `AlertPoster` (`post`, `cancel`) and
  W6-C `BackgroundService` (`set`)**, so one object serves all three units. It also has:
  - `postAlert(AlertPost) → PostOutcome`, `cancelAll()`, `active() → List<ShownAlert>`;
  - `canPost()`, `appVisible()`, `serviceRunning()`;
  - `takeOpen() → AlertOpenRequest?`;
  - `setHandlers({onOpen, onAction})`.

  Implementations: `ChannelAlertsPlatform` (`pd/alerts`), `NoAlertsPlatform` (iOS per D-15,
  mock mode), and `FakeAlertsPlatform` for tests. The fake has `tap(...)` and `press(...)`,
  and other units may use it.
- `AlertOpenRequest {id, computer, session, ws, root}` and
  `AlertActionRequest {key, computer, session, req, act}`.
- `AlertOpenHolder` holds a notification tap until the computer's link is up and its sessions
  are listed, at most 15 s (Tauri `TabletApp.svelte`):
  - The newest tap wins. The same tap arriving twice (`open` + `takeOpen`) counts once.
  - Taps for computers that are not paired are ignored.
  - A link waiting out its backoff is retried at once.
  - The integrator sets `.consumer`. A target that is ready before the consumer is set waits
    for it.
- `AlertOpenTarget.location({required bool tablet})`:
  - phone: P4 `/session/:cid/:sid`;
  - tablet: `/t/folder/:cid/:root?session=` (uses W6-A `alertLocation`);
  - session gone: home on the phone, the folder (or home) on the tablet.
- `AlertActionAnswerer.answer(AlertActionRequest) → Future<bool>`:
  - waits up to 7 s for a reconnecting link (Android gives a receiver about 10 s);
  - a view-only device answers `false`;
  - a session that is no longer blocked answers `true` without sending, so the stale
    notification goes;
  - a session now blocked on another request (`pv.r` ≠ req) answers `false`;
  - otherwise it sends `{op: ui_allow|ui_deny, id, req}`, or calls the injected sender.
- `StaleAlertSweeper.sweep()`: at start, "needs you" notifications from an earlier run go
  away when their session no longer waits, or at once when the computer was forgotten.
  "Finished" notifications stay. A computer that does not answer within 30 s is left alone.

Providers in `alerts_platform_providers.dart`:

| Provider | Type | Notes |
|---|---|---|
| `alertsPlatformSupportedProvider` | `bool` | Android only |
| `alertsPlatformProvider` | `AlertsPlatform` | Android: `ChannelAlertsPlatform`; otherwise `NoAlertsPlatform` |
| `alertOpenHolderProvider` | `AlertOpenHolder` | |
| `alertAnswerSendProvider` | `bool Function(AlertActionRequest)?` | null = the op is sent on the link |
| `alertActionAnswererProvider` | `AlertActionAnswerer` | |
| `alertsPlatformWiringProvider` | `void` | Sets the handlers, takes the cold-start tap, sweeps stale notifications. Inert while `computerStoreSeamProvider` is null. |

## 1. Files

| File | What |
|---|---|
| `native_wip/W6-B/android/app/src/main/kotlin/com/zico/playdown/mobile/MainActivity.kt` | **Replaces** the existing one (keeps the W1-B `PdPlatformChannel` code as it was). Hands Flutter the process engine (`provideFlutterEngine`) and keeps it while the service runs (`shouldDestroyEngineWithHost`). Handles the OPEN intent (cold start, `onNewIntent`, and a new activity on a running engine). Re-pushes a `playdown://pair` link when attaching to a running engine. Sets `PdAlerts.visible` in `onResume` / `onPause`. Ignores restored or from-Recents intents. Stays `singleTop`. |
| `.../PdEngine.kt` (new) | One `FlutterEngine` per process. Binds `pd/alerts` to it. `releaseIfIdle()` destroys the engine when no activity is attached and the service is off. |
| `.../PdAlertsChannel.kt` (new) | The `pd/alerts` handler (section 0.1). Keeps the pending open. Sends `open` / `action` to Dart. |
| `.../PdAlerts.kt` (new) | The three channels; `post` (tap intent, public version, Allow / Deny with authentication required, per-kind extra); `cancel`; `active`; `cancelAll`; `canNotify`; the `visible` flag. Framework APIs only (no androidx). minSdk 24 is handled. |
| `.../PdConnectionService.kt` (new) | Foreground service:<br>- `specialUse` type on Android 14+; `START_NOT_STICKY`; silent `watching` notification titled "Playdown" with Dart's text; a tap opens the app like the launcher does.<br>- While running, a new text replaces the notification in place (no restart, so it works from the background).<br>- A stop that arrives before `startForeground` is held until right after it (avoids the "did not call startForeground" crash).<br>- `onDestroy` calls `PdEngine.releaseIfIdle()`. |
| `.../PdActionReceiver.kt` (new) | Allow / Deny receiver. Not exported. Uses `goAsync()` for up to 9 s and hands the press to Dart. Cancels the notification only when Dart sent the answer. When no Dart program runs, it does nothing (Tauri parity). |
| `native_wip/W6-B/android/app/src/main/res/drawable/ic_stat_playdown.xml` (new) | White silhouette icon for the status bar (alerts and the service). |
| `native_wip/W6-B/android/app/src/main/AndroidManifest.additions.xml` | Manifest blocks to copy (section 3). |
| `lib/features/alerts/platform/alerts_channel.dart` | `AlertsPlatform`, `ChannelAlertsPlatform`, `NoAlertsPlatform`, `PostOutcome`, `ShownAlert`, `AlertOpenRequest`, `AlertActionRequest` |
| `lib/features/alerts/platform/fake_alerts_platform.dart` | `FakeAlertsPlatform` |
| `lib/features/alerts/platform/open_from_notification.dart` | `AlertOpenHolder`, `AlertOpenTarget` |
| `lib/features/alerts/platform/notification_actions.dart` | `AlertActionAnswerer` |
| `lib/features/alerts/platform/stale_alerts.dart` | `StaleAlertSweeper` |
| `lib/features/alerts/platform/alerts_platform_providers.dart` | Providers and wiring; re-exports the files above |
| `test_wip/W6-B/*.dart` | 56 tests (section 4) plus `support.dart` (test clock, `TestLink`) |

## 2. How the background works (D-7)

1. `MainActivity.provideFlutterEngine` returns `PdEngine.obtain()`. Plugins register in the
   engine's constructor. The first activity's delegate starts Dart with its initial route
   (deep links work as before).
2. While `PdConnectionService.running` is true, `shouldDestroyEngineWithHost()` is false. When
   the activity goes (back, swiped from Recents, or reclaimed), the engine, the Dart `LinkHub`,
   the W6-A tracker and the W6-C policy keep running. The process stays alive because of the
   foreground service.
3. A tap on a notification or on the launcher icon creates a new `MainActivity`, which attaches
   to the running engine: the Dart state is kept. The tap reaches Dart at once through `open`.
4. With the service off, the engine goes with the activity, as before. If the service stops
   while no activity is attached, `releaseIfIdle` destroys the engine 1.5 s later.
5. If the process is gone, a tap starts it cold. `MainActivity` stores the tap in
   `PdAlertsChannel`, and Dart takes it at start with `takeOpen`. The holder then waits for
   the link (up to 15 s) and opens the session.

## 3. Integration steps (exact)

1. **Native files:**
   - Copy the six `.kt` files from
     `native_wip/W6-B/android/app/src/main/kotlin/com/zico/playdown/mobile/` to
     `android/app/src/main/kotlin/com/zico/playdown/mobile/`. `MainActivity.kt` overwrites the
     existing file. `PdPlatformChannel.kt` is not touched, so W5-B's battery methods merge
     independently.
   - Copy `native_wip/W6-B/android/app/src/main/res/drawable/ic_stat_playdown.xml` to
     `android/app/src/main/res/drawable/`.
2. **Manifest** (`android/app/src/main/AndroidManifest.xml`):
   - Add next to the other permissions:
     ```xml
     <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
     <uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE" />
     ```
   - Add inside `<application>`, after `</activity>`:
     ```xml
     <service android:name=".PdConnectionService" android:exported="false"
         android:foregroundServiceType="specialUse">
         <property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
             android:value="Keeps a connection to the user's own computers open so a waiting terminal or chat can be announced" />
     </service>
     <receiver android:name=".PdActionReceiver" android:exported="false" />
     ```
   - `POST_NOTIFICATIONS` and `launchMode="singleTop"` are already there.
3. **W7-A `pd/migration`:** `TauriMigrationChannel(context, messenger)` can be created in
   `PdEngine.obtain` (marked with a comment there) or in `MainActivity.configureFlutterEngine`.
   Either works. `PdEngine` is better, because it is created once per engine.
4. **analysis_options.yaml:** remove `lib/features/alerts/**` from `analyzer.exclude` (shared
   with W6-A).
5. **Tests:** move `test_wip/W6-B/*.dart` to `test/features/alerts/platform/`. The imports are
   `package:` imports plus `support.dart` in the same folder, so no edits are needed.
6. **W6-A poster** (`lib/features/alerts/data/alerts_providers.dart`, `alertPosterProvider`).
   Change its live branch to `ref.watch(alertsPlatformProvider)`, or override it in
   `main.dart`:
   ```dart
   alertPosterProvider.overrideWith((ref) =>
       ref.watch(alertsLiveProvider) ? ref.watch(alertsPlatformProvider) : const NoopAlertPoster()),
   ```
   `ChannelAlertPoster(channel: const MethodChannel('pd/alerts'))` also works. The default
   channel name `pd/platform` must **not** be kept.
7. **W6-C service** (`lib/features/background/background_providers.dart`,
   `backgroundServiceProvider`). Use the same object:
   ```dart
   backgroundServiceProvider.overrideWith((ref) => ref.watch(alertsPlatformProvider)),
   ```
   On iOS this is `NoAlertsPlatform`, whose `set(on:true)` answers false, the same as
   `NoBackgroundService`. `ChannelBackgroundService(channel: const MethodChannel('pd/alerts'))`
   is equivalent. The default `pd/platform` must **not** be kept: it has no handler while no
   activity is attached, so the service could not be stopped or relabelled from the
   background.
8. **Allow / Deny through W6-A** (optional; this also closes the matching banner). Add to the
   `main.dart` overrides:
   ```dart
   alertAnswerSendProvider.overrideWith((ref) => (r) => ref.read(alertCenterProvider)
       .answer(computer: r.computer, session: r.session, req: r.req, act: r.act)),
   ```
   Without this override, the answerer sends `ui_allow` / `ui_deny` on the link itself.
9. **main.dart:** after `container.read(sessionsIndexProvider);` (and after W6-A's
   `alertCenterProvider`), add:
   ```dart
   container.read(alertsPlatformWiringProvider);
   ```
10. **Router hookup** (`lib/app/app.dart`, `_PlaydownAppState`). Open the target on the
    router:
    ```dart
    @override
    void initState() {
      super.initState();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ProviderScope.containerOf(context, listen: false).read(alertOpenHolderProvider).consumer =
            (t) => _router.go(t.location(tablet: layoutClass.isTablet));
      });
    }
    ```
    In `dispose()`, set it back to null the same way, before `_router.dispose()`. Converting
    the widget to a `ConsumerStatefulWidget` is equivalent.
11. **Version bump** (D-11) and STATUS, as usual.

## 4. Tests and checks

| Check | Result |
|---|---|
| `flutter analyze lib/features/alerts/platform test_wip/W6-B` (copy with the exclusion removed; a deliberate error proved both paths are analyzed) | No issues |
| `flutter test test_wip/W6-B` (throwaway copy, then this folder) | 56 pass |
| `flutter build apk --debug` with the native files + manifest blocks applied (throwaway copy `../wip-check-W6-B/`, now deleted) | OK. Merged manifest has the service (`specialUse`) and the receiver. |
| `gradlew :app:compileDebugKotlin --rerun-tasks` | No Kotlin warnings or errors |
| `gradlew :app:lintDebug` | None on W6-B files after a `StaticFieldLeak` suppression (it holds only the application context). Pre-existing warnings in `PdPlatformChannel.kt` remain. |

The 56 tests by file:

- **`alerts_channel_test.dart`** (16):
  - every Dart → Android method, its arguments and how its answer is read;
  - fallbacks when there is no native side, and on platform errors;
  - Android → Dart `open` / `action`, including without a handler, with a failing handler,
    and with an unknown `act`;
  - W6-A `ChannelAlertPoster` and W6-C `ChannelBackgroundService`, pointed at the test
    channel, produce exactly the arguments the Kotlin side reads.
- **`open_from_notification_test.dart`** (16):
  - opens at once when the link is ready; holds during a cold start; retries a link in
    backoff;
  - drops after 15 s when the link stays down; opens without the session when it is gone;
    opens without a session when Playdown is closed or there is no list;
  - ignores forgotten computers; de-duplicates the same tap; the newest tap wins;
  - a consumer set late still gets the target; the folder root is taken from `workspaces`;
  - phone and tablet locations.
- **`notification_actions_test.dart`** (10):
  - allow / deny ops; view-only; waiting for a reconnect; a link that stays down;
  - answered on the computer meanwhile; session gone; blocked on another request; no list
    yet; custom sender.
- **`stale_alerts_test.dart`** (6): sweep rules (blocked stays; finished stays; forgotten
  computer; no answer; no sessions; Playdown closed).
- **`providers_test.dart`** (8):
  - cold-start `takeOpen` is held until the link is up; warm tap; Allow through the wiring;
    custom sender;
  - inert when not wired; handlers removed on dispose; stale sweep at start;
  - channel on Android, none on iOS.

Not run on a device: emulators were excluded for this step. The integrator's live acceptance
covers the NOTIF-3 / NOTIF-4 checks:
- `status t1 blocked` with the app in the background shows "Needs you — main · A";
- a tap opens P4, from both a cold and a warm start;
- Allow → `fake.log ui_allow` and the notification is gone;
- `status t1 idle` withdraws it (W6-A cancels by key);
- the lock screen with details off shows "A session needs you";
- "Watching N computers" is shown;
- after `adb shell dumpsys deviceidle force-idle`, an alert still arrives;
- the cold start is checked by force-stopping the app, posting from an earlier run, and
  tapping.

## 5. Notes and limits

- **`pd/platform` without a screen.** While no activity is attached (background with "Keep
  connected"), `pd/platform` has no handler: `seal`, `unseal`, `deviceName` and W5-B's battery
  calls answer `MissingPluginException`. The links are not affected, because
  `JsonComputerStore.token` caches the plain token after the first unseal. Pairing and
  settings always run with a screen. This is why every background call is on `pd/alerts`.
- **Allow / Deny when the process was restarted just for the broadcast.** No Dart program is
  running then, so nothing answers and the notification stays. A tap on it opens the app.
  This is the same as Tauri.
- **No boot receiver**, the same as Tauri: open Playdown once after a reboot to resume.
- **Separate channel for Finished** (the optional Flutter addition in FEATURE_MAP):
  `finished`, default importance.
- **Requests to other owners** (section 3 has the exact lines):
  - W6-A: the live poster on `pd/alerts`.
  - W6-C: the service on `pd/alerts`.
  - Integrator: `main.dart` wiring and the `app.dart` consumer.
  - W7-A: register `pd/migration` in `PdEngine` or `MainActivity`.

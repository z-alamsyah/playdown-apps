# W6-C Background policy (NOTIF-4, SET-2 live count)

Status: done. The integration was tested on a throwaway copy of the whole project: full
`flutter analyze` was clean and the full `flutter test` passed (867 passed, 10 skipped, 0
failed). Nothing in `lib/` outside `lib/features/background/**` was edited. Nothing in `android/`
or `ios/` was touched.

## 0. Contracts this unit defines

**W6-C ↔ W6-B: the foreground service switch.** It goes over W6-B's `pd/alerts` channel
(`native_wip/W6-B/.../PdAlertsChannel.kt`, already implemented there with this exact shape):

```
service {on: bool, text: String, count: int} -> bool
  on=true  : start the foreground service, or update its text in place if it already runs
  on=false : stop it
  false    = Android refused (no start from the background on Android 12+);
             W6-C asks again on the next resume
```

- Text: `"Watching 1 computer"` / `"Watching N computers"` (Tauri `monitor.rs`).
- A missing channel or method (`MissingPluginException`), or a `PlatformException`, returns
  false.
- W6-C does not use `serviceRunning`. Its first call after start is always sent, so it also
  stops a service left over from an earlier engine.
- D-7 needs the Dart engine to outlive the activity. W6-B already does this (`PdEngine.kt`,
  `shouldDestroyEngineWithHost`). W6-C treats `AppLifecycleState.detached` as background.

**W6-C → everyone (Dart, `lib/features/background/background_providers.dart`).**

| Provider | Type | Meaning |
|---|---|---|
| `backgroundPolicyProvider` | `BackgroundPolicy?` | Started once in main.dart. `null` when not wired (`computerStoreSeamProvider` is null: goldens, gallery). |
| `backgroundPlanProvider` | `BackgroundPlan` | `keep` (ids), `count`, `service`, `text`, `kept(id)` |
| `watchingCountProvider` | `int` | N in "Watching N computers" |
| `keptInBackgroundProvider(id)` | `bool` | This computer stays connected in the background |
| `liveConnectedCountsProvider` | `(int, int)` | (connected now, paired): "2 of 3 connected" |
| `backgroundSupportedProvider` | `bool` | Android only (iOS false, per D-15) |
| `backgroundServiceProvider` | `BackgroundService` | Channel implementation; tests override it with a fake |

Policy rules (`planBackground`):
- A computer is kept when all of these hold:
  - the platform is supported;
  - `settings.keepConnected` (W5-B `SettingsPrefs.keepConnected`) is on;
  - `SavedComputer.keepConnected` is on;
  - the link is not removed (401).
- In the background: kept links stay open and keep pinging (`LinkHub.paused(keep:)`). Every
  other link stops pinging and closes after 30 s (`PdLink.backgroundGrace`).
- On resume: `LinkHub.resumed()` checks and reopens every link. A service start that was
  refused is asked again.
- The service runs whenever at least one computer is kept, also while the app is in front.
  Android 12+ refuses to start a foreground service from the background, so it has to be
  started in front (Tauri parity: `reconcile`).
- The plan is applied again when any of these change:
  - the store (P7 ⋮ / T5 switch, forget);
  - the global switch;
  - a link is removed or comes back online;
  - the app lifecycle.
- A change made while in the background takes effect at once: a newly kept link reopens, and
  a link that is no longer kept closes after 30 s.

## 1. Files

New, owned:
- `lib/features/background/background_policy.dart`: `BackgroundPlan`, `planBackground(...)`,
  `BackgroundPolicy`.
  - Plain Dart.
  - Methods: `appPaused()`, `appResumed()`, `dispose()`.
  - Getters: `plan`, `plans` (stream), `background`, `serviceRunning`.
- `lib/features/background/background_service.dart`: `BackgroundService`,
  `ChannelBackgroundService` (`pd/alerts`), `NoBackgroundService`, `watchingText`,
  `backgroundServiceChannel`.
- `lib/features/background/background_providers.dart`: the providers above, and the
  `AppLifecycleListener` (`paused` and `detached` = background, `resumed` = front).

Replacement for an owned existing file (applied by the integrator):
- `test_wip/W6-C/next/lib/data/link/link.dart` is the new `lib/data/link/link.dart`. The diff is
  in `test_wip/W6-C/next/link.dart.diff` (3 hunks):
  - **Fix:** a socket that finishes opening after the 30 s grace period has run out (the connect
    was still in flight when the app left) is closed at once. Before, it stayed open and silent
    for the whole background time.
  - **New:** `LinkHub.background` and `LinkHub.kept` getters.
  - The policy does not need this file to work; it fixes the "the rest close after 30 s" edge
    case.

Tests and tooling:
- `test_wip/W6-C/support.dart`: fake clock, fake socket opener (auto-pong, hold, 401, dead),
  fake service.
- `test_wip/W6-C/background_policy_test.dart` (29 tests).
- `test_wip/W6-C/background_providers_test.dart` (8 tests).
- `test_wip/W6-C/after_switch/link_background_after_switch.dart` (4 tests). It needs the new
  `link.dart`, so it is not named `_test.dart`.
- `test_wip/W6-C/tool/apply_integration.py`: steps 1–6 below.
  - It stops if any target text changed.
  - `link.dart` is copied only if its SHA-256 still matches the version W6-C was written
    against; otherwise apply the diff by hand.
  - It is safe to re-run.

## 2. Tests and results

- In place (`flutter test test_wip/W6-C`): **37/37 passed**.
- `planBackground` covers:
  - own switch;
  - global switch off;
  - iOS;
  - removed computer;
  - nothing to keep;
  - equality;
  - the text.
- `BackgroundPolicy`, against a real `LinkHub` and `PdLink` with a fake clock:
  - service starts in front, and a leftover service is stopped at start;
  - in the background, kept links stay on their first socket for 10 min with pings; the others
    are still open at 29 s and closed at 31 s, and are not reopened;
  - a kept link that drops reconnects;
  - global switch off, and back on, while in the background;
  - a computer's switch turned off in the background: the count drops and the link closes
    after 30 s;
  - the plans stream;
  - resume reopens closed links;
  - an older `hub.paused()` listener does not override the plan (microtask re-apply);
  - a removed computer stops counting;
  - a refused start is retried on resume, with no extra calls afterwards;
  - service calls are serialized and the last plan wins;
  - iOS;
  - start while already in the background;
  - a link created in the background follows the plan;
  - dispose stops the service.
- `ChannelBackgroundService`: arguments, missing channel, `PlatformException`, a null answer,
  and the `pd/alerts` default.
- Providers:
  - inert when not wired;
  - `isBackgroundState`;
  - plan, count and kept flags;
  - live count 3/3 → 2/3 after 31 s in the background → 3/3 on resume, driven by real
    lifecycle events through the binding;
  - turning a computer off in the background;
  - the global switch;
  - `detached` counts as background;
  - container dispose stops the service.
- On a full copy with steps 1–6 applied (`../wip-check-W6-C`, deleted afterwards):
  - `flutter analyze`: no issues. This was also run with `lib/features/settings/**` analysed.
  - `flutter test`: **all passed** (867, 10 skipped).
  - `test/features/background` + `test/data/link_background_test.dart` +
    `test/data/link_test.dart`: 72/72.
- Not run: anything live on an emulator (no emulators in parallel mode). NOTIF-4 live
  acceptance is the integrator's job (section 4).

## 3. Exact integration steps

Run `python3 test_wip/W6-C/tool/apply_integration.py` (steps 1–6), or apply by hand:

1. **`lib/data/link/link.dart`**: replace it with `test_wip/W6-C/next/lib/data/link/link.dart`
   (diff: `test_wip/W6-C/next/link.dart.diff`).
2. **`lib/data/providers.dart`**: the policy now owns the lifecycle.
   - `linkHubProvider` becomes:
     ```dart
     final linkHubProvider = Provider<LinkHub>((ref) {
       final hub = LinkHub();
       ref.onDispose(hub.dispose);
       return hub;
     });
     ```
     Also update its doc comment.
   - Remove `import 'package:flutter/widgets.dart';`.
   - If this step is skipped, things still work: the policy re-applies in a microtask after
     every lifecycle listener, so it wins. Kept links would just be paused and resumed for a
     moment.
3. **`lib/main.dart`**:
   - Add `import 'features/background/background_providers.dart' show backgroundPolicyProvider;`.
   - After `container.read(computerLinkFeederProvider);` add
     `container.read(backgroundPolicyProvider);`.
4. **`lib/features/settings/data/settings_providers.dart`** (the one-line switch W5-B offered):
   - `final connectedCountsProvider = Provider<(int, int)>((ref) => ref.watch(liveConnectedCountsProvider));`
   - Add `import '../../background/background_providers.dart' show liveConnectedCountsProvider;`.
5. **`analysis_options.yaml`**: remove `- lib/features/background/**` from `exclude`.
6. **Tests**:
   - Copy `test_wip/W6-C/{support,background_policy_test,background_providers_test}.dart` to
     `test/features/background/`.
   - Copy `test_wip/W6-C/after_switch/link_background_after_switch.dart` to
     `test/data/link_background_test.dart`, with the import changed to
     `../features/background/support.dart`.
7. **Native (W6-B, not done by the script):** W6-B's `PdAlertsChannel` (`pd/alerts`) must be
   registered on the process engine. Its `service` method is all W6-C needs.
   - Manifest (integrator pre-step): `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_SPECIAL_USE`, and
     the service with `PROPERTY_SPECIAL_USE_FGS_SUBTYPE`.
   - No new Dart packages. No routes.
8. Optional UI: P7 ⋮ / T5 could show `keptInBackgroundProvider(id)`. It is not drawn in the
   design, so it is not wired.

## 4. Live acceptance (integrator, phone emulator, NOTIF-4 / SET-2)

- Keep connected on, two computers (L2), one with its own switch off in P7.
  - Within 30 s of backgrounding, only that one's socket closes (companion log).
  - The other stays open for 10 min, including after `adb shell dumpsys deviceidle force-idle`.
  - The "Watching 1 computer" notification shows.
- Turn the global switch off: the service notification goes away. After backgrounding, both
  sockets close after 30 s.
- P9 "N of M connected" matches the live links.

## 5. Notes / requests

- The policy reads W5-B's `SettingsPrefs.keepConnected` (`settings.keepConnected`) and W1-B's
  `SavedComputer.keepConnected`. Neither file is changed.
- Backoff in the background stays 1→10 s, as in the foreground (Tauri used 2→30 s). Tuning is
  performance work (phase 5, out of scope).
- iOS (D-15): nothing is kept and no service runs. Links close after the grace period, or when
  iOS suspends the app, and reopen on resume.

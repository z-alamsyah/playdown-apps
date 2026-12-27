# W6-A: alerts and in-app banners (NOTIF-1, NOTIF-2)

Status: complete (parallel-coding mode).
- The Dart code is in new files under `lib/features/alerts/{data,ui}/**` and the barrel
  `lib/features/alerts/alerts.dart`. The analyzer skips this folder for now.
- `lib/features/alerts/platform/**` belongs to W6-B, which put it in this folder. I did not
  touch it.
- The tests are in `test_wip/W6-A/**`.
- No existing file was edited. No package was added. No native code was written: this row has
  none (the Android side is W6-B's).
- Nothing is committed.

Result:
- `flutter test test_wip/W6-A`: 76 of 76 pass.
- Integration check: I ran the codemod (section 6) on a throwaway copy, then deleted the copy.
  - `flutter analyze`: no issues.
  - `flutter test` (the whole suite plus my tests moved into `test/features/alerts/`):
    903 pass, 10 skipped, 0 fail.
  - The P1b and T3e drop-ins match `P1b.png` and `T3e.png` pixel for pixel. No golden was
    updated.

## 0. Contracts (read these first)

### 0.1 For W6-B (system notifications)

- **Poster:** background alerts are posted through `AlertPoster`
  (`lib/features/alerts/data/poster.dart`):
  - `post(AlertPost)` → channel `pd/alerts` `postAlert` with `AlertPost.toArgs()`:
    `{key, kind: "needsYou"|"finished", title, text, publicTitle, publicText, lockVisible,
    computer, ws, session, root, req}`. Same key = replace.
  - `cancel(key)` → `cancelAlert {key}`.
  - Default implementation: `ChannelAlertPoster()` on `pd/alerts`. W6-B's `AlertsPlatform`
    implements the same interface; prefer it (step 6.4).
  - A missing channel (iOS, tests) is ignored.
- **`key`** = `"{computer}/{session}"` (`alertKeyOf`).
- **`req`** is non-empty only in this case: a "needs you" alert for a simple tool request
  (not a question or a plan) on a full-access computer (D-12).
- **Notification text** (TR/monitor.rs `compose`):
  - Title: `Needs you — <project> · <computer>`, or `Finished — …`. With no project, the
    computer name alone.
  - Text:
    - a simple request: `"<tool>: <cmd|detail|verb>"`, cut at 120 characters;
    - a question or a plan: the card preview (`Asks: "…"`, `Ready to code? Claude's plan`).
      This replaces the session name that Tauri showed;
    - otherwise: the session name.
  - Lock screen: `Playdown` with `A session needs you` / `A session finished`. `lockVisible`
    is Settings ▸ Details on the lock screen.
- **Withdraw:** when a session leaves `blocked` or is gone, the alert center calls
  `cancel(key)`. This also happens across a reconnect: the first list after it withdraws what
  was answered meanwhile. It also happens when a computer is forgotten, and when the user opens
  that session in the app.
- **Allow / Deny:** use `AlertCenter.answer({computer, session, req, act: 'allow'|'deny'}) →
  bool`.
  - It sends `ui_allow` / `ui_deny {id, req}` on that computer's link and cancels the
    notification.
  - It also closes the matching banner.
  - It returns false when the link is not up or `act` is unknown.
  - This is the function for W6-B's optional `alertAnswerSendProvider` override (W6-B
    step 8).
- **Open from a notification:** `alertLocation({computer, session, root, tablet}) → String`
  (`data/compose.dart`):
  - phone: `/session/:cid/:sid`;
  - tablet: `/t/folder/:cid/:root?session=:sid`, or the phone route when the root is empty
    (the router maps it with `sessionRoot`).
  - W6-B's `AlertOpenTarget` already uses it.

### 0.2 For W6-C (background) and the integrator

- The alert center runs in the main Dart engine (D-7). It sees whatever links are up:
  - With W6-C keeping links open in the background, alerts become system notifications.
  - Links that close and reopen start a new baseline, so there is no alert for what happened
    while they were closed (Tauri parity).
  - Until W6-C lands, `linkHubProvider` pauses every link in the background, so only in-app
    banners show.
- Foreground vs background: `alertForegroundProvider` (`AppLifecycleListener`).
  - resumed / inactive = banners;
  - hidden / paused / detached = posts.

### 0.3 What W6-A reads from other units

- W5-B `SettingsPrefs`:
  - `settings.notifyNeedsYou` / `settings.notifyFinished`: the toggles, applied to banners and
    posts alike;
  - `settings.lockScreenDetails`.
- W5-B `MutedProjects`: muted projects as (computer, root), compared with `sameRoot`.
- W2-A `SessionsLocal.mutes` (P5 Mute):
  - `r:<rowId>` is checked synchronously;
  - `s:<meta.sid>` for chats: the sid is looked up from the phone's chat copy
    (`ChatStore.findChat`). This lookup only runs when some `s:` mute exists.
- W2-A `PendingPeeker` reads a chat's request when the row has no `pv` (attach, read, detach,
  3 s).
- W2-A `sessionsSnapshotProvider` gives the saved computers and their display names.
  `sessionLinkOfProvider` gives the links.

## 1. What it delivers

- **NOTIF-1: the alert decision.** `AlertTracker` (`data/tracker.dart`) is a line-by-line
  port of TR/alerts.rs, one per computer:
  - the first `sessions` list after each connect is a baseline;
  - any → `blocked` = Needs you; only `working` → `done` = Finished;
  - 30 s cooldown per session;
  - toggles applied;
  - muted projects skipped (an empty root is never muted).

  Flutter additions:
  - per-session mutes;
  - mutes keyed by computer + root;
  - an alert is withdrawn when its session leaves `blocked` or is gone, also across a
    reconnect;
  - the display name is the lists' one (custom || title || label || id);
  - `reset()` on link down, on a new `hello`, and when Playdown quits (S-C4
    `playdown up:false`).
- **Runtime: `AlertCenter`** (`data/alert_center.dart`). It watches every saved computer's
  link (`sessions`, `workspaces`, `hello`, `playdown`, and status changes). It takes the link's
  current lists as the baseline when it starts watching a link that is already up.
  - **Foreground:** an in-app banner. Never for the session on screen.
    - Needs you stays until answered, opened or closed.
    - Finished closes after 4 s.
    - Banners are listed newest first. A new alert for the same session replaces its banner.
      At most 20 are kept.
    - The preview comes from `pv`, or is filled in later by a peek.
  - **Background:** `composePost`, then `AlertPoster.post`.
    - A chat with no `pv` is peeked first, for at most 3 s (TR/monitor.rs ASK_WAIT).
    - If the session is answered during the peek, nothing is posted.
    - View-only computers get the text but no buttons.
  - Actions: `dismiss(key)` (✕ / swipe), `open(key, tablet:) → location` (tap; closes the
    banner and cancels any notification), `answer(...)`.
  - On-screen inputs:
    - `setLocation(location)` (router);
    - `reportOnScreen(owner, sessions)` / `clearOnScreen(owner)` (panes);
    - `setForeground(bool)`.
  - A session that comes on screen loses its banner, and its notification is cancelled.
- **NOTIF-2: phone banners (P1b)** (`ui/phone_banners.dart`). `PhoneBannerStack`:
  - left / right 8, 6 px under the status bar;
  - no buttons: tap = open;
  - ✕ or **swipe up** = close;
  - the newest is the banner, the rest collapse into a pill ("+N more · <next title>") 106 px
    lower; tapping the pill lists them all;
  - Finished banners show the green line counting down.

  `LivePhoneBanners` feeds it from `inAppAlertsProvider`.
- **NOTIF-2: tablet toasts (T3e)** (`ui/tablet_toasts.dart`). `TabletToastStack` uses the
  existing `WsToast` look:
  - right 12, top 38, newest on top, 6 px apart;
  - **at most 3** (the rest wait and come in when one closes);
  - ✕ or **swipe right** = close;
  - tap = folder with the session tab active;
  - Finished: green timer line, closes after 4 s.

  `LiveTabletToasts` feeds it.
- **`AlertsOverlay`** (`ui/alerts_overlay.dart`) puts banners or toasts over every screen,
  chosen by the layout class.
  - With `router:` it feeds the router location to the center (no banner for the session on
    screen).
  - It opens taps on that router: push on the phone, go on the tablet.
  - Touches outside a banner reach the screen.
  - In mock mode it draws nothing.
- **`OnScreenSessionsReporter`** (`ui/on_screen_session.dart`) lets a pane say which sessions
  it shows. The tablet's active tab after a tab switch does not change the location, so the
  workspace needs this (request R1).
- **Home badge:** `alertsHomeBadgeProvider` is the needs-you count across computers live, and
  `Mock.needsYouBadge` in mock mode. It rises as Needs you alerts arrive. The shells already
  show the same count live (`TabletShell` auto badge = `needsYouCountProvider`; phone
  `phoneNeedsYouCountProvider`), so no switch is needed.
- **Drop-ins for the existing files this row owns:**
  - `ui/p1b_screen.dart`: `P1bScreen` and `PhoneInAppBanners`, same names and constructors,
    now drawn with `PhoneBannerStack`, plus swipe up.
  - `ui/t3e_screen.dart`: `T3eScreen`, same constructor. Its toasts are drawn with
    `TabletToastStack` over the T3 workspace, plus swipe right.
  - Both match the existing goldens exactly and pass the existing interaction tests (copied
    into `golden_dropin_test.dart`).
  - `lib/screens/tablet_b/widgets/toast.dart` (`WsToast`) and `lib/ui/chrome/notifications.dart`
    (`PdBanner`, `PdMorePill`, `PdToastStack`): **no change needed**. They are reused as they
    are.

## 2. Files

`lib/features/alerts/`
- `alerts.dart`: barrel. It does not export the P1b / T3e drop-ins, because their class names
  are the screens' own.
- `data/alert_models.dart`:
  - `AlertKind {needsYou, finished}`, `Alert`, `alertKeyOf`, `AlertBatch {alerts, withdrawn}`;
  - `AlertPrefs {needsYou, finished, projectMuted(root), sessionMuted(rowId)}`;
  - `AlertComputer {id, name}`;
  - `InAppAlert`: `title`, `where`, `preview`, `expiresAt`, `remainingAt`, `toNotification`;
  - `AlertPost`: `toArgs`.
- `data/tracker.dart`: `AlertTracker(computer:, cooldown:)`.
  - `workspaces(ev)`, `sessions(ev, now, prefs) → AlertBatch`;
  - `reset()`, `clear()`, `dropAlerted(id)`;
  - `alerted`, `baselined`, `statusOf`, `folderOf`.
- `data/compose.dart`: `composePost(...)`, `simpleRequest`, `bannerPreviewOf`,
  `alertLocation`, `kPostDetailMax = 120`.
- `data/alert_texts.dart`: `AlertTexts` (notification and pill texts).
- `data/on_screen.dart`: `sessionAtLocation(location)`, `OnScreenSessions`.
- `data/poster.dart`: `AlertPoster`, `NoopAlertPoster`, `ChannelAlertPoster`,
  `alertsChannel = 'pd/alerts'`.
- `data/alert_center.dart`: `AlertCenter`, `AlertPeek`, `AlertSessionMuted`.
- `data/alerts_providers.dart`:
  - `alertsLiveProvider`, `alertPosterProvider`;
  - `alertForegroundProvider` (`AlertForeground`, `FixedForeground` for tests);
  - `alertCenterProvider`, `inAppAlertsProvider` (`InAppAlerts`);
  - `alertsHomeBadgeProvider`.
- `ui/phone_banners.dart`: `PhoneBannerItem`, `PhoneBannerStack`, `LivePhoneBanners`,
  `phoneItemOf`.
- `ui/tablet_toasts.dart`: `TabletToastLayout`, `TabletToastItem`, `TabletToastStack`,
  `PositionedTabletToasts`, `LiveTabletToasts`, `tabletItemOf`.
- `ui/countdown.dart`: `AlertCountdown`, `AlertCountdownBuilder` (the green line).
- `ui/alerts_overlay.dart`: `AlertsOverlay({child, router, onOpen, tablet})`.
- `ui/on_screen_session.dart`: `OnScreenSessionsReporter({sessions, child})`.
- `ui/p1b_screen.dart`: `P1bScreen`, `PhoneInAppBanners` (drop-in).
- `ui/t3e_screen.dart`: `T3eScreen` (drop-in).

`test_wip/W6-A/`
- Test files: `flutter_test_config.dart`, `fakes.dart`, `tracker_test.dart`,
  `compose_test.dart`, `center_test.dart`, `overlay_test.dart`, `providers_test.dart`,
  `golden_dropin_test.dart`.
- `tool/apply_integration.py`: the codemod for steps 6.1 to 6.6.

## 3. Channel methods, manifest, packages

- **Channel:** `pd/alerts` `postAlert` and `cancelAlert` (arguments in 0.1). The Kotlin side,
  the manifest entries and the receivers are W6-B's. W6-A adds none.
- **Packages:** none.
- **Routes:** none new. Taps use `Routes.sessionOf` and `Routes.tFolderOf`.

## 4. Tests (`flutter test test_wip/W6-A`: 76 pass)

- **`tracker_test` (18):**
  - the 7 TR/alerts.rs tests, ported one to one: `first_snapshot_is_baseline`,
    `working_to_blocked_and_done_alert`, `idle_to_done_is_not_finished_work`,
    `new_session_that_starts_blocked_alerts`, `cooldown_stops_flapping`,
    `prefs_and_mutes_apply`, `project_name_comes_from_workspaces`;
  - plus: the Finished toggle; session mutes; empty root never muted; ws default / display
    name / chat kind; withdraw on unblock, on gone, and across a reconnect; reset = new
    baseline; dropped alerts not withdrawn; muted = never alerted; malformed rows.
- **`compose_test` (13):**
  - the 5 TR/monitor.rs compose tests (private lock screen, text and buttons only for full
    access, questions / plans have no buttons, long commands cut, finished says the name);
  - plus: no project; question / plan text; detail fallbacks; `toArgs` field by field;
    phone / tablet tap locations; location parsing; on-screen union and background; banner
    model texts and timer.
- **`center_test` (20):**
  - baseline; newest first; Finished closes at 4 s while Needs you stays; withdraw cancels by
    key;
  - background post with `pv` text and buttons; view-only gets no buttons; peek first; a slow
    peek posts after 3 s with no buttons; answered during the peek = no post; foreground peek
    fills the preview later;
  - no banner on screen (location and pane report); dismiss / open; tablet location;
    `answer` ops; reconnect baseline plus withdraw; Playdown quit; watched late; forgotten
    computer; async sid mute; toggles and project mutes; foreground ↔ background; the 20 cap.
- **`overlay_test` (10):**
  - phone: "Terminal 1 needs you" / "B · main", tap → `/session/c1/t1`; touches pass through;
    ✕ / swipe up / Allow elsewhere; the "+1 more" pill; the Finished line counts down and the
    banner closes at 4 s; no banner for the routed P4, and a tap pushes P4 on a real
    GoRouter;
  - tablet: 4 alerts → 3 toasts at right 12 / top 38, and the waiting one comes in when one
    closes; tap → folder location; swipe right; Finished toast countdown;
  - mock mode draws nothing.
- **`providers_test` (7):** live wiring from the snapshot; the Needs you and Finished toggles;
  muted project with a trailing slash plus a session mute; a session mute alone; background
  post with lock-screen details through the overridden poster; Home badge in mock and live.
- **`golden_dropin_test` (8):**
  - `P1bScreen` = `P1b.png`; `T3eScreen` = `T3e.png`;
  - nav_test's P1b ✕ / pill test; P1b swipe up;
  - workspace_test's toast ✕, 4 s and tap → folder tests; T3e swipe right.

Live acceptance (NOTIF-1 `status t2 done`, NOTIF-2 on emulators) is the integrator's post-step.
No emulators were used here.

## 5. Behaviour notes and decisions

- Banners only in the foreground, posts only in the background (Tauri drops system alerts
  while visible; W6-B's Kotlin also refuses to post while the activity is resumed).
  - An alert in the background shows no banner later.
  - A banner already up stays when the app goes to the background. Finished banners still
    expire.
- Phone Finished banners show the green timer line too. The mockup's P1b fixture has
  `timerProgress: 1`, and the tablet draws the line.
- A tapped banner is closed and its session's notification is cancelled. A banner closed by
  hand is no longer withdrawn by the tracker (nothing is left to take back).
- Peeks use a fresh `since` per alert, so `PendingPeeker` never returns the answer it kept
  for an earlier request of the same session.
- The overlay is above the Navigator. It wraps itself in a transparent `Material`, which does
  not absorb hits.

## 6. Exact integration steps

`python3 -I test_wip/W6-A/tool/apply_integration.py <repo root>` does steps 1 to 6
(idempotent). I tested it on a copy: analyze is clean and all tests are green.

1. **`analysis_options.yaml`:** remove `    - lib/features/alerts/**` from `analyzer: exclude:`.
   W6-B asks for the same.
   - `lib/features/alerts` imports W5-B's `lib/features/settings/data/{settings_prefs,
     muted_projects}.dart`. Those files exist today.
   - W6-B's `platform/` imports W6-C's `lib/features/background/`.
2. **`lib/screens/phone_a/p1b.dart`:** replace the whole file with:
   ```dart
   export '../../features/alerts/ui/p1b_screen.dart' show P1bScreen, PhoneInAppBanners;
   ```
   The registry, router, `p1b_test`, `nav_test` and gallery stay as they are.
3. **`lib/screens/tablet_b/t3e.dart`:** replace the whole file with:
   ```dart
   export '../../features/alerts/ui/t3e_screen.dart' show T3eScreen;
   ```
   `t3e_test` and `workspace_test` stay as they are.
4. **`lib/app/app.dart`:** add
   `import '../features/alerts/ui/alerts_overlay.dart' show AlertsOverlay;`.
   - In the `MaterialApp.router` builder, change `child: child ?? const SizedBox.shrink()` to:
     ```dart
     child: AlertsOverlay(router: _router, child: child ?? const SizedBox.shrink()),
     ```
     This keeps it inside `RemovedComputerListener`.
   - The same anchor exists after W5-B's `PdThemeHost` change, so the order of waves 5 and 6
     does not matter.
   - W6-B step 10 (the open consumer in `initState`) goes alongside it.
5. **`lib/main.dart`:** add
   `import 'features/alerts/data/alerts_providers.dart' show alertCenterProvider;`. After
   `container.read(sessionsIndexProvider);` add:
   ```dart
   container.read(alertCenterProvider);
   ```
   Then W6-B's `container.read(alertsPlatformWiringProvider);` follows.
6. **Tests:** copy `test_wip/W6-A/*.dart` (except `flutter_test_config.dart`; the root
   `test/flutter_test_config.dart` loads the fonts) to `test/features/alerts/`. Rewrite
   `'../../test/'` as `'../../'`. W6-B's tests go to `test/features/alerts/platform/`. Leave
   `tool/` out of `test/`.
7. **Poster (manual, with W6-B):** in the `main.dart` overrides, add W6-B's step 6:
   ```dart
   alertPosterProvider.overrideWith((ref) =>
       ref.watch(alertsLiveProvider) ? ref.watch(alertsPlatformProvider) : const NoopAlertPoster()),
   ```
   Without it, the default `ChannelAlertPoster()` already posts on the same `pd/alerts`
   channel with the same arguments.
8. **Allow / Deny (manual, optional, W6-B step 8):**
   ```dart
   alertAnswerSendProvider.overrideWith((ref) => (r) => ref.read(alertCenterProvider)
       .answer(computer: r.computer, session: r.session, req: r.req, act: r.act)),
   ```
   This also closes the matching in-app banner.

## 7. Requests to other owners

- **R1 (integrator, `lib/screens/tablet_b/workspace.dart`):** wrap each visible session pane
  (the active tab of the left panel and, when split, the right one) in:
  ```dart
  OnScreenSessionsReporter(sessions: {SessionKey(cid, sid)}, child: …)
  ```
  Then a tab switch inside T3 also suppresses that session's toast. Without it, only the
  `?session=` the folder was opened with counts (the location).
- **R2 (integrator, optional cleanup):** `WorkspaceSetup.toasts` / `liveToasts` and `_Toast`
  in `workspace.dart` are no longer used once step 3 lands (T3e draws its own toasts). They can
  be removed. Leaving them is harmless.
- **R3 (W6-C):** none required. The center follows whatever links W6-C keeps open.

No commits or pushes. The user's real Playdown, `~/.playdown` and `~/.local/bin/playdown-remote`
were not touched. The throwaway copy `/Volumes/Projects/PLAYDOWN/wip-check-W6-A` was deleted.

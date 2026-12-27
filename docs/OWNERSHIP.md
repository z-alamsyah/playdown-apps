# Ownership, golden workflow and reference map

Several agents work in this repo at the same time. **Edit only the files you own.**
If you need a change in a file you do not own (a token, a fixture string, a model field,
a shell API), do not edit it: put the request in your report.

## Who owns what

| Owner | Files |
|---|---|
| Foundation (done; frozen during parallel phases) | `pubspec.yaml`, `android/`, `ios/`, `lib/main.dart`, `lib/app/app.dart`, `lib/app/router.dart`, `lib/app/theme/**`, `lib/app/icons.dart`, `lib/app/shell/adaptive.dart`, `lib/data/**`, `lib/screens/registry.dart`, `lib/screens/placeholder.dart`, `lib/screens/gallery.dart`, `test/flutter_test_config.dart`, `test/support/**`, `test/fonts/**`, `test/frame_test.dart`, `test/app_test.dart`, `tool/**`, `docs/OWNERSHIP.md` |
| Chat components agent | `lib/ui/chat/**`, `test/ui/chat/**`, goldens `test/goldens/chat_*.png` |
| Chrome components agent | `lib/ui/chrome/**`, internals of `lib/app/shell/phone_shell.dart` and `lib/app/shell/tablet_shell.dart` (constructors frozen), `test/ui/chrome/**`, goldens `test/goldens/chrome_*.png` |
| Phone A builder/auditor | `lib/screens/phone_a/**`, `test/screens/phone_a/**`, goldens P0 P1 P1b P2 P3 P3b P3c |
| Phone B builder/auditor | `lib/screens/phone_b/**`, `test/screens/phone_b/**`, goldens P4 P4a P4b P4c P4d P4e P5 P5b |
| Phone C builder/auditor | `lib/screens/phone_c/**`, `test/screens/phone_c/**`, goldens P6 P7 P7b P7c P8 P9 |
| Tablet A builder/auditor | `lib/screens/tablet_a/**`, `test/screens/tablet_a/**`, goldens T0 T1 T2 T5 T6 T6b |
| Tablet B builder/auditor | `lib/screens/tablet_b/**`, `test/screens/tablet_b/**`, goldens T3 T3b T3c T3d T3e T4 |
| Verify agent | `docs/STATUS.md` |
| Wave 4 features (live wiring done; fixes go through the FIX lane) | `lib/features/files/**`, `lib/features/editor/**`, `lib/features/search/**`, `lib/app/files_routes.dart` (integrator), matching `test/features/**` |
| Wave 5 features (accepted on device 2026-12-25; fixes go through the FIX lane) | W5-A meters `lib/features/meters/**`; W5-B settings + theme `lib/features/settings/**` (palettes in `lib/features/settings/theme/**`, tokens in `lib/app/theme/tokens.dart`); terminal fix W5A-1 `lib/features/terminal/ui/live_terminal.dart` + `terminal_cursor.dart`; matching `test/features/{meters,settings,terminal}/**`, `test/ui/chat/chat_status_theme_test.dart` |
| Wave 7 release (wired 2026-12-25, merged into MAIN, accepted on device 2026-12-25 with build 1000033; verified (adversarial) with build 1000034 including the REL-1 live migration Tauri 1.0.0 → Flutter release on phone and tablet; W7V-1 low (W7-A: delete Tauri WebView leftovers) fixed and re-tested live on phone and tablet with build 1000035 (final re-test 2026-12-25); nothing open) | W7-A migration `lib/features/migration/**`, `android/app/src/main/kotlin/com/zico/playdown/mobile/migration/**`, `test/features/migration/**`; W7-B iOS `ios/**` except `ios/Runner/Info.plist` (integrator), `test/ios/**`; release signing in `android/app/build.gradle.kts` (integrator) |
| Browser BROWSER-1 (built in the lane `lanes/browser/{base,wip}`, merged into MAIN 2026-12-25 by the merger; device check done 2026-12-25, see STATUS.md "Browser device check"; fixes go through the FIX lane) | `lib/features/browser/**`, `test/features/browser/**`, `android/app/src/main/kotlin/com/zico/playdown/mobile/PdBrowserChannel.kt`; integrator-owned hooks: `pd/browser` registration in `PdEngine.kt`, `handleBrowser` in `ios/Runner/AppDelegate.swift`, `NSAppTransportSecurity` in `ios/Runner/Info.plist`, `androidx.webkit` in `android/app/build.gradle.kts`, `webview_flutter*` in `pubspec.yaml`, the `/browser/:cid` routes in `lib/app/router.dart`, `tunnelUriFor` in `lib/data/link/link.dart`, the entry buttons in `lib/screens/phone_c/widgets/computer_detail.dart` and `lib/screens/tablet_a/t5.dart`, `obscure` on `ComputerTextField` in `lib/features/computers/ui/dialogs.dart` |

Screen rules:

- Keep each stub's class name and constructor parameters (`lib/app/router.dart` and
  `lib/screens/registry.dart` build them). Add private widgets/files inside your own folder.
- States that are not routes (sheets, menus, overlays) render the whole mockup picture in
  their screen class (background + scrim + sheet), so the golden is complete. Put the
  reusable part (e.g. the sheet body) in the same file so the route screen can open it.
- Read data from `lib/data/mock/providers.dart` or `Mock.*` in `lib/data/mock/fixtures.dart`.
  Do not retype mockup strings that already exist there.
- Phone screens draw from the top of the screen; respect `MediaQuery.paddingOf(context)`
  (top 30 = status bar, bottom 18 = gesture bar in goldens; the real system insets on a
  device). Tablet screens build inside `TabletShell(...)`; P1/P6 inside `PhoneShell(...)`.
- No new packages. Allowed: go_router, flutter_riverpod, markdown (parser only).

## Golden + compare workflow

1. Write/refresh your golden (only your own tests, so parallel agents do not clash):

   ```sh
   cd /Volumes/Projects/PLAYDOWN/playdown-mobile
   /opt/homebrew/bin/flutter test --update-goldens test/screens/phone_a/        # whole group
   /opt/homebrew/bin/flutter test --update-goldens test/screens/phone_a/p1_test.dart  # one screen
   ```

   The test calls `goldenScreen(tester, 'P1', const P1Screen())` (`test/support/golden.dart`).
   It renders at DPR 1 inside the mockup device frame and writes `test/goldens/P1.png`.
   Frame type, clock text and status-bar dimming come from `lib/screens/registry.dart`.
   If flutter reports a startup lock, wait and retry.

2. Compare with the reference:

   ```sh
   python3 tool/compare.py test/goldens/P1.png design/reference/01-P1.png
   # → build/compare/P1-side.png (golden | reference | diff heatmap with numbered boxes)
   # → similarity full / screen / app (%) and the largest differing regions (x,y,w,h)
   tool/compare_all.sh            # table for every id
   tool/compare_all.sh P1 P2 P3   # only these
   ```

   Options: `--tol N` (per-channel tolerance, default 16), `--top N`, `--no-align`,
   `--summary`, `--json`. Look at the side-by-side PNG, fix the biggest boxes first.

3. `flutter analyze` must stay at 0 issues; `flutter test` must pass.

What the scores mean:

- `full` whole image, `screen` inside the bezel, `app` = screen minus status bar and gesture
  bar. Use `app` as the main number.
- The references come from Chrome on macOS: UI text is rendered with San Francisco
  (`system-ui`) and code with SF Mono (`ui-monospace`). Goldens use Roboto / Roboto Mono
  (the Android fonts, from `test/fonts`), so glyph shapes and text widths differ by a few
  pixels (e.g. "Sessions" at 22px is 84px wide in the reference, 87px in Roboto). Match
  positions, sizes, colours and boxes; do not fight glyph-level differences.
- Emoji (✅ 🔄 ⏳ in the chat table) are drawn with Apple Color Emoji, loaded from
  `/System/Library/Fonts` when the machine has it (macOS). flutter_test has no automatic
  font fallback, so `PdFonts.sansFallback` names the emoji font. Without it (Linux) emoji
  draw as boxes and those goldens differ. Symbols missing from Roboto (➜ ▾) still draw
  as boxes in tests.
- Shadows: `goldenScreen` draws BoxShadow blur (`realShadows: true`, flutter_test turns it
  off by default). Convert CSS blur with `PdShadowBlur` (sigma = blur / 2).
- Some references are 1px taller and/or have the bezel one row lower, and P0, P1, P1b and
  T1 have the bottom bezel cut off. Screen content is not shifted; compare.py prefers no
  shift and only aligns when a shift is clearly better.
- T0 is not a device screen: it is the 1180x363 legend panel (Bahasa captions in it are
  annotations, not UI). The golden renders without a frame at that size.

## Reference file for every screen id

| id | reference | frame | clock | status dimmed by scrim | group |
|---|---|---|---|---|---|
| P0 | `design/reference/00-P0.png` | phone | 14:00 | 0.55 | phone_a |
| P1 | `design/reference/01-P1.png` | phone | 14:02 | – | phone_a |
| P1b | `design/reference/02-P1b.png` | phone | 14:03 | – | phone_a |
| P2 | `design/reference/03-P2.png` | phone | 14:02 | 0.55 | phone_a |
| P3 | `design/reference/04-P3.png` | phone | 14:02 | 0.55 | phone_a |
| P3b | `design/reference/05-P3b.png` | phone | 14:02 | 0.55 | phone_a |
| P3c | `design/reference/06-P3c.png` | phone | 14:02 | – | phone_a |
| P4 | `design/reference/07-P4.png` | phone | 14:03 | – | phone_b |
| P4a | `design/reference/08-P4a.png` | phone | 14:03 | – | phone_b |
| P4b | `design/reference/09-P4b.png` | phone | 14:03 | 0.55 | phone_b |
| P4c | `design/reference/10-P4c.png` | phone | 14:03 | 0.55 | phone_b |
| P4d | `design/reference/11-P4d.png` | phone | 14:03 | 0.55 | phone_b |
| P4e | `design/reference/12-P4e.png` | phone | 14:03 | – | phone_b |
| P5 | `design/reference/13-P5.png` | phone | 14:03 | – | phone_b |
| P5b | `design/reference/14-P5b.png` | phone | 14:03 | – | phone_b |
| P6 | `design/reference/15-P6.png` | phone | 14:04 | – | phone_c |
| P7 | `design/reference/16-P7.png` | phone | 14:04 | – | phone_c |
| P7b | `design/reference/17-P7b.png` | phone | 14:04 | – | phone_c |
| P7c | `design/reference/18-P7c.png` | phone | 14:05 | 0.35 | phone_c |
| P8 | `design/reference/19-P8.png` | phone | 14:05 | – (scrim starts below the status bar) | phone_c |
| P9 | `design/reference/20-P9.png` | phone | 14:06 | – | phone_c |
| T0 | `design/reference/21-T0.png` | none, 1180x363 | – | – | tablet_a |
| T1 | `design/reference/22-T1.png` | tablet | 14:02 | – | tablet_a |
| T2 | `design/reference/23-T2.png` | tablet | 14:02 | 0.55 | tablet_a |
| T3 | `design/reference/24-T3.png` | tablet | 14:03 | – | tablet_b |
| T3b | `design/reference/25-T3b.png` | tablet | 14:04 | – | tablet_b |
| T3c | `design/reference/26-T3c.png` | tablet | 14:04 | – | tablet_b |
| T3d | `design/reference/27-T3d.png` | tablet | 14:05 | – | tablet_b |
| T3e | `design/reference/28-T3e.png` | tablet | 14:03 | – | tablet_b |
| T4 | `design/reference/29-T4.png` | tablet | 14:04 | – | tablet_b |
| T5 | `design/reference/30-T5.png` | tablet | 14:05 | – | tablet_a |
| T6 | `design/reference/31-T6.png` | tablet | 14:06 | – | tablet_a |
| T6b | `design/reference/32-T6b.png` | tablet | 14:06 | – | tablet_a |

## Routes (lib/app/router.dart)

Phone: `/welcome` P0 · `/` P1 · `/resume?folder=` P3c · `/session/:cid/:sid` P4 ·
`/session/:cid/:sid/meters` P5b · `/computers` P6 · `/computers/:cid` P7 (`?tab=meters` → P7b) ·
`/files/:fid?path=` P7c · `/files/:fid/edit?path=` P8 · `/settings` P9.
Tablet: `/t` T1 · `/t/folder/:cid/:root` T3 (`?session=` = that tab active) · `/t/computers` T5 ·
`/t/settings` T6 (`?section=terminal` → T6b).
Route identity (wave 2): build locations with `Routes.sessionOf(cid, sid)`,
`Routes.sessionMetersOf(cid, sid)` and `Routes.tFolderOf(cid, root, session:)` (each segment
URI-encoded; `root` is the folder's absolute path). The old one-id forms (`Routes.session`,
`Routes.sessionMeters`, `Routes.tFolder`) still work: a mock id redirects to the new form
(`legacyRedirect`), any other id is served without a computer. `buildRouter(sessionRoot:)`
lets the phone → tablet mapping find a live session's folder.
Preferences (wave 2): `lib/features/prefs/prefs_store.dart` (integrator) — `PrefsStore` typed
key/value on sqflite (`playdown_prefs.db`), keys declared by their feature
(`PrefKeys.flag/integer/number/text/optionalText/texts/json`, `PrefKey.custom`, names
`<feature>.<name>`), `prefsStoreProvider` (main.dart overrides it; tests get a fresh memory
store), `ref.watchPref(key)` in widgets and providers. Debug: `/gallery`, `/gallery/:id` (any screen id), `/dev`.
Pairing (wave 1): `/pair` (Add, `?c=&a=&n=` prefills from a link) · `/pair/scan` · `/pair/wait`,
tablet twins `/t/pair…`. Start: `/welcome` while no computer is saved (both layouts; P0 is
shown at phone width on a tablet), else `/`. Any location with `c` + `a` in the query (the
`playdown://pair` link, D-10) is redirected to `/pair` with that query.
shortestSide >= 600 uses the tablet routes; the redirect maps phone ↔ tablet locations.
Live wiring (integrator, wave 1): `lib/main.dart` opens the store and overrides the providers;
`lib/app/live.dart` feeds `LinkHub` from the saved computers and writes hello / online /
offline back to the store.
Files (wave 4, integrator: `lib/app/files_routes.dart`, `lib/app/router.dart`): live
`/files/:cid?root=&path=` P7c · `/files/:cid/edit?root=&path=[&line=]` P8 ·
`/files/:cid/search?root=[&mode=][&q=]` search page (no `root` = the mock P7c / P8). They are
opened with `push`. On a layout switch the redirect maps the top pushed page
(`topLocationOf` + `mapLayout` in `buildRouter`, W4-DEV-3), so P7c / P8 open the tablet folder
and the search page opens it with `?panel=search|find`. Own renames, moves and deletes reach the
editor's tabs and documents through `filesPathChangedProvider` → `editorFollowsPath`
(`liveFilesOverrides`, W4-DEV-1). Feature code: `lib/features/files/**` (data W4-A, browser
W4-B), `lib/features/editor/**` (W4-C), `lib/features/search/**` (W4-D). The tablet folder watches
live in `lib/screens/tablet_b/workspace.dart` (one watch per open folder of the computer,
up to 8, W4-DEV-7). Wave 4 fixer tests: `test/app/fixer_w4_layout_switch_test.dart`,
`test/features/editor/fixer_w4_test.dart`, `test/features/files/ui/fixer_w4_ops_test.dart`,
`test/screens/tablet_b/workspace_watch_live_test.dart`; round 2 and the final re-test:
`test/app/fixer_w4r2_layout_switch_test.dart`, `test/features/editor/fixer_w4r2_test.dart`,
`test/app/device_w4f_tab_order_test.dart`, `test/app/device_w4f_p7_session_row_test.dart`.
Meters + settings (wave 5): P7b tab `ComputerMetersTab`, P5b `P5bLiveScreen`, T4 `LiveMetersPanel`
(`lib/features/meters/ui/**`); P9 / T6 / T6b `P9LiveScreen` / `T6LiveScreen` / `T6bLiveScreen` and the
phone Terminal & editor page (`lib/features/settings/ui/**`), writing the shared `terminal.*` /
`editor.*` keys. Wave 5 fixer tests: `test/features/terminal/terminal_clip_cursor_test.dart` (W5A-1),
`test/ui/chat/chat_status_theme_test.dart` (W5A-2), the switch-row cases in
`test/features/settings/settings_live_test.dart` (W5A-3), the W5A-4 cases in
`test/features/meters/engine_test.dart`. Verifier fixes W5V-1…W5V-4 (closed on device, final re-test):
the "Playdown closed on a connected computer (W5V-1)" groups in `test/features/meters/engine_test.dart`
and `live_ui_test.dart`, `test/features/settings/light_surfaces_test.dart` (W5V-2),
`test/features/settings/w5v_controls_a11y_test.dart` (W5V-3, W5V-4).
Notifications + background (wave 6): `lib/features/alerts/**` (banners, toasts, tracker, `pd/alerts`
platform), `lib/features/background/**`, Android `PdAlerts` / `PdAlertsChannel` / `PdConnectionService` /
`PdActionReceiver` / `PdEngine`. Device-lane inline fix W6D-1 (pushed P4 counts as on screen):
`AlertsOverlay._onRoute` reads `router.state.uri`; test "no banner for a pushed P4" in
`test/features/alerts/overlay_test.dart`. Fixer tests: `test/app/fixer_w6_notification_back_test.dart`
(W6D-2, phone notification tap = go Sessions + push P4: `openAlertTarget` in
`lib/features/alerts/platform/open_from_notification.dart`),
`test/features/alerts/platform/android_notification_grouping_test.dart` (W6D-3, alerts group + summary,
"Watching" in its own group; reads the Kotlin sources). Verifier inline fix W6V-1 (summary "1 needs you ·
1 finished"): `PdAlerts.summaryText`, last case of the grouping test. Verifier fixes: W6V-2 (an alert
that arrives while `inactive` is a banner kept "unseen" and is posted on hidden/paused:
`AlertCenter.setActive`, `alertActiveProvider`; W6V-2 cases in `test/features/alerts/center_test.dart`
and `providers_test.dart`), W6V-3 (each banner, pill and tablet toast has its own accessibility node:
`phone_banners.dart`, `tablet_toasts.dart`; W6V-3 cases in `test/features/alerts/overlay_test.dart`).
W6D-2 / W6D-3 / W6V-1…W6V-3 all closed on device (final re-test, see `docs/STATUS.md`).
States (P1b P2 P3 P3b P4a–P4e P5, T0 T2 T3b–T3e T4) are not routes.

## Frame harness details

- `test/support/frames.dart`: `PhoneFrame` (360x760, bezel 8 `#20252c`, radius 34) and
  `TabletFrame` (1180x720, bezel 10, radius 26). App area gets MediaQuery 344x744 with
  padding top 30 / bottom 18 (tablet 1160x700, top 30). Clock and ▼ ◢ ▮ are painted on top
  from alpha masks cut out of the references (`test/support/frame_glyphs.dart`, generated
  by `tool/extract_frame_glyphs.py`); the gesture bar is drawn on top too.
- `test/support/fonts.dart` (via `test/flutter_test_config.dart`) loads Roboto, Roboto Mono
  (also as `monospace`/`Menlo`) and Material Icons for every test.
- Frame-only goldens: `test/goldens/frame_phone.png`, `frame_tablet.png`, `specimen.png`.

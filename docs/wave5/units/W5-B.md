# W5-B Settings + theme (SET-1...4) - unit report

Status: complete. All code is in new files under `lib/features/settings/**` (theme
palettes are in `lib/features/settings/theme/**`, not `lib/app/theme`). Tests are in
`test_wip/W5-B/**`. I did not edit any existing file. No new packages.

Result: `flutter test test_wip/W5-B` gives 59/59 passing.

Integration check: I applied the integration steps (section 6) with the codemod
`test_wip/W5-B/tool/apply_integration.py` on a throwaway copy of the repo in /tmp, then
deleted the copy.
- `flutter analyze`: no issues.
- `flutter test test`: every existing test and golden passes, unchanged.
- One test fails: `test/components/chat/chat_components_test.dart` (golden
  `chat_parts.png`, 0.56% diff on the model chip). It fails the same way on an unmodified
  copy, so it was already failing and is not caused by this unit.

## 1. What it delivers

- **SET-1 Notifications**
  - The toggles Needs you, Finished and Details on the lock screen are saved.
  - When notifications are off, a card shows "Notifications are off" with Turn on:
    - if the system can still ask, Turn on shows the system dialog;
    - after a permanent denial, it opens the app's notification settings instead.
  - The permission is checked again when the app comes back to the foreground. While it is
    off, the three toggles are dimmed.
  - Muted projects page: one group per computer, listing that computer's cached
    `workspaces` roots. Mutes are saved as (computer, root), and roots are compared with
    `sameRoot`.
  - When a computer is forgotten, its mutes are dropped.
- **SET-2 Staying connected**
  - One global toggle, "Keep connected in the background", with the text "N of M computers
    connected now", counted from the live computer views.
  - Turning it on without notification permission asks for the permission first.
  - Battery note (Android only): it shows only while Keep connected is on and Android is
    still allowed to stop the connection. "Open battery settings" opens
    `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS`. Until the Kotlin method is added, it
    falls back to the app's notification settings.
- **SET-3 Appearance and About**
  - Four themes: Auto, Dark, Dimmed and Light.
    - Dark is exactly the mockup tokens.
    - Dimmed and Light are taken from the desktop CSS: `app.css` palettes plus the M3 role
      formulas in `m3.css` (color-mix), ported as `cssMix` and `cssAlpha`.
  - Auto follows `themeForTime`, ported from the desktop app:
    - dark 18:00-06:00, dimmed 06:01-10:00, light 10:01-15:00, dimmed 15:01-17:59;
    - checked again every 60 s and on resume.
  - The system bars are recoloured to match the theme.
  - Wallpaper colours (Material You) through `dynamic_color`. The accent follows the
    wallpaper. The row is hidden when there is no system palette (before Android 12, and
    on iOS).
  - About shows "Playdown <version> · Build <n>" from `package_info_plus`, plus the
    licences page.
- **SET-4 Terminal & editor**
  - The T6b sections are shared widgets: `TerminalPrefsSection` and `EditorPrefsSection`.
  - The phone gets a "Terminal & editor" page (D-3), opened from P9.
  - Extra-keys editor sheet: remove, add, reset to default.
  - These pages write the same pref keys that the terminal (W3-C `TerminalPrefs`) and the
    editor (W4-C `EditorPrefs`) read.
- **Every screen recolours.** All screens use `const PdColors.*`. After integration those
  constants become `PdThemeColor`:
  - A `PdThemeColor` is a const `Color` that reads the active palette when painted, and
    returns its dark value when no palette is set.
  - `refreshThemedColors()` repaints the tree in place and keeps widget state: it drops
    cached decorations and paragraph layouts, then reassembles the render view.
  - With no palette applied (goldens, tests, the gallery, and Dark), the pixels are
    identical to today's.
- **Mock and live modes.** `settingsLiveProvider` is true when `computerStoreSeamProvider`
  is set, which `main.dart` already does.
  - In mock mode (goldens, gallery, other units' tests), the pages show the mockup values
    and the app always uses the dark palette whatever the clock says.
  - So no golden needs an override.

## 2. Files

`lib/features/settings/`
- `settings.dart`: barrel that exports everything below.
- `theme/themed_color.dart`:
  - `enum PdTone` (51 themable roles);
  - `PdToneSource`;
  - `PdPaletteRuntime` (`current`, `revision`, `apply(source)`);
  - `PdThemeColor extends Color` (`const PdThemeColor(PdTone, 0xAARRGGBB)`, `.dark`,
    `.resolved`).
- `theme/palettes.dart`:
  - `enum PdThemeName {dark, dimmed, light}`;
  - `cssMix(a, pct, b)` and `cssAlpha(c, a)`;
  - `PdPalette` (implements `PdToneSource`; `[]`, `brightness`, `withAccent`, `toMap`);
  - `PdPalettes.dark / dimmed / light / of(name)`;
  - `PdThemePreviewColors` (colours of the theme tiles).
- `theme/schedule.dart`: `enum ThemeChoice {auto, dark, dimmed, light}` (`label`,
  `parse`, `fixed`), `themeForTime`, `effectiveTheme`, `nextThemeChange`.
- `theme/theme_data.dart`: `pdColorSchemeFor(PdPalette)`, `buildPdThemeFor(PdPalette)`.
  This is `buildPdTheme` with the palette as a parameter.
- `theme/refresh.dart`: `refreshThemedColors()`. It is safe to call mid-frame; it defers
  to a microtask.
- `theme/wallpaper.dart`: `WallpaperAccent`, `WallpaperAccentSource`,
  `DynamicColorAccentSource`, `FixedAccentSource`, `wallpaperAccentSourceProvider`,
  `wallpaperAccentProvider`.
- `theme/appearance.dart`:
  - `themeClockProvider`;
  - `themeChoiceProvider`;
  - `wallpaperColoursOnProvider`;
  - `effectiveThemeProvider` (`EffectiveTheme` Notifier with the 60 s timer while Auto;
    `recheck()`);
  - `themeFollowsSettingsProvider` (equals `settingsLiveProvider`; tests can override it);
  - `activePaletteProvider`;
  - `activeThemeDataProvider`.
- `theme/theme_host.dart`:
  - `systemBarsFor(PdPalette)`;
  - `PdThemeHost({required builder: (context, ThemeData theme, ThemeMode mode),
    applySystemBars = true, repaint = refreshThemedColors})`. It applies the palette,
    repaints, sets the system bars, and on resume rechecks Auto and refreshes the
    wallpaper accent;
  - `PdSystemBars({required child})`: an AnnotatedRegion inside MaterialApp, so the
    theme's bar colours win over the overlay style MaterialApp sets.
- `data/settings_prefs.dart`: `SettingsPrefs` keys (section 4).
- `data/editor_prefs_keys.dart`: `SettingsEditorPrefs`, which delegates to W4-C
  `EditorPrefs` (same keys, defaults, size 9..24, tab size 2/4).
- `data/muted_projects.dart`: `MutedProject(computer, root)` and `MutedProjects(prefs)`
  (`of`, `all`, `count`, `isMuted(cid, root)`, `setMuted`, `forgetComputer`, `retain`).
- `data/app_info.dart`: `AppVersion` (`title`, `subtitle`), `appVersionReaderProvider`,
  `appVersionProvider`.
- `data/settings_platform.dart`:
  - `SettingsPlatform` (`batteryUnrestricted`, `openBatterySettings`,
    `hasBatterySettings`, `mayHaveWallpaperColours`);
  - `ChannelSettingsPlatform` (on `pd/platform`, with fallback);
  - `FakeSettingsPlatform`;
  - `settingsPlatformProvider`;
  - `batteryUnrestrictedProvider`.
- `data/settings_providers.dart`:
  - `settingsLiveProvider`, `mutedProjectsProvider`, `mutedProjectsJanitorProvider`;
  - `settingsNotifyProvider` (`SettingsNotify`: `turnOn()` returns `NotifyAsk`,
    `recheck()`), `notificationsSummaryProvider`;
  - `ProjectMuteRow`, `ProjectMuteGroup`, `projectMuteGroupsProvider`;
  - `mutedCountProvider`, `mutedSummaryProvider`;
  - `connectedCountsProvider`, `keepConnectedSummaryProvider`, `keepConnectedText`,
    `connectedShortProvider`;
  - `batteryNoteVisibleProvider`, `wallpaperRowVisibleProvider`;
  - `aboutLineProvider`, `versionShortProvider`.
- `data/settings_actions.dart`: `settingsActionsProvider` / `SettingsActions` (`set`,
  `turnOnNotifications`, `recheck`, `setKeepConnected`, `openBatterySettings`, `setTheme`,
  `setWallpaperColours`, `setProjectMuted`).
- `ui/p9_live.dart`: `P9LiveScreen`, the drop-in for P9.
- `ui/tablet_settings_live.dart`: `enum SettingsPane`, `T6LiveScreen`, `T6bLiveScreen`,
  `TabletSettingsLivePage(section)`. These replace `widgets/settings_page.dart`. The tablet
  Notifications pane also gets the off card and the battery note.
- `ui/terminal_editor_sections.dart`: `SettingsSectionStyle.tablet/phone`,
  `TerminalPrefsSection(layout, style)`, `EditorPrefsSection(style)`.
- `ui/phone_terminal_editor_page.dart`: `PhoneTerminalEditorPage`.
- `ui/muted_projects_page.dart`: `MutedProjectsList({tablet})`, `MutedProjectsPage`.
- `ui/extra_keys_sheet.dart`: `showExtraKeysSheet(context, layout:)`, `ExtraKeysSheet`,
  `extraKeyCatalog`.
- `ui/settings_widgets.dart`:
  - `settingsThemePreviews`, `settingsThemeTiles`, `themeChoiceOfLabel`;
  - `TextSizeScale`: 13 px sits at 30% of the slider, as in the design, and the scale is
    linear on each side;
  - `settingsBack`;
  - `pushSettingsPage`: opens a page with a plain MaterialPageRoute, so no routes are
    needed.
- `ui/settings_texts.dart`: D-3 texts that the mockup does not draw (muted page, keys-row
  editor).

`test_wip/W5-B/`
- `flutter_test_config.dart`: loads the fonts.
- `golden_dropin_test.dart`, `palettes_test.dart`, `themed_color_test.dart`,
  `appearance_test.dart`, `settings_live_test.dart`, `settings_data_test.dart`.
- `tool/apply_integration.py`: the integration codemod. Run it with
  `python3 -I apply_integration.py <repo root>`.

## 3. Tests (flutter test test_wip/W5-B: 59 passed)

- `golden_dropin_test` (4): each live drop-in matches the existing golden pixel for pixel,
  without `--update-goldens`:
  - `P9LiveScreen` against `P9.png` and `P9_full.png`;
  - `T6LiveScreen` against `T6.png`;
  - `T6bLiveScreen` against `T6b.png`.
- `palettes_test` (11):
  - every tone has a token, and the dark palette equals `PdColors` and `ChatLiveColors`
    value for value;
  - `cssMix` matches color-mix(in srgb);
  - Dimmed takes the `app.css` dim palette and the `m3.css` roles;
  - Light takes the `app.css` light palette and its `m3.css` overrides;
  - text is readable on its background in every palette;
  - `withAccent` re-mixes every accent role from the wallpaper colour;
  - the dark ThemeData has the colours of `buildPdTheme()`;
  - schedule boundaries;
  - a fixed choice ignores the clock;
  - `nextThemeChange` gives the next switch minute;
  - `ThemeChoice` is stored by name, and an unknown value reads as Auto.
- `themed_color_test` (6): after `refreshThemedColors()`, these repaint in the new
  colours, checked by reading pixels:
  - ColoredBox;
  - BoxDecoration fill and border;
  - Text;
  - Icon;
  - Material.

  Widget state is kept, a refresh called in the middle of a build is deferred safely, and
  the null palette gives the dark values.
- `appearance_test` (11):
  - the default is Auto;
  - a picked theme is saved, applies at once, and survives a reopen;
  - recheck follows the clock;
  - wallpaper colours replace the accent only when on and available;
  - mock mode always uses the dark palette;
  - Auto switches on schedule (fake clock, 60 s recheck);
  - the palette is applied before the first frame and repainted on a change;
  - system bars match the palette (`PdSystemBars` wins over MaterialApp);
  - resume rechecks Auto.
- `settings_live_test` (14), P9 live:
  - permission card: Turn on grants; after a permanent denial it opens the settings;
    resume rechecks;
  - toggles persist across a reopen;
  - live count, battery note and link; no note when unrestricted or when there are no
    battery settings;
  - keep connected asks for the permission;
  - theme tiles; the wallpaper row;
  - the version line;
  - the muted page persists (computer, root);
  - the Terminal & editor page writes the `TerminalPrefs` and `EditorPrefs` keys;
  - the keys-row editor.

  It also covers T6 / T6b live values and sections, and the mock mode without overrides.
- `settings_data_test` (13):
  - pref defaults;
  - `MutedProjects`: keyed by computer + root (trailing slash is the same root), add/remove,
    forget, retain;
  - the janitor: at start, and again when a computer is forgotten later;
  - mock seeding;
  - summaries;
  - the version reader;
  - `ChannelSettingsPlatform`: method calls, fallback, iOS;
  - the text-size scale.

## 4. Contracts (for W6-A notifications, W6-C background, W3-C terminal, W4-C editor)

PrefsStore keys (sqflite PrefsStore, `ref.watchPref`), all in `SettingsPrefs`:
- `settings.notifyNeedsYou`: bool, default true.
- `settings.notifyFinished`: bool, default true.
- `settings.lockScreenDetails`: bool, default false. When false, lock-screen
  notifications are private (W6-A sets visibility).
- `settings.keepConnected`: bool, default true. This is the global switch.
  - W6-C keeps the computers with `SavedComputer.keepConnected` open in the background
    only while this is true.
  - When it is false, all links close after the grace period.
- `settings.mutedProjects`: JSON `{computerId: [root, ...]}`. Read it with
  `ref.read(mutedProjectsProvider).isMuted(cid, root)`. NOTIF-1 skips muted projects. The
  roots come from `workspaces` and are compared with `sameRoot`.
- `settings.theme`: `"auto" | "dark" | "dimmed" | "light"`, default auto.
- `settings.wallpaperColours`: bool, default false.
- Editor: W4-C `EditorPrefs` (`editor.textSize`, `editor.wrap`, `editor.lineNumbers`,
  `editor.tabSize`, `editor.autosave`, `editor.markdownPreview`). The settings pages write
  through these same keys.
- Terminal: W3-C `TerminalPrefs` and `watchTerminalSettings` (text size, keys per
  layout, and the other T6b terminal rows).
- Platform: `pd/platform` methods `batteryUnrestricted` (returns bool) and
  `openBatterySettings` (returns bool).
  - If the methods are missing, it falls back to `PdPlatform.openNotificationSettings`.
  - On iOS there is no battery row.
- "N of M connected" counts `computerViewsProvider` entries that are online.
  - If W6-C ships its own "2 of 3 connected" provider, point `connectedCountsProvider` at
    it. This is a one-line change in `settings_providers.dart`.

## 5. Packages, routes, platform

- Packages: none new. It uses `dynamic_color` and `package_info_plus`, which are already
  in the pubspec.
- Routes: none new. The sub-pages (Muted projects, Terminal & editor, licences) use
  `pushSettingsPage` / MaterialPageRoute. It uses the existing `Routes.tSettings` and
  `Routes.tSettingsTerminal` for the tablet categories.
- Android Kotlin: two methods (step 6 below). Manifest: nothing.
  `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS` needs no permission.
- iOS: nothing.

## 6. Exact integration steps

`test_wip/W5-B/tool/apply_integration.py` does steps 1-7. I tested it on a copy:
analyze is clean and all tests are green, except the chat_parts golden that was already
failing.

1. **`lib/app/theme/tokens.dart`**
   - Add `import '../../features/settings/theme/themed_color.dart';`.
   - In `PdColors`, change `static const X = Color(0x...)` to
     `static const X = PdThemeColor(PdTone.X, 0x...)` for these names: bg, low, elev,
     high, highest, border, outline, text, muted, faint, primary, onPrimary, pc, onPc, sc,
     ok, warn, warnC, danger, badge, userBubble, folderIcon, onWarn, sysDialog, dangerC,
     dangerSub, codeKeyword, codeString, codeFunction, extTs, extTsBg, extMd, extMdBg,
     extJson, extJsonBg, inlineCodeBg, codeLineHighlight, annotationBg, findMatchBg,
     sliderHalo.
   - Leave these as they are:
     - page, bezel, gestureBar, onBadge, logoStart and logoEnd;
     - terminalBg and terminalText (the terminal stays dark in every theme);
     - newGreen, scrims, shadows, and the theme* preview colours.
   - The aliases (codeComment, dot*) follow their targets.
2. **`lib/ui/chat/tool_card.dart` `ChatLiveColors`**
   - Add the same import.
   - Make these `PdThemeColor(PdTone.<tone>, 0x...)`: add→diffAdd, addBg→diffAddBg,
     del→diffDel, delBg→diffDelBg, hunk→diffHunk, errBorder, errBg, errText, nowBg, bad.
   - codeText and codeBg stay terminal colours.
3. **`lib/app/app.dart`**
   - Import `../features/settings/theme/theme_host.dart`. Drop the `theme/theme.dart`
     import.
   - Change `build` to:
     ```
     return PdThemeHost(
       builder: (context, theme, mode) => MaterialApp.router(
         title: 'Playdown', debugShowCheckedModeBanner: false,
         theme: theme, darkTheme: theme, themeMode: mode,
         routerConfig: _router,
         builder: (context, child) {
           layoutClass.update(isTabletLayout(context));
           return PdSystemBars(child: RemovedComputerListener(
             dialogContext: () => _router.routerDelegate.navigatorKey.currentContext,
             child: child ?? const SizedBox.shrink()));
         },
       ),
     );
     ```
   - Every test that pumps `PlaydownApp` already wraps it in a ProviderScope, so this is
     safe.
4. **Screens**
   - `lib/screens/phone_c/p9.dart`: `P9Screen` becomes a StatelessWidget whose build
     returns `const P9LiveScreen()` (import `../../features/settings/ui/p9_live.dart`).
   - `lib/screens/tablet_a/t6.dart`: build returns `const T6LiveScreen()`.
   - `lib/screens/tablet_a/t6b.dart`: build returns `const T6bLiveScreen()` (import
     `../../features/settings/ui/tablet_settings_live.dart`).
   - Delete `lib/screens/tablet_a/widgets/settings_page.dart`; nothing else imports it.
   - The router and registry are unchanged. The existing p9, t6, t6b, interaction and
     navigation tests pass, because they run in mock mode.
5. **`lib/main.dart`**
   - Import `features/settings/data/settings_providers.dart`.
   - Before `runApp`, add `container.listen(mutedProjectsJanitorProvider, (_, _) {});`.
     It drops the mutes of forgotten computers now and on every change to the saved list,
     and does nothing in mock mode.
6. **`android/app/src/main/kotlin/com/zico/playdown/mobile/PdPlatformChannel.kt`**
   - Add `import android.os.PowerManager`. `Settings` is already imported.
   - In `when (call.method)` add:
     ```
     "batteryUnrestricted" -> result.success(
         (activity.getSystemService(Context.POWER_SERVICE) as PowerManager)
             .isIgnoringBatteryOptimizations(activity.packageName),
     )
     "openBatterySettings" -> {
         activity.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
         result.success(true)
     }
     ```
7. **Analyzer and tests**
   - Remove `- lib/features/settings/**` from the `analyzer: exclude:` list in
     `analysis_options.yaml`.
   - `lib/features/settings` imports `lib/features/editor/data/editor_prefs.dart` (W4-C).
     That file must exist; it does today.
   - Move `test_wip/W5-B/*.dart` to `test/features/settings/` and rewrite
     `'../../test/'` as `'../../'` in their imports. Both folders are two levels deep, so
     no other import changes.
   - Leave `tool/` out of `test/`.
8. **Optional cleanups**
   - `lib/app/theme/theme.dart` `buildPdTheme()` can become
     `buildPdThemeFor(PdPalettes.dark)`.
   - The gallery can show the palettes with `PdPalettes.*`.

## 7. Notes and decisions

- The terminal panel (`terminalBg`/`terminalText`) stays dark in every theme, matching the
  desktop terminal.
- Light `highest` is bg-soft, as in `m3.css`.
- `onError` is white.
- Wallpaper colours change only the accent roles (primary, onPrimary, pc, onPc, sc,
  badge, folderIcon, sliderHalo and similar). The surfaces stay on the chosen theme.
- Goldens stay dark:
  - with no palette applied, `PdThemeColor` resolves to the original value;
  - `themeFollowsSettingsProvider` is false unless live;
  - `PdThemeHost` clears the palette on dispose.
- `Color.==` compares runtimeType, so `PdThemeColor(...) == Color(sameValue)` is false.
  - The repo has no `== PdColors.x` comparisons.
  - The one literal `Color` comparison in the tests is not against a token.
- The tablet Notifications pane now has the off card and the battery note. The mockup
  draws them only on phone, but the behaviour is the same.
- No commits or pushes were made. None of the user's real Playdown files or folders were
  touched.

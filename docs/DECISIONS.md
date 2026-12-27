# Decisions applied for the feature build (2026-12-25)

The user asked to build every feature in order without stopping, performance deferred. The
blocking decisions of FEATURE_MAP.md section 6 take their recommended defaults:

| # | Decision |
|---|---|
| D-1 | Packages approved: `mobile_scanner`, `crypto`, `xterm`, `image_picker`, `speech_to_text`, `file_picker`, `path`, `url_launcher`, `dynamic_color`, `package_info_plus`, `re_editor` + `re_highlight`; for the browser over the computer's network (approved by the user 2026-12-25) `webview_flutter` with its `_android` and `_wkwebview` parts (shows the pages; Flutter has no web view of its own) and, in Gradle, `androidx.webkit` (sends the WebView's connections through the app's proxy on Android). Native channels (Kotlin/Swift) instead of secure-storage, permission, device-info, local-notification and background-service plugins. Prefs on the existing sqflite. Any other package: write why in the report, do not add it. |
| D-2 | Desktop and companion changes are in scope (every "Req" row of section 3), always additive; the app detects each new field/op and falls back. |
| D-3 | Screens the design does not draw (pairing flow, Removed dialog, phone terminal screen, expanded tool rows, picture viewer, question cards, background bar, day dividers, phone Terminal & editor page): port the Tauri behaviour and texts into the v5 components. |
| D-4 | "Agent" in P3/T2 = chat UI (`ui_open`); "Terminal" = `open {agent:false}`. |
| D-5 | P7 Access is a read-only row ("Change it on the computer: Settings ▸ Devices"). |
| D-6 | Forget = companion self-unpair (S-C1), falling back to local-only on older companions. |
| D-7 | Background (wave 6): Android foreground service keeping the app process + the Dart `LinkHub` and alert tracker alive. |
| D-8…D-10, D-12…D-15 | As listed in FEATURE_MAP.md (non-blocking defaults). |
| D-11 | **Versioning (user decision, 2026-12-25; replaces "each test build bumps the build number").** The build number (Android `versionCode`, iOS `CFBundleVersion`) follows the Tauri formula `major*1000000 + minor*1000 + patch`: 1.1.0 → 1001000. `pubspec.yaml` says `version: 1.1.0+1001000`. Debug and test builds no longer bump the build number; it changes only with the version name. The release APK is built with `flutter build apk --release --target-platform android-arm64` **without** `--split-per-abi`, so there is no ABI offset and the APK's `versionCode` is exactly 1001000. Note: the earlier test release `1.1.0-1000036-arm64-v8a.apk` had `versionCode` 1002036 (split offset); a phone holding it sees 1001000 as a downgrade (uninstall first, or `adb install -r -d` on a debuggable/emulator image). Tauri 1.0.0 (`versionCode` 1000001) updates to 1001000 normally. **Exception (user request, 2026-12-26):** 1.1.2 was rebuilt with a higher build number, 1001003; the formula gives 1.1.3 the same number, so 1.1.3 must use 1001004 or higher. |

## Where the work goes

- Flutter app: this project. No commits (the user commits when asked).
- Desktop changes: worktree `/Volumes/Projects/PLAYDOWN/worktrees/pd-mob` (repo playdown, branch `feat/mobile-app-features`,
  branched from `feat/chat-sync-v2` = draft PR #53). Not pushed.
- Companion changes and the fake bridge: worktree `/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob` (repo playdown-remote, branch
  `feat/mobile-app-features`, from `feat/chat-sync-v2` = draft PR #23). Not pushed.
- FEATURE_MAP.md paths `PD` = `/Volumes/Projects/PLAYDOWN/worktrees/pd-mob`, `PR` = `/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob`, `FB` = `/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob/tests/fake_bridge.py`
  (they started as copies of `/tmp/pd-sync` / `/tmp/pdr-sync`).
- Live tests: fake bridge + companion built from `/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob`, emulators emulator-5554 (phone)
  and emulator-5556 (tablet, landscape). On the emulators `com.zico.playdown.mobile` is now the
  Flutter app; the debug build is `com.zico.playdown.mobile.dev`. Never touch the user's real
  Playdown, its `~/.playdown` folder, or `~/.local/bin/playdown-remote`.

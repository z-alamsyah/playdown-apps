# W7-B iOS minimum (REL-2): unit report

**Status:** done. Nothing in `ios/`, `android/` or `lib/` was edited. Every file is new and lives under
`native_wip/W7-B/` or `test_wip/W7-B/`.

**Decision for the integrator:** apply the 4 steps in section 6. Step 4 (deployment target 13.0 → 14.0)
is needed even without the rest of W7-B. The iOS app does not build today: wave 4's `file_picker`
needs iOS 14.

## 0. Contract (iOS side of every platform channel)

iOS registers all three app channels and answers every method that Android answers. A method that
iOS does not know would reach Dart as a `MissingPluginException`. `ios_channel_parity_test.dart`
fails when lib/ or the Kotlin adds a method that iOS does not answer.

| Channel | Method (args) | iOS answer | Why |
|---|---|---|---|
| `pd/platform` | `seal {v}` / `unseal {v}` | real: AES-256-GCM, base64(nonce12 ‖ ct ‖ tag16), Keychain key `playdown-tokens` (AfterFirstUnlockThisDeviceOnly); `unavailable` error when the Keychain cannot be read | PAIR-3, same format as Android (cross-checked with javax.crypto) |
| | `deviceName` | `UIDevice.name` ("iPhone" on iOS 16+), never empty | |
| | `platformName` | "iOS 18.2" | |
| | `canNotify` | authorized / provisional / ephemeral | |
| | `requestNotify` | `granted` · `permanentlyDenied` (refused or denied: iOS asks only once) · `denied` (the dialog failed) | |
| | `openNotificationSettings` | the app's notification settings (iOS 16+), otherwise the app's Settings page | |
| | `batteryUnrestricted` | `true` | REL-2: iOS has no battery page (Dart already skips the call on iOS) |
| | `openBatterySettings` | `false` | REL-2 |
| | **`endBackgroundGrace`** (new, iOS only) | `null`; ends the background task | see "Background" below; Android: not implemented |
| `pd/alerts` (W6-B) | `postAlert {…}` | `"unavailable"` (→ `PostOutcome.unavailable`) | D-15: in-app only, nothing is posted |
| | `cancelAlert {key}`, `cancelAllAlerts` | `null` | |
| | `activeAlerts` | `[]` | |
| | `canPostAlerts` | `false` | |
| | `appVisible` | real: `applicationState != .background` | |
| | `service {on,text,count}` | `!on` (on → false, off → true, "as asked") | gives the same answer as `NoBackgroundService` / `NoAlertsPlatform` |
| | `serviceRunning` | `false` | |
| | `takeOpen` | `null` | no notifications, so no taps |
| | Android → Dart `open` / `action` | never sent | |
| `pd/migration` (W7-A) | `read` | `null` | the Tauri app never shipped on iOS |
| | `drop {names}` | `[]` | |

**Rule for later waves:** a new Android method gets one line in `PdIosPolicy.fixedAnswers`, or a
`case` in `handle` / `handleAlerts` plus an entry in `PdIosPolicy.implemented`, in
`ios/Runner/AppDelegate.swift`.

**Background (D-15):** there is no `UIBackgroundModes` and no notification is ever posted. When the
app leaves the screen, the plugin holds one `beginBackgroundTask` ("pd.link.grace"). This lets Dart
finish what is in flight (an Allow sent just before switching apps) and close its links cleanly. The
task ends:
- on return to the foreground;
- when Dart calls `endBackgroundGrace`;
- or at iOS's limit (about 30 s).

Back in front, the W6-C `LinkHub.resumed` reconnects.

## 1. Files

| File | What |
|---|---|
| `native_wip/W7-B/ios/Runner/AppDelegate.swift` | Replaces `ios/Runner/AppDelegate.swift`. `PdPlatformPlugin` registers `pd/platform`, `pd/alerts` and `pd/migration`, and holds the background grace. `PdVault` is the Keychain key. The pure block `PdIosCore` (between `MARK: - BEGIN/END PdIosCore`) holds `PdSealedBox`, `PdFixedAnswer` and `PdIosPolicy` (the answer tables and permission mapping); it has no Flutter or UIKit, so it can be tested on the Mac. Still one file, so the Xcode project needs no new source entry. |
| `native_wip/W7-B/ios/RunnerTests/RunnerTests.swift` | Replaces the template's `ios/RunnerTests/RunnerTests.swift`. XCTest for the seal round trip and layout, tampering, permission answers against the real `UNAuthorizationStatus` raw values, the fixed answers, and `handleAlerts` over real `FlutterMethodCall`s. |
| `native_wip/W7-B/ios/Runner/Info.plist.additions.xml` | Keys to add to the integrator's `ios/Runner/Info.plist`: `CFBundleName` = Playdown, `ITSAppUsesNonExemptEncryption` = false. The header lists what is already there and what is left out on purpose, with the reason. |
| `native_wip/W7-B/ios/Runner.xcodeproj/project.pbxproj.patch` | `IPHONEOS_DEPLOYMENT_TARGET` 13.0 → 14.0 on the 3 configurations. |
| `test_wip/W7-B/ios_channel_parity_test.dart` | Static parity check over Dart, Kotlin and Swift (section 0). |
| `test_wip/W7-B/sources_scanner_test.dart` | Shows that the scanners see a gap: a removed answer, a case without an `implemented` entry, nested Kotlin `when`s, Dart `_call<T>('m')` wrappers. |
| `test_wip/W7-B/ios_dart_side_test.dart` | iOS on the Dart side (details in section 4). |
| `test_wip/W7-B/ios_project_test.dart` | Info.plist usage texts, the `playdown://` link, no `UIBackgroundModes`, ATS not off, the additions are a valid plist, and the deployment target covers every plugin's minimum (read from each plugin's Package.swift / podspec). Works before and after integration. |
| `test_wip/W7-B/swift_core_test.dart` + `swift/run_core_test.sh`, `swift/core_main.swift`, `swift/GcmInterop.java` | Compiles `PdIosCore` for the Mac with `swiftc` and runs 67 checks. It then cross-checks the sealed format both ways against Android's `AES/GCM/NoPadding` (JDK 17). Scratch files go to `../wip-check-W7-B/swiftcore` and are removed afterwards. |
| `test_wip/W7-B/support/sources.dart` | The source scanners. |

## 2. Public API / providers

No Dart API. The Dart side was already iOS-aware:
- W5-B `hasBatterySettings` / `mayHaveWallpaperColours` (Android only);
- W6-B `alertsPlatformSupportedProvider` → `NoAlertsPlatform`;
- W6-C `backgroundSupportedProvider` → `NoBackgroundService`;
- W7-A `ChannelTauriSource(android:false)`.

The tests check all four.

## 3. Changes to the existing iOS code (beyond the port into the new structure)

- **Parity fix:** an empty secret seals to exactly 28 bytes. Android unseals it, but the old Swift
  check (`> 12 + 16`) returned nil. The check is now `>=`.
- `requestNotify`: a failed `requestAuthorization` now gives `denied` (it may be asked again) instead
  of `permanentlyDenied`.
- `openNotificationSettingsURLString` stays behind `#available(iOS 16.0, *)`. The SDK marks it 16+;
  15.4 does not compile.

## 4. Tests and results

| Check | Result |
|---|---|
| `flutter test test_wip/W7-B/` | **43/43 pass**: parity 13, scanner 6, Dart side 9, project 14, Swift core 1 |
| Dart side (in `ios_dart_side_test.dart`) | the battery note and wallpaper row are hidden on iOS (control: the battery note shows on Android); the alert/background providers pick the stand-ins; Swift's `pd/alerts` answers on a mock channel give `ChannelAlertsPlatform` / `ChannelBackgroundService` exactly the `NoAlertsPlatform` / `NoBackgroundService` results; `pd/migration` means "nothing" without falling back; every `requestNotify` string parses to its meaning |
| `run_core_test.sh` | `ok 67 checks`, `ok 12 interop checks (swift <-> android javax.crypto)` |
| Parity scan (live tree) | 20 Dart calls, 18 Kotlin methods (7 `pd/platform`, 9 `pd/alerts` from native_wip/W6-B, 2 `pd/migration` from native_wip/W7-A): all answered on iOS |
| `flutter analyze` of the W7-B Dart files (copied into `test/` of the throwaway copy) | No issues |
| `flutter build ios --simulator --debug` (throwaway copy, W7-B applied) | **OK**. The unchanged project **fails**: "file-picker-darwin requires minimum platform version 14.0 … this target supports 13.0" |
| `xcodebuild build-for-testing` (RunnerTests, generic simulator, no boot) | `** TEST BUILD SUCCEEDED **`; no warnings in AppDelegate / RunnerTests. Not run: running them needs a simulator (no emulators in this phase). |
| Integrated-state rehearsal (throwaway copy: steps 1–4 applied, `native_wip/W7-B` deleted) | 43/43 pass, and the tests read `ios/Runner/AppDelegate.swift` |
| Built app Info.plist | `MinimumOSVersion` 14.0, `CFBundleName` Playdown, `ITSAppUsesNonExemptEncryption` false, no `UIBackgroundModes` |

## 5. REL-2 checklist

| REL-2 item | State |
|---|---|
| Info.plist camera, local network, microphone / speech, photos | Already present (wave 1/3); now guarded by the test. Optional additions in step 3. |
| Keychain vault | Done (ported, parity fix, tested on the Mac and in XCTest) |
| Background = in-app banners only | No background mode; nothing posted; every pd/alerts answer matches `NoAlertsPlatform`; 30 s grace task |
| APNs relay | Out of scope (phase 6) |
| Hide "Open battery settings" and "Wallpaper colours" on iOS | Done by W5-B; tested here |
| iOS build | Fixed by the deployment-target patch |

## 6. Integration steps (exact)

From `/Volumes/Projects/PLAYDOWN/playdown-mobile`:

```sh
# 1. Swift (W7-B owns ios/** except Info.plist)
cp native_wip/W7-B/ios/Runner/AppDelegate.swift   ios/Runner/AppDelegate.swift
cp native_wip/W7-B/ios/RunnerTests/RunnerTests.swift ios/RunnerTests/RunnerTests.swift

# 2. Deployment target 13.0 -> 14.0 (file_picker needs 14; the iOS build fails without it)
patch -p1 < native_wip/W7-B/ios/Runner.xcodeproj/project.pbxproj.patch

# 3. Info.plist (integrator-owned). Confirm export compliance with the user first:
#    standard TLS + CryptoKit AES-GCM only.
plutil -replace CFBundleName -string Playdown ios/Runner/Info.plist
plutil -insert ITSAppUsesNonExemptEncryption -bool NO ios/Runner/Info.plist
plutil -lint ios/Runner/Info.plist

# 4. Tests: keep them in test_wip/W7-B, or move them and fix the two paths:
mkdir -p test/ios && cp -R test_wip/W7-B/* test/ios/
sed -i '' 's#test_wip/W7-B/#test/ios/#g' test/ios/swift_core_test.dart test/ios/sources_scanner_test.dart
#    (run_core_test.sh finds the project from its own location: test/ios/swift -> ../../..)

# 5. Verify
/opt/homebrew/bin/flutter test test/ios/            # or test_wip/W7-B/
/opt/homebrew/bin/flutter build ios --simulator --debug
xcodebuild build-for-testing -workspace ios/Runner.xcworkspace -scheme Runner \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

Order: after W6-B's Kotlin lands. The parity test reads `android/` and `native_wip/*/android`. The
Swift file needs nothing from W6.

## 7. Requests to other owners (non-blocking; recommended defaults)

1. **W6-C / integrator:** on iOS, call `pd/platform endBackgroundGrace` after the background policy
   has closed the links. Or use a shorter grace than 30 s on iOS (for example 20 s): iOS suspends the
   app at about 30 s, so the Dart 30 s close timer races the suspension. Without this change, iOS ends
   the task at its limit and `LinkHub.resumed` reconnects on return. That is correct, only less tidy.
2. **Settings / computers UI (W5-B files, W1-D P7/T5):** on iOS, "Keep connected in the background"
   and the per-computer switch do nothing (`backgroundSupportedProvider` is false).
   - Recommended default: hide them on iOS and show one line instead: "On iPhone, alerts show while
     Playdown is open."
3. **P0 / P9 notification permission on iOS (W1-D, W5-B):** iOS posts no system notifications until
   phase 6, so the system prompt promises something the app does not do.
   - Recommended default: on iOS, skip the first-open ask and hide the "Notifications are off" card
     until phase 6.
   - Keep the Needs you / Finished toggles: they drive the in-app banners.
4. **W6-B:** list `"unavailable"` as a `postAlert` result in the `alerts_channel.dart` header. iOS
   answers it; `PostOutcome.parse` already maps it.
5. **Integrator (wave 5 left-over):** `PdPlatformChannel.kt` still lacks `batteryUnrestricted` /
   `openBatterySettings` (W5-B report, step 6). iOS answers both already; the parity test passes
   either way.

## 8. Not done / notes

- RunnerTests were compiled, not run (that needs a simulator).
- Packages unchanged (D-1). No commits.
- The throwaway copy `../wip-check-W7-B` was removed.

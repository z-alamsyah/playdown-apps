# Status

## Release (browser) 1.1.0 / versionCode 1001000 (2026-12-25, device lane, release builder)

Replaces the "Release" section below (1002036). Version **1.1.0+1001000** (D-11; no bump). No code changed.
Built with `flutter build apk --release --target-platform android-arm64` (no `--split-per-abi`, no `PD_LIVE`),
`zipalign -p 4`, then `apksigner sign` with the Tauri key (`~/.playdown-signing/playdown-release.jks`). Artifacts are
in `/Volumes/Projects/PLAYDOWN/builds/all-features/`; its README covers the `versionCode` rule, install and rollback. Evidence:
`docs/browser/release/rel-*`. Nothing committed.

| Artifact | Version | Size | Check |
|---|---|---|---|
| `playdown-mobile-1.1.0-1001000-arm64.apk` (replaces `…-1000036-arm64-v8a.apk`) | 1.1.0, `versionCode` **1001000**, `com.zico.playdown.mobile` | 30,398,400 bytes, SHA-256 `ff5d9419…9f46` | `aapt2`: `native-code: 'arm64-v8a'` only; `lib/arm64-v8a` = libapp, libflutter + 4 plugin libraries (BR-D7 fix holds); `zipalign -c` OK; `apksigner verify`: v2 + v3, CN=Playdown, cert SHA-256 `e454d730722bf7b1fec6480b126aa61a6523fe74fe8f2ae6b9f5d82bef1e6f74` = Tauri 1.0.0 APK (`rel-apk-checks.txt`) |
| `playdown-remote` (companion, `worktrees/pdr-mob` `ff56979`, `cargo build --release`, tree clean) | 0.7.0, arm64, with `GET /tunnel` (proto 7) | 3,968,384 bytes, SHA-256 `f26aa50e…2297` | builds with no error, nothing left to rebuild (`rel-companion-build.txt`); not installed |
| `Playdown.app` | 0.37.0, unchanged (`worktrees/pd-mob` still `5194414`) | 8.8 MB | kept as is |

| Check (emulator-5554; `.dev` app not touched) | Result | Evidence |
|---|---|---|
| (a) Uninstall the 1002036 test release, install Tauri 1.0.0 (`versionCode` 1000001), pair by code to a fresh fake "Release Mac" (release companion, `10.0.2.2:7520`, full) | Tauri lists Release Mac (Wi-Fi, Full access) | `rel-01…04` |
| (a) `adb install -r` of the new APK | Success, `versionCode` 1001000, `firstInstallTime` kept (an update) | `rel-upgrade-a-tauri.txt` |
| (a) First start | `MigrationReport(done, imported 1, …)`; Sessions shows live Release Mac sessions; Computers: "Release Mac · Connected · Wi-Fi · Full access", CPU/RAM live. No pairing screen. The companion still lists 1 device, and there was no new pair request | `rel-05`, `rel-06`, `rel-companion-devices-a.txt` |
| (b) Uninstall, install `builds/chat-sync-v2/playdown-mobile-1.1.0.apk` (`versionCode` 1000002; an early Flutter build with a "Connect (debug)" screen and no saved computers), then `adb install -r` of the new APK | Success, `versionCode` 1001000, `firstInstallTime` kept. Starts on Welcome / "Pair a computer". 0 FATAL / `E/flutter` / ANR | `rel-10`, `rel-11`, `rel-upgrade-b-chatsync.txt` |
| Browser in the release build (R8): P7 globe → `localhost:61071` (a throwaway server on the Mac bound to 127.0.0.1) | page + image load, link → page two, Android back → home; `https://example.com` with the lock while the companion holds 192.168.1.129 → 172.66.147.243:443. 0 app FATAL, 0 `E/flutter`, 0 ANR, no ClassNotFound / NoSuchMethod / MissingPlugin | `rel-07…09`, `rel-browser-release.txt` |
| Token scan (run token + device key) of both logcats, the fake / companion / pair / site logs and every evidence `.txt` | 0 hits | `rel-token-scan.txt` |

Side effect: the first fake was started on :7499, the port of the `.dev` apps' saved "Office Mac". Both `.dev` apps
(phone and tablet) reached it, got 401 (this fake doesn't know them) and now show "Removed from Office Mac". The fake
was stopped within a minute and the run moved to :7520. As far as the code shows, the removed state is held in memory
only (`LinkStatus.removed`; `computer_view.dart` "never retried"), so the saved computer should come back on the next
start of `.dev`. Not checked, because the `.dev` app was left alone.

Not verified: a real Android phone, an update over a Tauri app from a real distribution channel, iOS (no device or
TestFlight build). The desktop app and companion were built but not run as installed apps (installing on this Mac is
out of bounds; the companion ran only as the fake's companion). The chat-sync-v2 → 1001000 update shows only that
Android accepts it: that build keeps no paired computers, so nothing carries over.

State left: emulator-5554 `com.zico.playdown.mobile` = release 1001000 (from check b, on Welcome with the
notification prompt open). emulator-5556 `com.zico.playdown.mobile` = release 1002036, unchanged. Both `.dev` apps
are untouched apart from the dialog above. Fake, companion, site and pair helper are stopped, and
`tmp-fakes/relb` is deleted.

## Browser bug re-test BR-D1…D7 (2026-12-25, device lane)

Debug 1.1.0+1001000 rebuilt from MAIN and installed (`adb install -r`, then data cleared) on emulator-5554 (phone)
and emulator-5556 (tablet, landscape). Both run WebView 124. Paired by deep link + Connect to a fresh "Office Mac"
fake on :7499. The companion was rebuilt from `worktrees/pdr-mob` at `ff56979`. The test site was a throwaway
server bound to 127.0.0.1:61051 only. Evidence: `docs/browser/retest/r-*`. No code changed in this pass. Nothing
committed.

| Bug | Result | Evidence |
|---|---|---|
| BR-D7 | fixed. Release `--target-platform android-arm64`, no split: `native-code: 'arm64-v8a'` only, and `lib/arm64-v8a` holds libapp + libflutter + the 4 plugin libraries. `versionCode` 1001000, signed with the Tauri key. The debug APK still has all 3 ABIs, each with libflutter | `r-checks.txt` |
| BR-D1 | partly fixed. Cookie sessions are signed out. On WebView 124 basic auth stays signed in (`/auth` 200 after Clear + Reload), but the notice now says so ("…stay signed in until the app restarts"). After a restart `/auth` asks again (401 + dialog). The confirmation dialog still says "You will be signed out of every site". The full-clear path (WebView 133+) was not run: these emulators don't have that WebView | `r-phone-02…06` |
| BR-D2 | fixed. `<mac>.local:7499` opens as http (the companion's page). `https://<mac>.local:7499` and `https://localhost:61051/page2` show a sentence plus "Try http://", which keeps the port and loads | `r-tablet-01`, `-06`, `-07`, `r-phone-12`, `-13` |
| BR-D3 | fixed. `localhost:1` shows "Browsers don't open localhost:1: that port belongs to another kind of service." The SSL error shows "… didn't answer with a secure connection. It may only speak http://." | `r-phone-11`, `-12`, `r-tablet-05`, `-06` |
| BR-D4 | fixed. `https://example.complaydown tunnel test` runs a Google search (phone and tablet) | `r-phone-09`, `r-tablet-08` |
| BR-D5 | fixed. "Not secure" shows on the error pages for an unknown name and for "Office Mac is not connected." (companion stopped, then Reload); example.com still shows "Secure" | `r-phone-07`, `-08`, `-14`, `r-tablet-04` |
| BR-D6 | fixed. The Google tab is titled "flutter webview proxy - Penelusuran Google" in the tablet row, after switching tabs and after force-stop + restart. The phone sheet shows the page title too. A page that sets its title late and rewrites its URL (`/late`) shows "PD late title" | `r-tablet-02`, `-03`, `-10`, `r-phone-10` |

Happy path still works on both devices: the localhost page loads, a link opens, back works, tabs work, example.com
shows the lock, and the companion can stop and come back (Try again loads). `flutter analyze` finds no issues.
`flutter test` passes (+1574 ~10). `tool/compare_all.sh` matches `docs/browser/merge/compare_all.txt` exactly. No
token appears in either logcat or in the fake/companion/pair/site logs. No FATAL, no `E/flutter`, no ANR.

Still open (low): the BR-D1 dialog text overclaims on older WebViews. "Try http://" also shows on
"not connected" and "can't find" errors, where it cannot help.

State left: both emulators are running with debug 1001000, paired to "Office Mac" only (it is offline now). The
release `com.zico.playdown.mobile` 1002036 was not changed. `build/app/outputs/flutter-apk/app-release.apk` is the
new 1001000 arm64 build. All fakes and the site are stopped, and `tmp-fakes/bretest` is deleted.

## Browser device check (2026-12-25, device lane)

Debug build **1.1.0+1001000** (`com.zico.playdown.mobile.dev`; no version change, D-11) on emulator-5554 (phone)
and emulator-5556 (tablet, landscape). Both have Android 15 and Android System WebView 124. Each was installed
over the 1000035 `.dev` build (a normal update), data cleared, `POST_NOTIFICATIONS` granted. Pairing by deep link,
Connect and `pair_auto.sh`.

Fakes from `worktrees/pdr-mob`. The companion was rebuilt at `ff56979` (proto 7) because the old binary was older
than the tunnel commit:
- "Office Mac" :7499, full access
- "Studio" :7500, view only
- "Old Mac" :7501, the companion from `5e008a7` (proto 6), built in a temporary worktree that has since been removed

The test site was a throwaway server on the Mac, bound to 127.0.0.1 only: http :61051 and https (self-signed)
:61052, with a page, an image, links, `_blank`, GET/POST forms, alert/confirm/prompt, basic auth, a cookie login
and `mailto:`. Evidence: `docs/browser/device/d-*`. No code changed. Nothing committed.

**Result:** the browser works through the tunnel on both devices. No crash and no `E/flutter`. No token appears in
the logcats or the fake, companion and pair logs. No page loads over the emulator's own network, even though the
emulator has direct internet. All 7 wave smokes pass. 7 bugs are open, all low or medium, listed below. None is
fixed: none was trivial enough without a design decision.

| Check | Phone | Tablet | Evidence |
|---|---|---|---|
| Entry: P7 globe "Browser" (live, full) / T5 tonal "Browser" (live, online, full). Hidden for the view-only Studio, and on T5 for an offline computer | pass | pass | `d-phone-01`, `d-phone-39`, `d-tablet-01`, `-02`, `-26` |
| `localhost:61051` (the Mac's 127.0.0.1-only server) loads: page + image. The emulator's own localhost has nothing there, and the server logs every request from 127.0.0.1 = the companion | pass | pass | `d-phone-03`, `d-tablet-04`, `d-mac-server-requests.txt` |
| Link → page two; Android back → home (bfcache); ⋮ Forward; Reload (new request in the log) | pass | pass | `d-phone-04…07`, `d-tablet-05`, `-06` |
| GET form (typed name) and POST form | pass | pass | `d-phone-08`, `-09`, `d-tablet-07`, `-08` |
| `https://example.com` with the lock; during it the companion holds a TCP connection to example.com's address (172.66.147.243:443) | pass | pass | `d-phone-20`, `d-tablet-11`, `d-tunnel-lsof.txt` |
| Address bar: bare host (`example.com` → https), `host:port`, `127.0.0.1:61051/page2.html`, search terms → Google (the results are Indonesian, i.e. the Mac's network). Tapping the bar shows the full URL | pass | pass | `d-phone-21`, `-22-search-terms`, `-25`, `d-tablet-16` |
| `.local` name of the Mac (`<host>.local:7499`, the companion's page) | (not run) | pass with `http://` typed; bare it goes to https (bug BR-D2) | `d-tablet-12`, `-13` |
| Errors: unknown name → "Office Mac can't find …"; closed port 61099 → "localhost refused the connection from Office Mac." | pass | pass | `d-phone-23`, `-24`, `d-tablet-14`, `-15` |
| Tabs: `_blank` → new tab; the sheet (phone) / the row with + (tablet): new, switch, close; restored after force-stop + start | pass | pass | `d-phone-18`, `-19`, `-26…29`, `d-tablet-10`, `-11`, `-17`, `-19` |
| Android back: back in the page first, then leaves to P7 / T5 | pass | pass | (dump) |
| Rotation with a page open: the layout adapts and nothing reloads (server log) | pass | pass | `d-phone-30`, `-31`, `d-tablet-18` |
| JS alert / confirm / prompt as dialogs ("localhost:61051 says"); results reach the page | pass | alert pass | `d-phone-10…13`, `d-tablet-09` |
| Basic auth → "Sign in to localhost" (realm shown, password obscured) → 200 | pass | — | `d-phone-14…16` |
| Self-signed https → "Can't trust localhost:61052" → Open anyway → page, marked "Not secure" | pass | — | `d-phone-32`, `-33` |
| `mailto:` hands off to Gmail; back returns to the browser | pass | — | `d-phone-17` |
| Clear cookies and data: cookie session signed out. HTTP basic auth stays signed in until restart (bug BR-D1) | partial | — | `d-phone-34…37` |
| View-only: deep link `playdown://pair/browser/<Studio>` / `/t/browser/<Studio>` → "This device can only look"; companion `access view` while the browser is open → the same message, and the P7/T5 entry disappears; back to `full` → the entry comes back | pass | pass | `d-phone-38`, `-40`, `-41`, `d-tablet-21`, `-22` |
| Older companion (`5e008a7`, proto 6): the entry shows, the screen says "Update the companion" | pass | pass | `d-phone-45`, `-46`, `d-tablet-24`, `-25` |
| Companion stopped mid-page: reload / link / typed `example.com` / `https://httpbin.org/uuid` → "Office Mac is not connected." Nothing loads directly. Companion back → Try again loads | pass | pass | `d-phone-42…44`, `-49`, `d-tablet-23` |
| P7 offline: the entry shows, and the browser re-shows the page it already had; Reload → "not connected" | pass | — | `d-phone-47`, `-48` |
| Local proxy: another app (adb shell) without the password → 407; the port changes each run | pass | — | `d-proxy-407.txt` |
| Background 11 min (18:20:49 → 18:31:58), same process: the page loads again on return (new request), no crash, no `E/flutter` | pass | — | `d-phone-50`, `d-token-and-crash-scan.txt` |
| Smoke W1 pairing ×3 (full, view, proto 6); W2/W3 Home P1/T1 + chat send (`ui_send "browser lane ping"` / `"Browser lane tablet"`); terminal `echo` + Return (`TERM input … b'\r'`); W4 files → README; W5 settings; W6/W7 in-app banner "Terminal 1 needs you" (`status t1 blocked`) | pass | pass | `d-smoke-*` |
| Release: `flutter build apk --release --target-platform android-arm64` (no split) → `com.zico.playdown.mobile` `versionCode` **1001000**; signed with the release key (`apksigner`: v2, CN=Playdown, SHA-256 `e454d730…6f74` = Tauri key; v3 not set by Gradle signing). `adb install -r` over 1002036 → `INSTALL_FAILED_VERSION_DOWNGRADE`, as expected. The APK also carries `armeabi-v7a` / `x86_64` plugin libraries without `libflutter.so` (bug BR-D7) | built | — | `d-release-build.txt` |

Open bugs (none fixed; FIX lane):

- **BR-D7 (medium, release packaging):** the arm64 release APK built without `--split-per-abi` still contains
  `lib/armeabi-v7a/` and `lib/x86_64/` (ML Kit barhopper, dartjni, camera utils) with no `libflutter.so` / `libapp.so`.
  A 32-bit-only ARM phone or an x86_64 device would install it, pick that ABI and fail at start. With the arm64 split
  such devices refused the install. Fix: `ndk { abiFilters += "arm64-v8a" }` in the release build type (or keep the
  split and pick a `versionCode`). Not shown live: both emulators are arm64-only.
- **BR-D1 (low):** "Clear cookies and data" clears cookies, storage and cache, but HTTP basic-auth answers stay
  cached in the WebView's network session. `/auth` loads without a sign-in until the app restarts, although the
  dialog says "You will be signed out of every site".
- **BR-D2 (low):** a dotted name with a port (`<host>.local:7499`, `nas.lan:8080`) gets `https://`. A plain-http
  server then shows a raw `net::ERR_SSL_PROTOCOL_ERROR`, and "Try http://" is hidden because the URL has a port
  (`browser_screen.dart:148`, `!u.hasPort`). The only way out is to retype it with `http://`.
- **BR-D3 (low):** WebView-level failures show a raw Chromium code (`net::ERR_UNSAFE_PORT` for `localhost:1`,
  `net::ERR_SSL_PROTOCOL_ERROR`) instead of a sentence.
- **BR-D4 (low):** text with a scheme and spaces (`https://example.complaydown tunnel test`) is opened as a URL with
  host `example.complaydown%20tunnel%20test`, not searched. The companion answers it as unreachable (502), so the
  page says "refused the connection" instead of "can't find".
- **BR-D5 (nit):** the lock / "Secure" stays in the address bar on the error page of an https address that never
  loaded (unknown name, not connected).
- **BR-D6 (nit):** a Google results tab is labelled with its full URL instead of the page title, in the tablet row
  and the phone sheet. The title is read only at page finish, and Google rewrites the URL (`&sei=`).
- Companion note (not an app bug): the companions from `5e008a7` and `ff56979` both report version 0.7.0, so T5
  says "Companion 0.7.0" next to "Update the companion". The tunnel commit could bump the companion version.

Not verified: the iOS simulator (iOS 17+ proxy, "This phone can't do that" below 17), a real phone, and basic
auth, self-signed and `mailto:` on the tablet. The
phone logcat covers only 18:20:49 onwards (it was cleared by mistake before the background check); the tablet
logcat covers the whole run.

State left: both emulators are running with the debug 1001000 app, paired to Office Mac (full) and Studio (view
only), both offline now. "Old Mac" was forgotten on both. The release `com.zico.playdown.mobile` 1002036 is untouched
on both. Rotation is back to 0. All fakes, the test server and the `5e008a7` worktree are stopped or removed, and
`tmp-fakes/bdev` is deleted. `tmp-fakes/tools` belongs to someone else and was left alone. Files edited: this
section, the `docs/OWNERSHIP.md` browser row, and the evidence in `docs/browser/device/`.

## Browser (BROWSER-1) merged into MAIN (2026-12-25, merger, no device)

The in-app browser (pages load over a paired computer's network through the companion's
`GET /tunnel`, proto 7, `worktrees/pdr-mob` commit `ff56979`) was built in `lanes/browser/{base,wip}`
and merged here. Feature description: FEATURE_MAP.md §2.10. Code only on MAIN: the live check on the
emulators is still to run (device lane). Nothing committed.

### Merge

`merge3.py merge lanes/browser/base lanes/browser/wip playdown-mobile`: 30 files applied, 0
conflicts (`pubspec.yaml` merged 3-way: MAIN's build number kept, the three `webview_flutter*`
packages added). No `.wip` file left. `GeneratedPluginRegistrant.java/.m`, `.flutter-plugins-dependencies`
and `pubspec.lock` deleted and regenerated by `flutter pub get` (identical to the lane's).

Merger changes on top of the lane:

- Version **1.1.0+1001000** (DECISIONS.md D-11, new rule: `major*1000000 + minor*1000 + patch`; debug /
  test builds no longer bump it; release APK `--target-platform android-arm64` without
  `--split-per-abi` → `versionCode` exactly 1001000). Debug APK checked: `versionCode` 1001000; iOS
  simulator app: `CFBundleVersion` 1001000.
- `test/features/browser/browser_test.dart`: 3 new cases (view-only device → "This device can only
  look"; companion proto 6 → "Update the companion"; proto 7 full access → the blank tab).
- Docs: DECISIONS.md D-11, FEATURE_MAP.md §2.10 BROWSER-1 + S-C14 + D-11 row, OWNERSHIP.md browser
  row, this section.

### Checks (evidence `docs/browser/merge/`)

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues (`flutter-analyze.txt`) |
| `flutter test` (full suite) | 1554 pass, 10 skipped (`flutter-test.txt`); 23 in `test/features/browser` (20 from the lane + 3 new) |
| `tool/compare_all.sh` | all 33 screens score the same as `docs/wave7/final/f-compare_all.txt` (`compare_all.txt`); no golden changed (the entry buttons show only when live) |
| `flutter build ios --simulator --debug` | OK (`build-ios-sim.txt`); built `Info.plist`: `CFBundleVersion` 1001000, `CFBundleShortVersionString` 1.1.0, `NSAppTransportSecurity` {`NSAllowsArbitraryLoadsInWebContent`, `NSAllowsLocalNetworking`} |
| `flutter build apk --debug` | OK, `com.zico.playdown.mobile.dev` `versionCode` 1001000 (`build-apk-debug.txt`) |

### Entry points and states

- P7 computer detail: globe "Browser" in the app bar (live, full access, not removed; shown offline
  too, the browser then waits up to 8 s for the link and says "<computer> is not connected").
- T5 detail header: tonal "Browser" button (live, online, full access).
- View-only device: the entry is hidden; a deep link shows "This device can only look" (the companion
  answers 403 anyway). Companion proto < 7: the entry shows, the screen says "Update the companion".
- WebView without proxy support (Android System WebView lacking PROXY_OVERRIDE, iOS < 17): "This
  phone can't do that"; no page is ever opened over the phone's own network.

### For the device lane

- Install: `versionCode` 1001000 is **lower** than the 1002036 release now on both emulators
  (`com.zico.playdown.mobile`); the `.dev` debug build is unaffected (last 1000035, lower). For the
  release id uninstall first or `adb install -r -d`. Keep the arm64 release build without
  `--split-per-abi` (D-11).
- Companion/fake from `worktrees/pdr-mob` (proto 7). Phone + tablet: open the browser from P7 and T5;
  `localhost:<port>` of a test server on the Mac loads (proves the tunnel, not the phone's network);
  a public https site loads with the lock; a name only the Mac's network resolves (a LAN name or a
  `.local`) works; a bad name → "can't find"; a closed port → "refused".
- Tabs: new tab, switch in the sheet (phone) / row (tablet), close, `target=_blank` link opens a tab;
  tabs come back after force-stop + start; back button goes back in the page, then leaves.
- Self-signed https → "Can't trust <host>" → Open anyway; HTTP basic auth → "Sign in to"; JS
  alert/confirm/prompt dialogs; `mailto:` hands off; Clear cookies and data signs out.
- Only through the computer: with the companion stopped a page fails ("not connected"), it never
  loads over the emulator's own network; another app hitting 127.0.0.1:<proxy port> without the
  password gets 407.
- View-only device (change access on the companion): the P7/T5 entry disappears; deep link shows
  the view-only message. Older companion (a proto 6 build, e.g. the companion from before
  `ff56979`): "Update the companion".
- Background ≥ 10 min, then back: pages reload; no crash, no `E/flutter`; no token in logcat.
- iOS simulator (iOS 17+): pages load through the proxy; on an iOS 16 simulator "This phone can't
  do that".

## Release (2026-12-25, device lane, release builder)

> Replaced by "Release (browser) 1.1.0 / versionCode 1001000" at the top. The 1002036 APK below was removed from
> `builds/all-features/`.

Version **1.1.0+1000036** (`pubspec.yaml` 1000035 → 1000036). No code changed. Built with
`flutter build apk --release --split-per-abi` (no `PD_LIVE`), arm64-v8a taken, `zipalign -p 4`, then `apksigner sign`
with the Tauri key (`~/.playdown-signing/playdown-release.jks`). Artifacts in `/Volumes/Projects/PLAYDOWN/builds/all-features/`
(README there: what each file is, install, rollback). Evidence: `docs/wave7/release/r-*`.

| Artifact | Version | Size | Check |
|---|---|---|---|
| `playdown-mobile-1.1.0-1000036-arm64-v8a.apk` | 1.1.0, `versionCode` **1002036** (split offset 2000 + 1000036) | 29,955,947 bytes | `apksigner verify`: v2 + v3, CN=Playdown, cert SHA-256 `e454d730722bf7b1fec6480b126aa61a6523fe74fe8f2ae6b9f5d82bef1e6f74` = Tauri 1.0.0 APK (`r-apksigner.txt`); `zipalign -c` OK; native code arm64-v8a only |
| `Playdown.app` (desktop, `worktrees/pd-mob`, `pnpm tauri build --bundles app`) | 0.37.0, arm64, ad-hoc signed | 8.8 MB | built with no error (`r-desktop-build.txt`); not installed |
| `playdown-remote` (companion, `worktrees/pdr-mob`, `cargo build --release`) | 0.7.0, arm64 | 3,883,488 bytes | built with no error (`r-companion-build.txt`); not installed |

| Check (emulator-5554 unless noted) | Result | Evidence |
|---|---|---|
| Setup: uninstall `com.zico.playdown.mobile` (the `.dev` build left alone), install Tauri 1.0.0 (`versionCode` 1000001), pair by code to a fresh fake "Release Mac" (`worktrees/pdr-mob` `fake_up.sh`, 10.0.2.2:7499), full access | done; Tauri lists Release Mac (Wi-Fi, Full access). Data root: `computers.json` (1 entry, token present), `app_webview/`, two WebView prefs | `r-01…04-tauri-*`, `r-migration-fs.txt` (BEFORE) |
| `adb install -r` of the signed release over it | Success, `versionCode` 1002036, `firstInstallTime` kept (an update, not a new install) | `r-install-r.txt` |
| First start | `MigrationReport(done, imported 1, already 0, lost 0, invalid 0, dropped [computers.json, app_webview, shared_prefs/WebViewChromiumPrefs.xml, shared_prefs/AwOriginVisitLoggerPrefs.xml])`. Opens on Sessions with live Release Mac sessions, Allow / Deny shown; Computers: "Release Mac · Connected · Wi-Fi · Full access", CPU / RAM live. No pairing screen | `r-05-flutter-first-start`, `r-06-flutter-computers`, `r-migration-logcat.txt` |
| Files after | `files/computers.json` holds Release Mac with a `sealed:` token; root `computers.json`, `app_webview/` and the two prefs files gone | `r-migration-fs.txt` (AFTER) |
| Companion side | still 1 paired device; no new pair request (only the original pid 1 asked + approved) | `r-companion-devices.txt` |
| Second start (force-stop + start) | no `migration:` line, still Connected; 0 FATAL / ANR / `E/flutter` | `r-07-second-start`, `r-migration-logcat.txt` |
| Fresh install (emulator-5556 tablet, old release uninstalled first) | opens on "Welcome to Playdown" / "Pair a computer" (normal build, no dev screen) | `r-08-fresh-install-tablet` |
| Token check (run token + device key) in both logcats, fake / companion / pair logs, evidence `.txt` | none | scan before cleanup |

**Result:** release build ready; signing cert matches the Tauri 1.0.0 APK; the live Tauri → Flutter upgrade keeps the
paired computer and connects without re-pairing.

Not verified: a real Android phone (emulators only), an upgrade from the Tauri app installed from a real
distribution channel, iOS (simulator only in wave 7; no device / TestFlight build, `ITSAppUsesNonExemptEncryption`
still unset), the desktop app and companion were built but not run (installing them on this Mac was out of bounds).
Note: future Android builds must keep the arm64 split or use a `versionCode` above 1002036, else Android refuses
them as a downgrade.

State left: both emulators running. emulator-5554: `com.zico.playdown.mobile` is the migrated release 1002036 with
"Release Mac" (offline now; the fake is stopped); the `.dev` debug app untouched. emulator-5556: fresh release
1002036 on Welcome (the earlier migrated 1000035 copy was uninstalled for the fresh-install check); `.dev` untouched.
Fake stopped, `tmp-fakes/rel` deleted. The user's Playdown and `~/.local/bin/playdown-remote` not touched. Nothing
committed.

## Wave 7 final re-test (2026-12-25, device lane)

Debug build **1.1.0+1000035** (`pubspec.yaml` 1000034 → 1000035 for the W7V-1 fix: Kotlin and Dart changed) and
release build 1.1.0+1000035. The release is signed with the Tauri key (`apksigner`: DN CN=Playdown, SHA-256
`e454d730…6f74`). This release build is the first time the W7V-1 Kotlin change was compiled; it built with no
error. Fresh fakes from `worktrees/pdr-mob`: "Tauri Mac" :7499 (REL-1), "Office Mac" :7500 (full) and "Studio" :7501
(view only); `stream off` on all three. Evidence: `docs/wave7/final/f-*`.

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues (`f-analyze.txt`) |
| `flutter test` (full suite) | 1531 pass, 10 skipped (`f-flutter-test.txt`): the 1524 from the acceptance plus 7 new W7V-1 cases |
| `tool/compare_all.sh` | the same as `docs/wave7/accept/a-compare_all.txt` (`f-compare_all.txt`); no golden changed |
| `flutter build apk --debug` / `--release` | OK, `versionCode` 1000035 (`f-build.txt`, `f-build-release.txt`, `f-apksigner.txt`) |
| Token check (3 run tokens + 6 device keys) in both logcats, fake / companion / pair logs, evidence `.txt` files | none, except in the companion's own `out.jsonl`, which holds the run link by design. 0 FATAL, 0 ANR, 0 `E/flutter` |

**Result:** W7V-1 is fixed on both devices. No new bug, no regression. Wave 7 passes with nothing open.

| Bug / check | Phone | Tablet | Evidence |
|---|---|---|---|
| W7V-1 setup: uninstall `com.zico.playdown.mobile`, install `playdown-mobile-1.0.0.apk`, pair "Tauri Mac" by code (phone full, tablet view only). Data root before the upgrade: `computers.json`, `app_webview/` (4.4 MB), `shared_prefs/{WebViewChromiumPrefs,AwOriginVisitLoggerPrefs}.xml` | done | done | `f-rel1-01…03-*`, `f-rel1-fs.txt` (BEFORE) |
| W7V-1: `adb install -r` the release APK and open it → `MigrationReport(done, imported 1, …, dropped [computers.json, app_webview, shared_prefs/WebViewChromiumPrefs.xml, shared_prefs/AwOriginVisitLoggerPrefs.xml])` | pass | pass | `f-rel1-logcat.txt` |
| W7V-1: after the upgrade, `app_webview/` is gone, `shared_prefs/` is empty, `computers.json` is gone from the data root. `files/` (the Flutter store, `computers.json` token `sealed:`, both `.db` files) and `app_flutter/` are kept | pass | pass | `f-rel1-fs.txt` (AFTER) |
| REL-1 after the fix: starts on Sessions and connects without pairing. Phone: Allow / Deny on Tauri Mac rows (full access). Tablet: T3 tabs for Tauri Mac (view only) | pass | pass | `f-rel1-04-flutter-first-start-*` |
| REL-1 second start (force-stop + start): no `migration:` line, still connected. The companion still lists 2 devices and got no new pair request | pass | pass | `f-rel1-05-second-start-*`, `f-rel1-logcat.txt` |
| Smoke (debug `.dev` 1000035, data cleared): pairing by deep link + Connect: Office Mac full, Studio view only | pass | pass | `f-phone-02-computers`, `f-tablet-01-home` |
| Smoke: Sessions show Allow / Deny only on the Office Mac row; Studio chat says "View only: answer on the computer." and no `ui_send` reached Studio | pass | (T1 has no Allow / Deny by design) | `f-phone-03-sessions`, `f-phone-06-studio-view` |
| Smoke: chat send (`ui_send "w7 final ping"` / `"w7 final tablet"`) | pass | pass | `f-phone-04-chat-sent`, `f-tablet-04-chat-sent` |
| Smoke: terminal `echo w7f` / `echo tabf` + Return reach the fake (`TERM input t3 … b'\r'` / `t1 … b'\r'`) | pass | pass | `f-phone-05-terminal`, `f-tablet-05-terminal` |
| Smoke wave 6: app in the background, `status t1 blocked` → "Needs you — proj · Office Mac" / "Terminal 1" plus the summary, "Watching 2 computers" | pass | — | `f-phone-07-shade`, dumpsys |

Notes (not bugs):
- `app_textures/` (8 KB, empty, made by the WebView/HWUI) stays in the data root. The bug and the fix only cover
  `app_webview/` and the two prefs files. It holds no data, so it was left alone.
- The empty `shared_prefs/` folder stays. This is correct: the fix deletes only the two named files.
- As the fixer wrote, a phone that already ran an earlier Flutter build (its `computers.json` is already gone) will not
  clean up the WebView data, because the drop step never runs again. This re-test used a fresh 1.0.0 install. Only
  phones that updated to a 1000034 test build are affected; no Flutter build has been released, so this is a test-build
  gap only.

State left: both emulators running. Phone: debug app in the background (Sessions); tablet: debug app on T3 (Office Mac
proj, Terminal 1). Both paired to Office Mac and Studio, now offline because the fakes are stopped. On both emulators
`com.zico.playdown.mobile` is the migrated Flutter **release** 1000035 with "Tauri Mac" (offline). All fakes are stopped and
`tmp-fakes/w7f` is deleted. The user's own `~/.local/bin/playdown-remote` was not touched. Edits: `pubspec.yaml` (1000035),
this section, `docs/OWNERSHIP.md`, evidence `docs/wave7/final/`. No code changed in this pass. Nothing committed.

## Wave 7 verification (2026-12-25, device lane, adversarial)

Debug build **1.1.0+1000034** (`pubspec.yaml` 1000033 → 1000034, D-11; no code changed) reinstalled on
emulator-5554 (phone) and emulator-5556 (tablet, landscape). Release build 1.1.0+1000034 signed with the Tauri
key (`apksigner`: DN CN=Playdown, SHA-256 `e454d730…6f74`, the same as `playdown-mobile-1.0.0.apk`). No fixer
reports and no bugs from the acceptance, so there was nothing to re-test. Fresh fakes from `worktrees/pdr-mob`:
"Tauri Mac" :7499, "Office Mac" :7500 (full), "Studio" :7501 (view only), "iOS Mac" :7502. Evidence:
`docs/wave7/verify/v-*`.

**Result:** Wave 7 passes. The REL-1 live migration, which the acceptance had left for the Release step, was run
here on both emulators and passes. One new low bug (W7V-1, not fixed: it needs a change in the migration code).
No regression.

| Check | Phone | Tablet | iOS simulator | Evidence |
|---|---|---|---|---|
| `flutter analyze`; `flutter test test/features/migration test/ios` | 0 issues; 69 pass | | | `v-analyze.txt`, `v-flutter-test-w7.txt` |
| **REL-1 live:** uninstall, install Tauri 1.0.0, pair by code, then `adb install -r` of the Flutter release APK. Tauri files were at the data root (`computers.json`, `prefs.json`; `files/` had no Tauri data) | pass: `MigrationReport(done, imported 1, …, prefs, dropped [computers.json, prefs.json])`. Starts on Sessions and connects without pairing (Allow / Deny shown, full access). `files/computers.json` token `sealed:`. Root files gone. The companion still has 1 device and got no new pair request | pass, view only: `imported 1, dropped [computers.json]` (no `prefs.json`, because Tauri never wrote one). Sessions listed with no Allow / Deny | — | `v-rel1-01…10`, `v-rel1-logcat.txt` |
| REL-1 prefs: Tauri Finished off, lock-screen details on, keep connected on → Flutter Settings | pass (Finished off, Details on the lock screen on, Keep connected on, "1 of 1 computer connected now") | — | — | `v-rel1-06-tauri-prefs-set`, `v-rel1-08-flutter-settings` |
| REL-1 second start: no migration line, computer still listed | pass | — | — | `v-rel1-09-second-start` |
| REL-1 outage on the migrated app: companion SIGSTOP for 50 s, then CONT | back and live after CONT. The offline line does not show within 50 s; the known threshold is about 64 s (wave 1 PAIR-4) | same | — | `v-rel1-11/12-*` |
| Notification channels: Tauri `alerts` / `watching` = Flutter ids, no stale channel | pass (code compare) | | | — |
| Debug reinstall over the old data (fakes gone): computers show offline; a new computer on the old port gives "Removed from Office Mac" (the token was refused; same as Tauri) | pass | pass | — | `v-emulator-5554-reinstall`, `v-emulator-5556-reinstall` |
| Pairing by deep link + Connect: Office Mac full, Studio view only | pass | pass | — | `v-emulator-5556-02-home` |
| View only (phone): no Allow / Deny on Studio rows; chat card says "View only: answer on the computer."; the composer takes no text, and no `ui_send` reached the fake | pass | (T1 has no Allow / Deny by design, SESS-3) | — | `v-phone-03`, `v-phone-04`, `v-phone-05` |
| Full access: chat send (`ui_send "w7 verify ping"`, echo turn shown); terminal `echo w7v` + Return reach t3, output shown | pass | — | — | `v-phone-06`, `v-phone-07-terminal` |
| Outage: Office Mac companion + fake killed → "Office Mac is offline.", Studio stays; restarted on the same folder/port → back without pairing, Allow / Deny back | pass | pass | — | `v-emulator-*-08-office-offline`, `v-emulator-*-09-office-back` |
| Wave 6 sanity: in the background, `status t1 blocked` → "Needs you — proj · Office Mac / Terminal 1", summary, "Watching 2 computers" | pass | — | — | dumpsys |
| REL-2 iOS: `flutter build ios --simulator --debug` (CFBundleVersion 1000034, MinimumOSVersion 14.0) | — | — | pass | `v-build-ios-sim.txt` |
| REL-2 iOS: `playdown://pair?…` through `simctl openurl` opens Add a computer with address, code and "iPhone 17" filled in | — | — | pass | `v-ios-01-launch`, `v-ios-02-deeplink` |
| REL-2 iOS view only (driver in a throw-away copy, `--no-uninstall`): "Paired with iOS Mac", view only; Allow 0 / Deny 0; chat note present; composer `enabled=false`; no `ui_send` on the fake | — | — | pass | `v-ios-03…05`, `v-ios-viewonly-log.txt`, `v-ios-driver.dart.txt` |
| REL-2 iOS Keychain: the normal build installed over it (data kept) and relaunched opens Sessions with iOS Mac connected, still view only; `computers.json` token is `sealed:` | — | — | pass | `v-ios-06-relaunch-keychain` |
| Token check (4 run tokens + 8 device keys) in both logcats, release logcats, fake / companion / pair logs, iOS test output and console | none; 0 FATAL, 0 ANR, 0 `E/flutter` | | | scan before cleanup |

Bugs:
- **W7V-1 (low, open, owner W7-A):** after REL-1 the Tauri WebView data stays in the app folder forever:
  `app_webview/` (4.4 MB on the phone) and `shared_prefs/WebViewChromiumPrefs.xml` and `AwOriginVisitLoggerPrefs.xml`. The
  Flutter app never uses a WebView, so this is dead disk space and old localStorage (recent folders, device
  name). Expected: the migration's drop step also deletes `app_webview/` and the two WebView prefs files, best
  effort, once the computers are moved (`TauriMigrationChannel.drop` +
  `lib/features/migration/migration.dart` `_present`).

Notes:
- The acceptance's "Allow and Deny only on full-access rows, pass on both" overstated the tablet: T1 cards never
  have Allow / Deny (FEATURE_MAP SESS-3, "T1 has none"). The behaviour is right; the claim only applies to the
  phone.
- Release build warning: "Expected to find fonts for CupertinoIcons". `lib/` does not use `CupertinoIcons`, so
  nothing is affected.
- `flutter test integration_test` uninstalls the app by default on iOS, which wipes the store but not the
  Keychain. Use `--no-uninstall` for persistence checks. A fresh install after that starts on Welcome (correct:
  the store is empty).
- `ITSAppUsesNonExemptEncryption` is still not set (user decision before TestFlight).

State left: both emulators running. Phone: debug app on Sessions. Tablet: debug app on Home. Both paired to Office
Mac and Studio, now offline because the fakes are stopped. On both emulators `com.zico.playdown.mobile` is now
the migrated Flutter **release** 1000034, force-stopped, with "Tauri Mac" (offline). iOS simulator shut down;
it has the debug app with "iOS Mac". All fakes, helpers and the watcher are stopped; `tmp-fakes/w7v` is deleted
(including the iOS copy). The user's own `~/.local/bin/playdown-remote` and the other agents' fake
(`/private/tmp/pdr-br`) and emulator-5560 were not touched. Edits: `pubspec.yaml` (1000034), this section,
`docs/OWNERSHIP.md`, evidence `docs/wave7/verify/`. No code changed. Nothing committed.

## Wave 7 acceptance (2026-12-25, device lane)

Debug build **1.1.0+1000033** (`pubspec.yaml` 1000032 → 1000033: Kotlin, Gradle and Swift changed in the
wave 7 merge), installed on emulator-5554 (phone) and emulator-5556 (tablet, landscape). App data
cleared, `POST_NOTIFICATIONS` granted, pairing redone on both (deep link + Connect + `pair_auto.sh`).
Fresh fakes from `worktrees/pdr-mob` (the companion binary was already newer than its Rust sources):
"Office Mac" :7499 (full), "Studio" :7500 (view only), "Old Mac" :7501 (full); "iOS Mac" :7502 (full) for
the simulator; `stream off` on all of them. Evidence: `docs/wave7/accept/a-*`.

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues (`a-analyze.txt`) |
| `flutter test` (full suite) | 1524 pass, 10 skipped (`a-flutter-test.txt`), the same as the merge run |
| `tool/compare_all.sh` | identical to `docs/wave7/wire/merge-compare_all.txt` (`a-compare_all.txt`); no golden changed |
| `flutter build apk --debug` | OK, `versionCode` 1000033 (`a-build.txt`) |
| `flutter build ios --simulator --debug` | OK after the deployment target change (`a-build-ios-sim.txt`); built `Info.plist`: `MinimumOSVersion` 14.0, `CFBundleName` Playdown, `CFBundleVersion` 1000033, camera / local network / microphone / speech / photos texts present; deployment target 14.0 on all 3 configurations |
| RunnerTests (`xcodebuild test`, iPhone 17 simulator, iOS 26.5) | 5 / 5 pass (`a-ios-runnertests.txt`) |
| Token check (4 run tokens + 10 device keys) in both logcats, fake / companion / pair logs, iOS test output | none; 0 FATAL, 0 ANR, 0 `E/flutter` |

**Result:** Wave 7 is accepted on the devices. REL-2 passes on the iOS simulator; REL-1 behaves correctly on
the debug build (no Tauri data, so no migration). The live REL-1 check runs in the Release step. No new
bug, no regression.

| Check | Phone | Tablet | iOS simulator | Evidence |
|---|---|---|---|---|
| REL-1 on the debug `.dev` build: fresh start opens P0, no `migration:` line in logcat (`pd/migration` reads null → outcome nothing) | pass | pass | — | `a-phone-launch`, `a-tablet-launch` |
| REL-1 live (Tauri 1.0.0 APK → Flutter release APK) | deferred to the Release step (needs release signing) | | | — |
| REL-2 iOS: pair by code to 127.0.0.1:7502 ("Paired with iOS Mac", full access), computer card connected | — | — | pass | `a-ios-03-pair-filled`, `a-ios-04-paired`, `a-ios-05-after-pair` |
| REL-2 iOS: chat send → `UI ui_send … "ios smoke ping"` on the fake, echo turn shown | — | — | pass | `a-ios-06-chat-sent`, `a-fake-inputs.txt` |
| REL-2 iOS: terminal input `echo ios` + Return + keys-row tab → `TERM input t3 b'echo ios'`, `b'\r'`, `b'\t'`; output shown | — | — | pass | `a-ios-07-terminal-open`, `a-ios-08-terminal-typed` |
| REL-2 iOS: Settings has no "Open battery settings" and no "Wallpaper colours"; "On iPhone, alerts show only while Playdown is open"; About "Playdown 1.1.0 · Build 1000033" | — | — | pass | `a-ios-10-settings`, `a-ios-11-settings-about` |
| Smoke wave 1: pairing ×3 (Office Mac full, Studio view, Old Mac full) | pass | pass | — | `a-phone-pair-filled`, `a-phone-after-pair3`, `a-tablet-after-pair3` |
| Smoke wave 2: Home / Sessions lists (Needs you 6, Allow / Deny only on full-access rows) | pass | pass | — | `a-smoke-home-phone`, `a-smoke-home-tablet` |
| Smoke wave 3: chat send (`UI ui_send … "w7 acceptance ping"` / `"w7 tablet ping"`, echo turn) | pass | pass | — | `a-smoke-chat-sent-phone`, `a-smoke-chat-tablet` |
| Smoke wave 3: terminal (`echo w7` / `tab w7` + Return reach t3, output shown) | pass | pass | — | `a-smoke-terminal-phone`, `a-smoke-terminal-tablet` |
| Smoke wave 4: files (proj2 README opens; tablet file tree) | pass | pass | — | `a-smoke-files-phone`, `a-smoke-files-tablet` |
| Smoke wave 5: meters (CPU / RAM / Claude limits / top processes) and settings ("3 of 3 computers connected now", About "Build 1000033") | pass | pass ("Staying connected 3 of 3") | — | `a-smoke-meters-phone`, `a-smoke-settings-phone`, `a-smoke-settings-tablet` |
| Smoke wave 6: `status t2 working → done` → "build finished · Office Mac · proj" banner; background `status t1 blocked` → "Needs you — proj · Office Mac / Terminal 1" in the shade, "Watching 3 computers"; tap → P4 Terminal 1, Back → Sessions | pass | — | — | `a-smoke-notif1-finished-phone`, `a-smoke-notif3-shade-phone`, `a-smoke-notif3-tap-p4-phone` |

Notes (not bugs):
- The iOS simulator was driven by a throwaway `integration_test` driver in a copy of the app under
  `tmp-fakes/` (the Mac display was asleep, so no clicks on the Simulator window were possible). The copy,
  not MAIN, got the `integration_test` dev dependency; the driver is kept as `a-ios-smoke-driver.dart.txt`.
  It runs the real app (`main()`), real platform channels, the Keychain and a real socket to the fake.
- The iOS simulator still had an "iOS Mac" pairing from the W7-B unit run; the app was uninstalled first so
  the smoke started on P0.
- `ITSAppUsesNonExemptEncryption` is still not set (user decision before the first TestFlight upload).

State left: both emulators running; phone on Sessions, tablet on Settings; keep-connected on for all three on
both. iOS simulator shut down. Fakes stopped, `tmp-fakes/w7a` deleted (the user's own
`~/.local/bin/playdown-remote` and another agent's fake under `/private/tmp/pdr-br` were not touched). Edits:
`pubspec.yaml` (1000033), this section, `docs/OWNERSHIP.md`, evidence `docs/wave7/accept/`. No code changed.
Nothing committed.

## Wave 7: release (2026-12-25), wiring only

Units W7-A (migration from the Tauri app, REL-1) and W7-B (iOS minimum, REL-2) are wired (prep
lane, `lanes/w7/wip`, to be merged with `tools/merge3.py`). Code only: the live REL-1 check
(Tauri 1.0.0 APK → Flutter release APK) and the iOS simulator smoke are still to run (device
lane). Nothing is committed.

### Checks

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues (prep copy) |
| `flutter test` | 1490 pass, 10 skipped (wave 6 main 1421 + 26 W7-A + 43 W7-B; `docs/wave7/wire/flutter-test.txt`) |
| `tool/compare_all.sh` | all 33 screens score the same as wave 6 (`docs/wave7/wire/compare_all.txt`); no golden changed |
| `flutter build ios --simulator --debug` | OK (`docs/wave7/wire/build-ios-sim.txt`); built app: `MinimumOSVersion` 14.0, `CFBundleName` Playdown. Before the patch it failed (file_picker needs iOS 14). |
| `xcodebuild build-for-testing` (RunnerTests, generic simulator) | TEST BUILD SUCCEEDED (not run: needs a booted simulator) |
| `gradlew :app:signingReport` | release = `~/.playdown-signing/playdown-release.jks`, alias `playdown`, SHA-256 `E4:54:D7:30:…:6F:74`, the same certificate as `playdown-mobile-1.0.0.apk` (Tauri, CN=Playdown); debug unchanged |

### Merge into MAIN (merger, no device)

`merge3.py merge lanes/w7/base lanes/w7/wip playdown-mobile`: 56 files applied, 1 conflict (this
file: the wave 6 device-lane sections on main and this section from the prep lane, both kept, wave 7
on top). Empty `native_wip/` and `test_wip/` folders removed. Checks on MAIN after the merge:

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test` (full suite) | 1524 pass, 10 skipped (`docs/wave7/wire/merge-flutter-test.txt`) = wave 6 final 1440 + 69 (new `test/features/migration`, `test/ios`) + 15 (new W7-B cases in 6 existing test files) |
| `tool/compare_all.sh` | all 33 screens score the same as `docs/wave6/final/f-compare_all.txt` (`docs/wave7/wire/merge-compare_all.txt`); no golden changed |

The wave 6 fixer changes on MAIN (W6D-1…3, W6V-1…3) and the W7 changes touch different files, so no
code conflict. Build number on MAIN stays 1.1.0+1000032 (device lane bumps it).

### Wiring

- `analysis_options.yaml`: the wave 6/7 exclude block is gone (no work-in-progress folder is left;
  `test_wip/` and `native_wip/` are deleted).
- W7-A:
  - `android/.../migration/TauriMigrationChannel.kt` (`pd/migration`). Registered in
    `PdEngine.obtain` next to `PdAlertsChannel` (engine-bound, as W6-B's note suggests) and
    disposed with the engine, instead of `MainActivity.configureFlutterEngine`. Dart starts after
    the engine is set up, so the channel is there for the first `read`.
  - `main.dart`: `runTauriMigrationAtStart(store, platform, prefs)` after the prefs open and before
    the `ProviderContainer`; `migrationReportProvider` overridden with the result. The start route
    is worked out after it, so a migrated user starts on P1. The optional "Moved N computers"
    snackbar is not wired (the design does not draw it).
  - Tests: `test/features/migration/migration_test.dart`.
- W7-B:
  - `ios/Runner/AppDelegate.swift` (Keychain vault, `pd/platform` + `pd/alerts` + `pd/migration`
    answers, 30 s background grace) and `ios/RunnerTests/RunnerTests.swift` replaced.
  - `IPHONEOS_DEPLOYMENT_TARGET` 13.0 → 14.0 on the 3 configurations.
  - `Info.plist`: `CFBundleName` = Playdown. `ITSAppUsesNonExemptEncryption` is **not** set yet:
    the unit report asks to confirm export compliance with the user first (standard TLS +
    CryptoKit AES-GCM only). `test/ios/ios_project_test.dart` prints a note until it is set.
  - Tests: `test/ios/**` (paths `test_wip/W7-B/` → `test/ios/`).
- Integrator post-step (FEATURE_MAP §5 wave 7):
  - Signing: `android/app/build.gradle.kts` signs release with the Tauri key read from
    `PLAYDOWN_SIGNING_DIR` (default `~/.playdown-signing`: `playdown-release.jks` + `pass`; nothing
    copied into the project). Without the key the release falls back to the debug key with a
    Gradle warning.
  - Application id: release `com.zico.playdown.mobile` (unchanged; debug keeps `.dev`).
  - Version: unchanged by the prep lane (it had 1.1.0+1000028); MAIN is 1.1.0+1000032 after the wave 6
    device-lane passes. The device lane bumps the build number (D-11).
- No package, permission or manifest change (W7-A needs none; W7-B adds no Info.plist usage text).

### For the device lane

- Kotlin and Gradle changed: fresh APK, bump the build number (D-11). Smoke on both emulators
  (debug `.dev` build: `pd/migration` reads `null` → no migration, nothing else changes).
- REL-1 live: uninstall `com.zico.playdown.mobile`, install `playdown-mobile-1.0.0.apk`, pair L0,
  `adb shell run-as com.zico.playdown.mobile find . -name computers.json` (expect it at the data
  root), then `flutter build apk --release` and install over it (`apksigner verify --print-certs`
  must show SHA-256 `e454d730…6f74`). Expect: the computer is listed and connects without pairing;
  no `computers.json` / `prefs.json` at the data root; `files/computers.json` holds `sealed:`;
  logcat `migration: MigrationReport(done, imported 1, …)` and no token.
- iOS: run the app on a simulator (pair to a fake on 127.0.0.1, chat, terminal); optionally run
  RunnerTests there.
- User decision: `ITSAppUsesNonExemptEncryption` = false before the first TestFlight upload.

## Wave 6 final re-test (2026-12-25, device lane)

Debug build **1.1.0+1000032** (`pubspec.yaml` 1000031 → 1000032 for the W6V-2 / W6V-3 fixes), installed
on emulator-5554 (phone) and emulator-5556 (tablet, landscape). App data cleared, `POST_NOTIFICATIONS`
granted, pairing redone on both (deep link + Connect + `pair_auto.sh`). Fresh fakes from
`worktrees/pdr-mob`: "Office Mac" :7499 (full), "Studio" :7500 (view only), "Old Mac" :7501 (full);
`stream off` on all three. Evidence: `docs/wave6/final/f-*`.

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues (`f-analyze.txt`) |
| `flutter test` (full suite) | 1440 pass, 10 skipped (`f-flutter-test.txt`) = 1433 + W6V-1 (1) + W6V-2 (4) + W6V-3 (2) |
| `tool/compare_all.sh` | all screens score the same as `docs/wave6/wire/compare_all.txt` (`f-compare_all.txt`); no golden changed |
| `flutter build apk --debug` | OK (`f-build.txt`) |
| Token check (3 run tokens + 6 device keys) in both logcats, fake / companion / pair logs | none; 0 FATAL, 0 ANR, 0 `E/flutter` |

**Result:** W6V-2 and W6V-3 are fixed live on both devices. No new bug. Wave 6 is accepted with nothing
open.

| Bug / check | Phone | Tablet | Evidence |
|---|---|---|---|
| W6V-2: app on T3 (Office Mac proj3), `status t1 idle`, Home, `status t1 blocked` 1 s later. Events log: paused 15:46:50.43, stopped 15:46:52.57, so the alert came in while `inactive` → "Needs you — proj · Office Mac / Terminal 1" posted; reopen → no toast | — | pass | `f-w6v2-tablet-before-home-t3`, `f-w6v2-tablet-1s-posted-shade`, `f-w6v2-tablet-1s-reopen-no-toast` |
| W6V-2: again at +0.55 s (Old Mac t1; stop came 2.2 s after pause) → posted; at +1.26 s (Office Mac t2) and +3 s (Studio t2), after the stop → posted; reopen → no toast | — | pass | dumpsys |
| W6V-2: the notification posted from the unseen toast is cancelled when the session leaves `blocked` (`status t1 idle` on Office Mac) | — | pass | dumpsys |
| W6V-2: shade pulled down while the app is open, `status t2 blocked` (Old Mac), shade closed → only the "build needs you" banner, no notification; Home afterwards (banner seen) → still no post | pass | — | `f-w6v2-phone-shade-then-toast` |
| W6V-3: one banner (no pill): node "build needs you\nOld Mac · proj" = [21,144][1059,307] (was [0,0][1080,2400]) | pass | — | `f-w6v3-phone-one-banner-dump.xml` |
| W6V-3: two banners → banner [21,144][1059,307] + pill "+1 more · build needs you" [314,422][766,501]; tap the pill → both card-sized; ✕ closes the top one, the one left stays card-sized; swipe up closes it; a tap on a session row outside the card opens P4 | pass | — | `f-w6v3-phone-two-banners-pill`, `f-w6v3-phone-expanded` |
| W6V-3: one toast: node [1816,76][2536,200] (360 dp wide, right 12, top 38); two toasts each card-sized; a tap on a folder tab outside the toast still switches folder | — | pass | `f-w6v3-tablet-one-toast`, `f-w6v3-tablet-one-toast-dump.xml` |
| Smoke NOTIF-1: `status t2 working` → `done` → "build finished · Office Mac · proj" banner, gone after 4 s | pass | — | `f-smoke-notif1-finished-phone` |
| Smoke NOTIF-3: background, `status t1 blocked` → shade "Needs you — proj · Office Mac / Terminal 1"; tap → P4 Office Mac t1, Back → Sessions | pass | — | `f-smoke-notif3-shade-phone`, `f-smoke-notif3-tap-p4-phone` |
| Smoke NOTIF-3: c1 working → blocked in background → "Bash: pnpm test" with Allow / Deny; Allow → `UI ui_allow req=p2`, notification gone | pass | — | `f-smoke-notif3-allow-deny-phone` |
| Smoke NOTIF-4 / SET-2: "Watching 3 computers"; P9 "3 of 3 computers connected now"; About "Playdown 1.1.0 · Build 1000032" | pass | "Watching 3" | `f-smoke-set2-p9-phone` |
| Smoke: pairing ×3 on both; T3 folder tabs; terminal input on the tablet (`TERM input t1 … b'\r'`) | pass | pass | `f-smoke-terminal-tablet` |

Notes (not bugs):
- At +3 s the tablet had already stopped the activity (stop 1.2 s after pause on that try), so that
  try went through the normal background path; the 1 s and 0.55 s tries are the ones inside the
  `inactive` window.
- A toast that was seen (the app went back to `resumed`) and is left unanswered is not posted when
  the app later goes to the background; this is the intended behaviour of the fix.
- A notification stays in the shade after the app is reopened (it is cancelled by a tap, an answer, or
  the session leaving `blocked`), as before.

State left: both emulators running; phone on P9, tablet on T3 (Office Mac proj, Terminal 1); keep-connected
on for all three on both. Fakes stopped, `tmp-fakes/w6f` deleted (the user's own
`~/.local/bin/playdown-remote` process was not touched). Edits: `pubspec.yaml` (1000032), this section,
`docs/OWNERSHIP.md`, evidence `docs/wave6/final/`. No code changed in this pass. Nothing committed.

## Wave 6 verification after the fixers (2026-12-25, device lane, adversarial)

Debug build **1.1.0+1000031** (`pubspec.yaml` 1000029 → 1000030 for the fixers' code, → 1000031 for the
W6V-1 inline fix), installed on emulator-5554 (phone) and emulator-5556 (tablet, landscape). App data
cleared, pairing redone on both (deep link + Connect + `pair_auto.sh`), `POST_NOTIFICATIONS` granted.
Fresh fakes from `worktrees/pdr-mob` (companion binary newer than every source): "Office Mac" :7499
(full), "Studio" :7500 (view only), "Old Mac" :7501 (full); `stream off` on all three. Evidence:
`docs/wave6/verify/v-*`.

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues (`docs/wave6/verify/v-analyze.txt`) |
| `flutter test` (full suite, build 1000030 code) | 1433 pass, 10 skipped (`v-flutter-test.txt`) = 1421 + W6D-1 (1) + W6D-2 (4) + W6D-3 (7). Plus the W6V-1 case: grouping test 8/8 |
| `flutter build apk --debug` | OK (`v-build.txt`) |
| Token check (3 run tokens + 6 device keys) in both logcats, fake / companion / pair logs | none, except each companion's own ready line in `out.jsonl`; 0 FATAL, 0 Flutter errors, 0 ANR |

**Fixed bugs, re-tested live**

| Bug | Check | Result | Evidence |
|---|---|---|---|
| W6D-2 | Phone warm: tap "Needs you — proj · Office Mac" → P4 t1; Android Back → Sessions; Back again → launcher | pass | `v-w6d3-tap-alert-p4-phone`, `v-w6d2-back-to-p1-phone` |
| W6D-2 | Phone sitting on Computers, tap the t2 alert → P4 build; Back → Sessions (not Computers) | pass | — |
| W6D-2 | Phone cold (process killed, notification kept): tap → P4 (first frame +5.5 s on 1000031, +14 s on a loaded emulator before), Back → Sessions, service back | pass | `v-w6d2-cold-p4-phone`, `v-w6d2-cold-back-p1-phone`, `v-notif3-cold-start-new-build-phone` |
| W6D-2 | Tablet tap → folder proj, Terminal 1 tab active (go kept); Studio (view only) proj2 likewise | pass | `v-w6d2-tablet-tap-folder-tab`, `v-notif3-tablet-studio-proj2-tab` |
| W6D-3 | One alert with keep-connected on: alert group `…ALERTS`, summary hidden by Android (alert shows alone), "Watching" in `…WATCHING` under Silent; no `ranker_group` | pass, phone and tablet | `v-w6d3-shade-one-alert-phone`, `v-w6d3-shade-tablet`, `v-w6d3-shade-single-phone` |
| W6D-3 | Three alerts (2 needs you + 1 finished): one bundle with 3 rows; tap the collapsed group → P4 Studio t1 (newest needs-you), summary drops it; expanded group: tap the Finished row → P4 Studio c2 (`UI_ATTACH c2`) | pass | `v-w6d3-shade-three-alerts-phone`, `v-w6d3-tap-collapsed-group-phone`, `v-w6d3-shade-expanded-group-phone` |
| W6D-3 | Tap the last alert → summary gone; Clear all → summary gone; `status t3 idle` → alert and summary gone | pass | dumpsys |
| W6D-3 | Lock screen, temporary PIN + Android hide-sensitive: only "Playdown · 1 needs you · 1 finished", no names (PIN removed, setting back to 1 afterwards) | pass after W6V-1 | `v-w6d3-lockscreen-hidden-phone` (shot before the fix: "1 need you") |
| W6D-3 | Allow / Deny still there for full access (Deny → `ui_deny req=p2`, Allow → `ui_allow req=p3`), absent for Studio (view only); stale sweep: none left after the reinstall | pass | `v-notif3-office-c1-actions-phone`, `v-notif3-allow-deny-new-build-phone` |
| W6D-3 | Swipe one alert away (summary update via `ACTION_DISMISSED`) | **not checked**: adb swipes in the shade did not dismiss on this emulator | — |

**Adversarial re-runs (Wave 6 features vs FEATURE_MAP §2.8 and the mockup)**

| Check | Phone | Tablet | Evidence |
|---|---|---|---|
| NOTIF-1 `c2` working → done → one Finished; again within 30 s → none; after 30 s → one | pass | — | dumpsys |
| NOTIF-2 W6D-1 + W6D-2 together: P4 t1 opened from a notification (pushed), t1 blocked again → no banner; t2 blocked → banner over P4; banner tap → P4 build, Back → Sessions | pass | — | `v-w6d1-no-banner-notif-opened-p4-phone`, `v-notif2-banner-over-p4-phone` |
| NOTIF-2 two banners → "+1 more · Terminal 1 needs you"; tap the pill → both; swipe up closes one (MK P1b); taps pass under a banner | pass | — | `v-notif2-phone-two-banners`, `v-notif2-phone-more-expanded`, `v-w6v3-banner-after-swipe` |
| NOTIF-2 tablet 4 alerts → 3 toasts; swipe right closes, the 4th moves in; tap a Studio toast → Studio proj, build tab active; view-only `esc` sends nothing | — | pass | `v-notif2-tablet-4alerts-toasts`, `v-notif2-tablet-toast-tap-studio-viewonly` |
| Outage: Studio companion stopped with its c1 alert in the shade, c1 answered meanwhile, companion restarted → alert withdrawn 5–10 s after reconnect | pass | — | dumpsys |
| NOTIF-4 Old Mac keep-connected off (P7 ⋮) → "Watching 2 computers"; its socket closes 34 s after Home, others stay; on again → "Watching 3" | pass | — | `v-notif4-p7-menu-phone` |
| NOTIF-4 global switch off → service and "Watching" gone; on → back | pass | — | dumpsys |
| NOTIF-4 screen off + `deviceidle force-idle` 10 min 20 s (deep IDLE): same pid, all sockets open, Office t2 / Old Mac t1 (and Studio t1/t2 sent during the idle) posted at once | pass | — | dumpsys |
| SET-2 "3 of 3" → Old Mac companion stopped → "2 of 3" → restarted → "3 of 3" within 8 s; Open battery settings (both lines of the link) → Android settings; About "Playdown 1.1.0 · Build 1000030" (checked on 1000030) | pass | — | `v-set2-p9-phone`, `v-set2-2of3-phone`, `v-set2-battery-settings-phone` |

Inline fix:
- **W6V-1 (low, fixed)** The alerts summary read "1 need you · 1 finished" in the shade header and on the
  lock screen. `PdAlerts.summaryText` now says "1 needs you · N finished" ("2 need you · …" unchanged);
  case added to `test/features/alerts/platform/android_notification_grouping_test.dart`. Live on 1000031:
  "1 needs you · 1 finished".

Open bugs:
- **W6V-2 (low, tablet)** An alert that arrives while the app is going to the background (about 1–3 s
  after Home, while the activity is still STOPPING and Flutter is `inactive`) becomes an in-app toast and
  is never posted; the user sees it only on return. Reproduced twice (Studio t2 at 3 s, Old Mac t1 at
  1 s; `v-bug-tablet-alert-after-home-toast`); the phone posted the same case. This is the "toast on
  resume" note of the acceptance run below. `lib/features/alerts/data/alert_center.dart` (`_deliver`
  treats `inactive` as foreground) / `alerts_providers.dart`.
- **W6V-3 (low, a11y)** Phone: with a single banner left (first banner, or after the others were
  closed) its accessibility node spans the whole screen ([0,0][1080,2400]); with two banners plus the
  pill the bounds are right. Touches still pass under it; TalkBack would focus the whole screen as the
  banner. `lib/features/alerts/ui/phone_banners.dart` / `alerts_overlay.dart`.

Notes (not bugs):
- The first snapshot after a reconnect is a baseline (Tauri rule), so a change that lands during a
  reconnect (once: the phone socket dropped right after the lock-screen check) gives no alert.
- "Watching N computers" counts kept computers, not connected ones (Studio down → still "Watching 3").
- After Allow from a notification, no Finished follows when the chat ends within 30 s (per-session cooldown).
- Earlier text not from wave 6: P7 / Computers cards say "2 needs you" (mockup only shows "1 needs you").

State left: both emulators running; phone keep-connected on for all three, lock-screen details off,
hide-sensitive back to 1, temporary PIN removed (no screen lock). Fakes stopped, `tmp-fakes/w6v` deleted,
`tmp-fakes/tools/ui.py` evidence path set back. Edits: `pubspec.yaml` (1000031), `PdAlerts.kt`
(`summaryText`), the grouping test, this section, `docs/OWNERSHIP.md`, evidence `docs/wave6/verify/`.
Nothing committed.

## Wave 6 acceptance on the emulators (2026-12-25, device lane)

Debug build 1.1.0+1000029 (`pubspec.yaml` bumped from 1000028), installed on emulator-5554 (phone) and
emulator-5556 (tablet, landscape). App data was cleared, pairing redone (notifications allowed at P0 on
both). Fakes from `/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob` (companion rebuilt, latest fake
bridge): "Office Mac" :7499 (full), "Studio" :7500 (view only), "Old Mac" :7501 (full), each paired on
both devices. Evidence: `docs/wave6/w6-*`.

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues (`docs/wave6/w6-analyze.txt`) |
| `flutter test` (full suite) | 1421 pass, 10 skipped (`docs/wave6/w6-flutter-test.txt`), run after the inline fix; plus the new regression test (overlay_test 11/11, fails without the fix) = 1422 |
| `tool/compare_all.sh` | not re-run: the only lib change is the route listener in `alerts_overlay.dart` (no screen pixels); goldens pass in the full suite |
| `flutter build apk --debug` | OK (`docs/wave6/w6-build.txt`) |
| Token check: 3 run tokens + 6 device keys in logcat (both devices), fake and companion logs | none (only the companions' own ready line in `out.jsonl`); no crash, no Flutter error |

**Result:** NOTIF-1…4 and SET-2 pass on the phone, including cold start from a notification, after one
inline fix (W6D-1). Two low bugs are open (W6D-2, W6D-3). Wave 6 is accepted.

| Check | Phone | Tablet | Evidence |
|---|---|---|---|
| NOTIF-1 `status t2 done` (from working) → one "build finished · Office Mac · proj"; working → done again within 30 s → none | pass | toast | `w6-notif1-finished-banner-phone`, `w6-notif2-finished-toast-tablet` |
| NOTIF-2 on P6, `status t1 blocked` on Studio → "Terminal 1 needs you · Studio · proj" (no preview: the fake gives terminals no `pv`); touches pass under it; tap → P4 Studio t1, banner gone | pass | toast, Home badge 6 → 7 | `w6-notif2-needsyou-banner-phone`, `w6-notif2-banner-tap-p4-phone`, `w6-notif2-needsyou-toast-tablet` |
| NOTIF-2 no banner for the session on screen | **fail → fixed inline (W6D-1)**, pass on the rebuilt APK (P4 opened from a P1 row) | pass (active tab) | `w6-bug-banner-onscreen-session-phone`, `w6-notif2-no-banner-onscreen-phone` |
| NOTIF-2 c1 banner (Allow Bash `pnpm test`), Allow on the tablet → phone banner replaced by "finished"; "+N more" pill | pass | — | `w6-notif2-after-allow-elsewhere-phone` |
| NOTIF-2 tablet 4 alerts → 3 toasts; swipe right closes, the next one moves in | — | pass | `w6-notif2-tablet-max3-toasts` |
| NOTIF-3 background, `status t1 blocked` → "Needs you — proj · Office Mac" / "Terminal 1", channel `alerts`, private with public version "A session needs you" | pass | pass | `w6-notif3-needsyou-shade-phone` |
| NOTIF-3 warm tap → P4 Office Mac t1, notification gone | pass | folder proj + Terminal 1 tab active | `w6-notif3-warm-tap-p4-phone`, `w6-notif3-tablet-tap-folder-tab` |
| NOTIF-3 cold: process killed (run-as kill, notification kept), tap → app starts, P4 Office Mac t3 within 4 s, service back | pass | — | `w6-notif3-cold-start-p4-phone` |
| NOTIF-3 c1 pending → Allow / Deny buttons; Allow → `UI ui_allow req=p3`, needs-you replaced by "Finished — proj · Office Mac" | pass | — | `w6-notif3-allow-deny-actions-phone` |
| NOTIF-3 `status t1 idle` → notification withdrawn | pass | — | — |
| NOTIF-3 lock screen, details off: `vis=PRIVATE` + public "A session needs you"; with Android's "hide sensitive" on (temporary PIN, removed after) the lock screen shows only "Playdown dev". Details on → `vis=PUBLIC` | pass | — | dumpsys (checked in place) |
| NOTIF-4 "Watching 3 computers" (specialUse FGS, `watching` channel, secret) | pass | pass | — |
| NOTIF-4 Old Mac keep-connected off in P7 ⋮ → "Watching 2 computers"; in background its socket closes 31 s later (companion devices line), the other two stay | pass | — | `w6-notif4-keep-off-oldmac-phone` |
| NOTIF-4 screen off + `dumpsys deviceidle force-idle` for 10 min 20 s: process alive, both kept sockets open, `status t1 blocked` → notification at once | pass (second run; the first run was void: the emulator's system_server was killed by its watchdog at 14:01 and took every app with it) | — | — |
| NOTIF-4 global switch off → service gone, all three sockets close 30 s after background; on again → "Watching 2/3" back | pass | — | — |
| SET-2 P9 "3 of 3 computers connected now"; Old Mac companion stopped → "2 of 3" within 4 s, back to 3 after restart; "0 of 3" only during the reconnect right after resume; Open battery settings → Android settings | pass | T6 "3 of 3" | `w6-set2-p9-3of3-phone`, `w6-set2-p9-2of3-phone`, `w6-set2-battery-settings-phone` |
| About "Playdown 1.1.0 · Build 1000029" | pass | — | `w6-set2-p9-count-phone` |
| Smoke: pairing ×3 on both (deep link + `pair_auto.sh`); P1 / T1 Home; Allow from a P1 card (`ui_allow` Old Mac c1); chat send on the tablet (`UI ui_send … "w6 smoke"`); terminal input (`TERM input t1` from both); P7c → P8 README (phone), T3 Files → README (tablet); T6 settings | pass | pass | `w6-smoke-*` |

Inline fix:
- **W6D-1 (medium, fixed)** Phone P4 opened by a push (P1 row, banner tap, P3) still got a banner for its
  own session: `AlertsOverlay._onRoute` read `routerDelegate.currentConfiguration.uri`, which go_router
  keeps at the screen under a pushed route. Now `router.state.uri` (the top route).
  `lib/features/alerts/ui/alerts_overlay.dart`; test "no banner for a pushed P4" in
  `test/features/alerts/overlay_test.dart`.

Open bugs (for the fixers):
- **W6D-2 (low)** Phone: a notification tap opens P4 with `router.go`, so P4 is the only route; Android
  Back then closes the app instead of returning to Sessions (the in-app ← does go to Sessions).
  `lib/app/app.dart` (holder consumer: on the phone go home, then push the session).
- **W6D-3 (low)** Android auto-groups the alerts with the "Watching" notification (`ranker_group`). A tap
  on the collapsed group in the shade opens the app on its last screen, not the session; the lock screen
  also shows only the collapsed group. `PdAlerts.kt` / `PdConnectionService.kt` (own group for the
  watching notification, or an alerts group with its own summary).

Notes (not bugs):
- Once, the tablet showed a Studio alert as an in-app toast on resume instead of posting it, about 3 s
  after Home; two later tries (Office Mac, Studio) posted normally. Not reproduced.
- The fake's c2 chat streams in a loop, so "Live stream demo finished" alerts keep coming; `stream off`
  silenced it for the checks.

State left: both emulators running; phone and tablet theme Auto; phone keep-connected on for all three,
lock-screen details off, Android "hide sensitive" back to its default, no screen lock. Fakes stopped and
`tmp-fakes/w6` deleted. Edits: build number in `pubspec.yaml`, the W6D-1 line in `alerts_overlay.dart` + its
test, this section, `docs/OWNERSHIP.md`, evidence `docs/wave6/w6-*`. Nothing committed.

## Wave 6: notifications + background (2026-12-25), wiring only

Units W6-A (alerts + banners), W6-B (Android notifications + foreground service) and W6-C
(background policy) are wired (prep lane, `lanes/w6/wip`, merged with `tools/merge3.py`). Code
only: the live NOTIF-1…4 and SET-2 checks on the phone emulator are still to run (device lane).
Nothing is committed.

### Checks

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues (main tree after the merge) |
| `flutter test` | 1421 pass, 10 skipped on the main tree after the merge (wave 5 final 1248 + 173 W6 unit tests; `docs/wave6/wire/flutter-test.txt`). The prep copy had 1390 (it was cut before the W5V fixes). |
| `tool/compare_all.sh` | all 33 screens score the same as wave 5 (`docs/wave5/w5f-compare_all.txt`, `docs/wave6/wire/compare_all.txt`); no golden changed |

Merge: 66 files applied, 1 conflict (this file: the wave 5 device-lane sections on main and this
section from the prep lane, both kept). Build number on main is 1.1.0+1000028.

### Wiring

- `analysis_options.yaml`: `alerts` and `background` are out of the exclude block. Tests moved
  to `test/features/alerts` (+ `platform/`), `test/features/background`, and
  `test/data/link_background_test.dart`. No package added (D-1: native channel).
- Android (W6-B): `MainActivity.kt` replaced (process engine, notification-tap intent), new
  `PdEngine`, `PdAlertsChannel`, `PdAlerts`, `PdConnectionService`, `PdActionReceiver`,
  `res/drawable/ic_stat_playdown.xml`. Manifest: `FOREGROUND_SERVICE`,
  `FOREGROUND_SERVICE_SPECIAL_USE`, the `specialUse` service with its subtype property, the
  receiver (not exported). iOS: nothing (D-15, in-app banners only).
- `lib/data/link/link.dart`: W6-C hunks applied by hand on top of W4-DEV-2 (late socket after
  the grace closes at once; `LinkHub.background` / `kept`). `lib/data/providers.dart`: the
  lifecycle listener moved to the background policy.
- `main.dart`: reads `backgroundPolicyProvider`, `alertCenterProvider`,
  `alertsPlatformWiringProvider`; overrides `alertPosterProvider` and `backgroundServiceProvider`
  with `alertsPlatformProvider` (`pd/alerts`), and `alertAnswerSendProvider` with the alert
  center (Allow / Deny also closes the banner).
- `app.dart`: `AlertsOverlay` around the router child; the notification-open consumer
  (`alertOpenHolderProvider`) goes to the router (phone P4, tablet folder + tab).
- `p1b.dart` / `t3e.dart`: export the W6-A drop-ins. `workspace.dart` (live): each pane reports
  its active session (`OnScreenSessionsReporter`, W6-A R1), so a tab switch also hides its toast.
- P9 "N of M connected": `connectedCountsProvider` = `liveConnectedCountsProvider` (SET-2).

### For the device lane

- Kotlin and manifest changed: fresh APK, bump the build number (D-11).
- NOTIF-1/2: `status t2 done` / `blocked` in front → banner (phone) / toast (tablet, max 3);
  none for the session on screen.
- NOTIF-3: app in background, `status t1 blocked` → "Needs you — main · A"; Allow →
  `fake.log ui_allow`, notification gone; `status t1 idle` withdraws it; lock screen with
  details off → "A session needs you"; tap opens P4 warm, and cold (force-stop, tap a
  notification from the earlier run).
- NOTIF-4: "Watching N computers"; kept computer's socket stays 10 min incl. after
  `adb shell dumpsys deviceidle force-idle`; a computer with its own switch off closes after
  30 s; global switch off → service gone. SET-2: P9 count matches live links.

## Wave 5 final re-test (2026-12-25, device lane)

Debug build 1.1.0+1000028 (`pubspec.yaml` bumped from 1000027) with the W5V-1…4 fixes, installed on
emulator-5554 (phone) and emulator-5556 (tablet, landscape). App data was cleared and pairing was redone
(notifications allowed on both). Fakes came from `/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob`:
"Office Mac" :7499 (full), "Studio" :7500 (view only), "Old Mac" :7501 (`FAKE_BEFORE_W5=1`, full),
each paired on both devices. Clock 13:xx, so Auto = Light for most checks. Evidence: `docs/wave5/w5f-*`.

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues (`w5f-analyze.txt`) |
| `flutter test` (full suite) | 1248 pass, 10 skipped (`w5f-flutter-test.txt`; 1230 at the last re-test + 18 fixer tests) |
| `tool/compare_all.sh` | all 33 screens score the same as `docs/wave5/wire/compare_all.txt` (`w5f-compare_all.txt`); no golden changed |
| `flutter build apk --debug` | OK (`w5f-build.txt`) |
| Token check: run tokens and the 6 device keys in logcat (both devices), fake and companion logs | none found; no crash in logcat |

**Result:** all four verifier bugs are fixed live. No new bug. Wave 5 is accepted with nothing open
from W5V.

| Bug / check | Phone | Tablet | Evidence |
|---|---|---|---|
| W5V-1: Office Mac P7b, kill only the fake bridge → within 4 s the rings card and Top processes read "Playdown is closed on Office Mac."; no frozen CPU / RAM over 16 s | pass | — | `w5f-w5v1-p7b-closed-phone` |
| W5V-1: P6 Office Mac card reads "Playdown is closed" with no CPU / RAM (Studio, Old Mac still live) | pass | T5 card: no CPU / RAM | `w5f-w5v1-p6-closed-phone`, `w5f-w5v1-t5-closed-tablet` |
| W5V-1: P5b (c1) computer card shows the note instead of rings, "This session is not running now."; T4 panel: note in the CPU / RAM card and in Top processes | pass | pass | `w5f-w5v1-p5b-closed-phone`, `w5f-w5v1-t4-closed-tablet` |
| W5V-1: bridge restarted → P6, P5b (tokens, cost, Context, rings) and T5 live again within 6 s | pass | pass | — |
| W5V-2 Light: P7b limit bar and ring tracks #EAEEF2 on the #F6F8FA card; P5b stat tiles and Context track visible; T4 panel tracks, composer chips and Muted projects off-switch tracks visible | pass | pass | `w5f-p7b-officemac-light-phone`, `w5f-p5b-c1-light-phone`, `w5f-t4-meters-chat-light-tablet`, `w5f-w5v4-muted-row-on-phone` |
| W5V-2: Dark P7b tracks #21262D and Dimmed #373E47 / card #2D333B, the same pixels as `w5-set3-dark-p7b` / `w5-set3-dimmed-p7b` | pass | — | `w5f-p7b-dark-phone`, `w5f-p7b-dimmed-phone` |
| W5V-3: terminal Text size at 20 px → knob drawn at x 950–1001 (switch edge 1038, outside the edge strip); drag from the knob 975 → 800 keeps the page open, 20 → 15 px; editor slider the same (max → 14 px) | pass | — | `w5f-w5v3-slider-max-phone`, `w5f-w5v3-after-drag-phone`, `w5f-w5v3-editor-max-phone` |
| W5V-4: Muted projects rows are Switch nodes, checkable, checked follows a row tap (on and off) | pass | — | `w5f-w5v4-muted-row-on-phone` |
| W5V-4: Block / Bar / Line and 2 / 4 segments and the Auto / Dark / Dimmed / Light tiles report `selected`; each Text size slider is a SeekBar "13 px, Text size" | pass (P9, T&E page) | pass (T6, T6b) | `w5f-te-a11y-phone`, `w5f-t6-light-tablet`, `w5f-t6b-light-tablet` |
| Smoke: pairing ×3 on both; chat send (`UI ui_send … "w5f smoke"`); terminal input (`TERM input t3`); P7c + P8 README; Studio P7b view only ("log in on the computer"); T4 workspace with live Meters panel | pass | pass | `w5f-smoke-*`, `w5f-fakeA.log` |

Notes (not bugs):
- While Playdown is closed, the P7b header still reads "Connected · Wi-Fi · Full access". That line
  is the link state, and the companion is connected. The P6 card and the P7b body say Playdown is
  closed. The Claude limits card keeps its last value, because that is account data and not a live
  reading.
- The T5 list card hides CPU / RAM while Playdown is closed but has no "Playdown is closed" line (it
  never shows the summary line). This was already the case before wave 5.
- The verifier's exact drag (`swipe 1036 460 …`) starts inside the system edge strip, so Android
  still takes it as Back. The knob is no longer there, so a real drag starts on the knob.

Still open from earlier: W4F-1…W4F-4 (not re-tested here); the wave 5 nit "Notifications are off"
card is one clickable node (not re-tested; notifications were allowed here).

State left: both emulators running; phone and tablet theme Auto; phone terminal and editor 13 px,
cursor Block; tablet terminal 13 px, cursor Block (app data cleared, so T6b's Line from the last run is
gone). Fakes stopped and `tmp-fakes/w5f` deleted. Edits: build number in `pubspec.yaml`, this
section, `docs/OWNERSHIP.md`, evidence `docs/wave5/w5f-*`. No code changed in this pass. Nothing
committed.

## Wave 5 verification re-test after the fixes (2026-12-25, device lane)

Debug build 1.1.0+1000027 (`pubspec.yaml` bumped from 1000026) with the W5A-1…4 fixes, installed on
emulator-5554 (phone) and emulator-5556 (tablet, landscape) with app data cleared. `flutter analyze` 0
issues; `flutter test` 1230 pass, 10 skipped (`docs/wave5/w5v-flutter-test.txt`); build log
`docs/wave5/w5v-build.txt`. Fakes from `/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob`: "Office Mac" :7499
(full), "Studio" :7500 (view only), "Old Mac" :7501 (`FAKE_BEFORE_W5=1`, full), each paired on both
devices (phone denied notifications at P0, tablet allowed). Evidence: `docs/wave5/w5v-*.png`.

**Result:** all four fixes pass live. Wave 5 stays accepted. Four new bugs are open (one medium, three
low), none a one-line change, so no inline fix.

| Check | Result | Evidence |
|---|---|---|
| W5A-1 phone, 20 px, Bar: keyboard open → nothing over the header, top row clipped, bar right after `$ `; typing `abc` moves it; scroll back → clipped both ends, no stray cursor; Block at 20 px in Dimmed correct | pass | `w5v-w5a1-t1-focused-bar-phone`, `-typed-bar-`, `-scrolled-up-`, `-kbd-closed-`, `-block-focused-` |
| W5A-1 tablet T3, 20 px, Line: underline at the right cell; unfocused → outline; full-screen `t4` (cursor hidden) → no cursor | pass | `w5v-w5a1-t4-focused-line-tablet`, `w5v-met1-t4-force-done-tablet`, `w5v-w5a1-t4-altscreen-tablet` |
| W5A-2 pill text readable in Light (phone P4, tablet chat) and Dimmed | pass | `w5v-w5a2-light-p4-phone`, `w5v-w5a2-light-t4-chat-tablet`, `w5v-w5a2-dimmed-p4-phone` |
| W5A-3 P9: a tap on the text of Finished / Details / Keep connected toggles; dump shows checkable=true, checked follows; dimmed rows (no permission) ignore taps and read enabled=false; a tap on the switch toggles once; T6 Finished and phone T&E "Copy when text is selected" by text | pass | `w5v-w5a3-row-tap-phone`, `w5v-w5a3-t6-finished-off-tablet` |
| W5A-4 Codex Log in → `AGENT_LOGIN codex main t5` → line "5-hour 18% · weekly 9%" 8–12 s later; `limits 90 50`, reopen the Meters tab 12 s later → 90 % / 50 % at once | pass | `w5v-w5a4-codex-logged-in-phone`, `w5v-w5a4-limits90-reopen-phone` |
| SET-1 regression: deny at P0 → card; Turn on → system dialog; Allow → card gone, toggles enabled | pass | `w5v-set1-after-turnon-phone` |
| MET-1 Stop on phone (`KILL pid 4242`), Force quit stuck-worker on tablet T4 (`force: True`, row gone); Stop while Playdown is closed → "Playdown is not running." in the card, cleared when it is back | pass | `w5v-met1-t4-force-dialog-tablet`, `w5v-met1-stop-playdown-closed-phone` |
| MET-1 / MET-3 view-only (Studio) phone P7b and tablet T4: no stop dialog, no `KILL`, "log in on the computer" | pass | `w5v-met1-viewonly-studio-phone` |
| Outage: companion paused → P7b "Meters show when the computer is online.", back within 5 s of resume; Playdown restarted → P6, P7b, P5b all live again (Codex back to "not logged in" on the fresh fake) | pass | `w5v-out-asleep-p7b-phone` |
| Outage: Playdown closed → meters keep a frozen reading (W5V-1) | **fail** | `w5v-out-playdown-closed-p7b-phone`, `-p6-`, `-p5b-` |
| MET-2 P5b c1 in Dimmed matches the design (41.2k, $4.93, running, Context 21 %, agents line); Old Mac P7b: limits from `agent_meters`, no Codex line | pass | `w5v-met2-p5b-c1-dimmed-phone`, `w5v-met3-oldmac-p7b-phone` |
| Polling: phone and tablet both on Settings → 0 meter rpcs in 12 s | pass | `A/fake.log` |
| About "Playdown 1.1.0 · Build 1000027" (phone and tablet) | pass | `w5v-te-reset-phone` |
| Token check (logcat both devices, fake and companion logs, 9 tokens); crashes in logcat | none | — |

Open bugs (for the fixers):
- **W5V-1 (medium)** Playdown closed (companion still up): `sys_sample` errors are swallowed, so the
  P7b rings, the P5b computer card, the T4 panel and the P6 / T5 card CPU / RAM keep the last reading
  with no hint. The P6 card even reads "Playdown is closed" next to a frozen "CPU 35%"; the P7b header
  still says Connected. `lib/features/meters/data/meter_engine.dart` (`_readSys` catch) + the views.
- **W5V-2 (low)** Light theme: `PdColors.highest` equals `PdColors.elev` (#F6F8FA, desktop `--bg-soft`
  = `--bg-elev`), so the ring tracks, limit bar tracks, Context bar track and the P5b stat tiles vanish
  on the cards. `lib/features/settings/theme/palettes.dart`, `lib/ui/chrome/meters.dart`.
- **W5V-3 (low)** Phone Terminal & editor page: at max the slider thumb is drawn past the card edge
  (x≈1038–1064 of 1080), inside Android's back-gesture zone; dragging it down from max closes the page
  instead. `lib/ui/chrome/controls.dart` `PdValueSlider` / `terminal_editor_sections.dart` paddings.
- **W5V-4 (low)** Accessibility left over from W5A-3: the Muted projects switches have no toggled
  state (checkable=false), and the segmented choices (cursor, tab size, theme tiles) and the size
  sliders expose no selected state or value. `muted_projects_page.dart`, `lib/ui/chrome/controls.dart`.
- Nit: the "Notifications are off" card is one clickable node, but only the Turn on button acts.

State left: both emulators running; phone and tablet theme Auto; phone terminal 13 px (cursor Block),
tablet terminal 13 px with Line cursor (T6b). Fakes stopped and `tmp-fakes/w5v` deleted. Edits: build
number in `pubspec.yaml`, this section, `docs/OWNERSHIP.md`, evidence `docs/wave5/w5v-*`.

## Wave 5 acceptance on the emulators (2026-12-25, device lane)

Debug build 1.1.0+1000026 (`pubspec.yaml` bumped from 1000025) installed on emulator-5554 (phone)
and emulator-5556 (tablet, landscape). App data was cleared, so pairing was redone. Fakes came from
`/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob` (companion rebuilt, latest fake bridge): "Office Mac"
:7499 (full), "Studio" :7500 (view only), "Old Mac" :7501 (`FAKE_BEFORE_W5=1`, full), each paired on
both devices. Evidence: `docs/wave5/w5-*.png` and `w5-fakeA/B/C.log`. No tests or code changed here
(the tree was green at wiring: analyze 0, 1217 pass).

**Result:** MET-1…3 and SET-1…4 pass on both emulators. Wave 5 is accepted with the open bugs below
(no inline fix: none of them was a one-line change).

| Check | Phone | Tablet | Evidence |
|---|---|---|---|
| MET-1 P7b rings from the fake (≈37 %, 21.0 / 32 GiB, 10 cores, Normal/Busy); `meter 70 25` → both rings yellow; `meter 90 30` → red, "High" | pass | T5 Meters tab + cards live | `w5-met1-p7b-officemac-phone.png`, `-meter70-`, `-meter90-`, `w5-met1-t5-meters-tab-tablet.png` |
| MET-1 sort CPU ▾ → RAM (`top_processes {"by":"mem","limit":10}`) and back | pass | — | `w5-met1-sort-*-phone.png` |
| MET-1 long-press node → "Stop node?" → Stop → `KILL {'pid': 4242, …}`, "Asked node to quit." | pass | dialog on T4 pass | `w5-met1-stop-node-dialog-phone.png`, `w5-met1-t4-stop-dialog-tablet.png`, `w5-fakeA.log` |
| MET-1 stuck-worker: Stop → `KILL ignored`; long-press after 2.5 s → "Force quit stuck-worker?" → `force: True`, row gone | pass | — | `w5-met1-force-*-phone.png` |
| MET-1 `procs unsupported` → "macOS only for now."; `pressure null/critical` → no crash (the word follows the %) | pass | — | `w5-met1-procs-unsupported-phone.png` |
| MET-1 view-only (Studio): no stop dialog, no `KILL` | pass | pass (T4) | `w5-met1-viewonly-studio-phone.png`, `w5-met1-t4-viewonly-studio-tablet.png` |
| MET-1 polling stops: P7 Projects tab → 0 `top_processes`/`agent_meters`; P1 → 0 `sys_sample` from the phone in 10 s (tablet still 5); app in background → 0 calls | pass | — | `w5-fakeA.log` (phone cid=1) |
| MET-2 P5b chat c1: 41.2k tokens, $4.93 (the fixture's `meta.cost`; FEATURE_MAP's $0.37 is out of date), 1h 19m running (`t0`), Context used 21 % (41200/200000), agents line; More → P7b | pass | T4 "41.2k · $4.93" for the focused chat | `w5-met2-p5b-c1-phone.png`, `w5-met2-t4-chat-session-tablet.png` |
| MET-2 agent terminal (claude, t4): 136k, $0.42, Context 68 % | pass | — | `w5-met2-p5b-terminal-t4-phone.png` |
| MET-3 limits 72 % yellow · resets in 2h 10m, weekly 41 %; `limits 90 50` → red (within the 60 s refresh); `limits off` → "Limits show after the next Claude Code reply…" | pass | T4 limits line | `w5-met3-limits-90-phone.png`, `-limits-off-` |
| MET-3 Codex "not logged in · Log in" → `AGENT_LOGIN codex main t5`, a `codex login` terminal row, then "Codex · 5-hour 18% · weekly 9%" after the next `limits` read | pass | — | `w5-met3-codex-*.png` |
| MET-3 view-only: "Codex · not logged in · log in on the computer" | pass | — | `w5-met1-viewonly-studio-phone.png` |
| Older desktop (Old Mac, `FAKE_BEFORE_W5=1`): limits from `agent_meters`, no Codex line, P5b no Context bar, running "n/a" until `wf c1 on` → 1h 2m from `wf.el` | pass | — | `w5-met3-oldmac-fallback-phone.png`, `w5-met2-oldmac-*.png` |
| SET-1 deny at P0 → P9 card "Notifications are off", toggles dimmed; Turn on → system dialog; deny again → Turn on opens the app notification settings; allow there, Back → card gone (resume recheck) | pass | allowed at P0 → no card | `w5-set1-*.png`, `w5-set1-t6-notifications-tablet.png` |
| SET-1 toggles persist (Finished off, Details on, force-stop + relaunch); Muted projects page grouped per computer, mute → "1 muted" | pass | — | `w5-set1-toggles-after-restart-phone.png`, `w5-set1-muted-projects-phone.png` |
| SET-2 "3 of 3 computers connected now"; Old Mac companion paused → "2 of 3" after the 40 s drop, back to 3 on resume; battery note → Open battery settings opens Android's battery page | pass | "3 of 3" | `w5-set2-*.png` |
| SET-3 Dark / Dimmed / Light recolour P1, P4, P6, P7b, P9 (+ system bars); Auto = Light at 11:xx (schedule unit-tested with a fake clock); wallpaper colours (Android 15) recolour the accent; About "Playdown 1.1.0 · Build 1000026" | pass (one contrast bug, W5A-2) | Dimmed T1/T3/T6, wallpaper pass | `w5-set3-*.png` |
| SET-4 phone Terminal & editor page: terminal 20 px + Bar → the terminal reads them; editor 24 px, no line numbers, Save automatically → `SAVE` 1 s after typing (closes the wave 4 FILE-3 autosave gap) | pass | T6b keys row (−^C, +^Z) and Line cursor → T4 key row shows ctrl esc tab ↑ ↓ ^Z | `w5-set4-*.png` |
| Carry: W5-B writes the shared `terminal.*` keys the wave 3 terminal reads | pass (size, cursor, keys row live on both) | pass | `w5-set4-terminal-20px-bar-phone.png`, `w5-set4-t4-terminal-keys-tablet.png` |
| Smoke: pairing ×3 (deep link + `pair_auto.sh`); P1 Home; chat send (`UI ui_send … "w5 smoke"`); terminal input (`TERM input t1`); files (P7c, P8, T3b) | pass | pairing, T1, T3b, T4 pass | `w5-smoke-*.png`, `w5-pair3-t5-live-tablet.png`, `w5-fakeA.log` |
| Token check: run and device tokens in logcat (both devices) and fake logs | none found | none found | — |

Open bugs (for the fixers):
- **W5A-1 (medium)** Terminal with the keyboard open and output longer than the view (seen at 20 px):
  rows are painted over the app bar and the cursor is drawn rows above the prompt. At 13 px with the
  same output it is fine. `lib/features/terminal/**`. `w5-set4-terminal-focused-bar*.png`.
- **W5A-2 (low)** Light theme: the chat background bar ("1 workflow running…") text is
  `PdColors.terminalText` (fixed #C9D1D9) on the light pill, nearly unreadable.
  `lib/ui/chat/chat_status.dart:96` (needs a themed colour with the same dark value so goldens stay).
  `w5-set3-light-p4-phone.png`.
- **W5A-3 (low)** P9 / T6 switch rows: tapping the row does nothing (only the switch toggles), and the
  switch state is not exposed to accessibility (rows read "clickable", no checked state).
  `lib/features/settings/ui/p9_live.dart` `_row`, `tablet_settings_live.dart`, `terminal_editor_sections.dart`.
- **W5A-4 (low)** Limits refresh only every 60 s: after `limits 90 50` or a Codex login the card keeps the
  old value up to a minute; no re-read after a successful `agent_login`. `lib/features/meters/data/meter_engine.dart`.
- Nits: the phone T&E slider thumb at max reaches past the card edge; the fake's `resets_at` is
  re-based on each read, so "resets in" goes 2h 10m → 2h 9m → 2h 10m (fixture, not the app).

Still open from wave 4 (not re-tested here): W4F-1…W4F-4.

Fakes stopped and their folders deleted (`tmp-fakes/tools` from the earlier device lane is left; no
tokens). Phone density is 420; both emulators left running. Themes set back to Auto on both. Nothing
committed.

## Wave 5: meters + settings (2026-12-25), wiring only

Units W5-A (meters) and W5-B (settings + theme) are wired (prep lane, merged into the main
tree with `tools/merge3.py`). This is code only: the live MET-1…3 and SET-1…4 checks on the
emulators are still to run (device lane). Nothing is committed.

### Checks

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test` | 1217 pass, 10 skipped on the main tree after the merge (wave 4 final 1114 + 103 W5 unit tests; `docs/wave5/wire/flutter-test.txt`) |
| `tool/compare_all.sh` | all 33 screens score the same as wave 4 (`docs/wave5/wire/compare_all.txt`); no golden changed |

### Wiring

- `analysis_options.yaml`: `meters` and `settings` are out of the exclude block. Tests moved
  to `test/features/{meters,settings}`; the per-unit `flutter_test_config.dart` files were
  dropped. No package change (`dynamic_color`, `package_info_plus` came earlier), no manifest
  or Info.plist change, no `native_wip` for this wave.
- Meters (W5-A):
  - P7b: the Meters tab is `ComputerMetersTab` (`computer_detail.dart`; the mock rings,
    legend, limit lines, sort label and `ProcessRow` are gone).
  - P5b: `P5bScreen` returns `P5bLiveScreen` (the mock body is gone).
  - P6 and T5 watch `meteredComputerViewsProvider` (live CPU / RAM on online cards and in
    T5's Meters tab).
  - T4 (`workspace.dart`, live folder): Meters panel = `LiveMetersPanel` with the focused
    pane's live session. The mock branch keeps `MetersPanel` (golden).
  - `meter_engine.dart`: private initializing formal for `port` (lint only).
- Settings + theme (W5-B, codemod `apply_integration.py`):
  - `tokens.dart` themable colours and `ChatLiveColors` diff / error colours are
    `PdThemeColor`; the terminal colours stay dark.
  - `app.dart`: `MaterialApp.router` inside `PdThemeHost`, `PdSystemBars` in the builder.
  - P9 / T6 / T6b return `P9LiveScreen` / `T6LiveScreen` / `T6bLiveScreen`;
    `tablet_a/widgets/settings_page.dart` is deleted.
  - `main.dart`: `mutedProjectsJanitorProvider` is listened to before `runApp`.
  - `PdPlatformChannel.kt`: `batteryUnrestricted`, `openBatterySettings`.
  - The Terminal & editor sections write the shared `terminal.*` (W3-C `TerminalPrefs`) and
    `editor.*` (W4-C `EditorPrefs`) keys, so the terminal and editor pick them up.
- Tests: `w2d_workspace_live_test.dart` now expects `LiveMetersPanel` for Meters.

### For the device lane

- Restart the fakes from `/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob` (S-C10 `limits` /
  `agent_login`, FB-9). Run the MET-1…3 / SET-1…4 list in
  `docs/wave4/units/server-companion.md` and FEATURE_MAP §2.6 / §2.7 on both emulators, full
  access and view-only; `FAKE_BEFORE_W5=1` for the fallbacks (no Codex line, "log in on the
  computer", no Context %).
- Kotlin changed: the battery note and "Open battery settings" need a fresh APK.
- Themes: pick Dimmed / Light / Auto and walk every screen (system bars too); wallpaper
  colours only show on Android 12+ (the tablet / phone AVD image decides).
- Notifications card: deny at P0, Turn on (dialog), deny twice → settings page, resume
  rechecks.
- P6 keeps polling `sys_sample` for its online computers while P7 is pushed on top (known
  W5-A limit, performance out of scope): `fake.log` is not fully quiet on P7b.

## Wave 4 final re-test (2026-12-25, device lane)

Debug build 1.1.0+1000025 (bumped from 1000022: 1000023 for the re-test, then 1000024 and 1000025
for the two small fixes below) installed on emulator-5554 (phone) and emulator-5556 (tablet, landscape).
App data was cleared and pairing was redone. Fakes came from `/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob`:
"Office Mac" :7499 (full), "Studio" :7500 (view only) and "Old Mac" :7501 (`FAKE_BEFORE_W4=1`, full),
each paired on both devices. Evidence: `docs/wave4/w4f-*.png` and `w4f-fakeA/B/C.log`.

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test` (full suite) | 1114 pass, 10 skipped (`docs/wave4/w4f-flutter-test.txt`) |
| `tool/compare_all.sh` | all 33 screens have the same scores as `docs/wave4/wire/compare_all.txt` (`w4f-compare_all.txt`) |
| Token check: run and device tokens in logcat (both devices) and the fake logs | none found |

**Result:** all four verifier bugs are fixed live. One leftover of W4-DEV-11 and one older bug
found during the smoke test were fixed here. Wave 4 is accepted.

| Bug / check | Phone | Tablet | Evidence |
|---|---|---|---|
| W4-DEV-10: Old Mac, api.ts edited, `rm` on the host, wait 6 s, Save → conflict dialog, no `SAVE`, file stays deleted; Replace → `SAVE … forced`, file back with the edits | pass | pass | `w4f-dev10-oldmac-save-conflict-phone.png`, `-tablet.png`, `w4f-fakeC.log` |
| W4-DEV-10: privacy.ts the same, then "Use the server's" → "This file is no longer on the computer." | pass | pass | `w4f-dev10-oldmac-use-server-gone-phone.png` |
| W4-DEV-10 regression: Office Mac (Wave 4 desktop), same steps → conflict, no `SAVE` | pass | — | — |
| W4-DEV-11: P8 api.ts → density 240 → tablet proj with api.ts as the active tab | pass | — | `w4f-dev11-p8-to-tablet-phone.png` |
| W4-DEV-11: P8 opened from a search hit (line 77) → list.ts active, line 77 in view | pass after the fix below | — | `w4f-dev11-p8-line77-to-tablet-phone.png`, `w4f-dev11-fixed-tab-next-to-neighbour-phone.png` |
| W4-DEV-12: search page, type "canRead" → the field keeps its text and focus while `&q=` is written (typed "Z" and backspace after the write; keyboard stayed open); density 240 → Search panel holds "canRead" with the list.ts / list.test.ts hits | pass | — | `w4f-dev12-search-canread-phone.png`, `w4f-dev12-search-to-tablet-phone.png` |
| W4-DEV-13: Office Mac README.md and Old Mac privacy.ts deleted → message + Try again, no Outline and no Edit, ⋮ = Copy path / Copy relative path / Close file; Edit could not be tapped; file put back, then Try again → Outline and Edit come back | pass | — | `w4f-dev13-gone-appbar-officemac-phone.png`, `w4f-dev13-gone-more-menu-phone.png`, `w4f-dev13-try-again-back-phone.png` |
| W4-DEV-13 on the tablet: a failed document still shows the toolbar (Edit/Preview, Annotate, Find, Go to line, Changes, Save), but they are all disabled (they need a ready document; Save needs edits). Try again reloads | — | acceptable (disabled, not hidden) | `w4f-dev13-gone-tablet.png`, `w4f-dev13-try-again-tablet.png` |
| Smoke: host file shows up and goes in P7c; Outline → searchMessages 77; edit + Save (`SAVE`); Studio view only: no FAB, P8 has no Edit; chat send (`UI ui_send … "w4f smoke"`) | pass | pairing ×3, tablet editor/conflict pass | `w4f-smoke-*.png`, `w4f-fakeA.log` |

Fixed in this pass (each with a test that fails without the fix):
- **W4-DEV-11 leftover** (`lib/screens/tablet_b/workspace.dart`): if the tablet folder had been
  shown before, it has a saved tab order. On the first build, that order moved the `?file=` tab to the
  end of the strip, out of view (the strip does not scroll to the active tab). The tab now stays
  right after the tab before it, as on the phone. Test: `test/app/device_w4f_tab_order_test.dart`.
- **P7 Sessions tab rows opened the mock session screen** (`lib/screens/phone_c/widgets/computer_detail.dart`,
  older than wave 4): rows pushed the old `/session/:sid`, which has no computer, so the screen showed
  "c1 · MacBook Kerja · web-app" with no turns. Live rows now push `/session/:cid/:sid`; mock mode
  keeps the old route. Test: `test/app/device_w4f_p7_session_row_test.dart`. Checked live (Office Mac
  → Sessions → Fix the discount bug opens the live chat).

Still open (low):
- After a layout round trip (phone → tablet → phone), the phone is on a P7c page at the bottom of the
  history. Back then leaves the app instead of going back to the computer page, and the P7c folder
  history is lost.
- Tablet tab strip: it does not scroll to the active tab. A new tab placed past the visible width (for
  example a file that was already last in the saved order) stays out of view until the user scrolls.
- From the fixer's notes, not changed: if Save is tapped before `fs_change` arrives, an older desktop can
  still recreate the file. A tab picked inside P8's strip is not carried to the tablet (P8 does not
  write its selected tab to the location). `?file=` and `?q=` are not carried from tablet back to phone.
  Switching layouts less than 300 ms after typing loses the last characters.

Fakes stopped and their folders deleted (`tmp-fakes/tools` from the earlier device lane is left; it
holds no tokens). Phone density is back to 420. Both emulators are left running. Nothing committed.

## Wave 4 verification after the fixes (2026-12-25, device lane)

Debug build 1.1.0+1000022 (`pubspec.yaml` bumped from 1000021) installed on emulator-5554 (phone)
and emulator-5556 (tablet, landscape) with app data cleared, so pairing was redone from scratch.
Fakes came from `/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob`: "Office Mac" :7499 (full),
"Studio" :7500 (view only), "Old Mac" :7501 (`FAKE_BEFORE_W4=1`, full). Each was paired on both
devices with the deep link and `pair_auto.sh`. Evidence is in `docs/wave4/w4v-*.png`, and the
fake logs are `w4v-fakeA.log`, `w4v-fakeB.log` and `w4v-fakeC.log` (no tokens in them).
`flutter analyze`: 0 issues. `flutter test` (full suite): 1103 pass, 10 skipped (`docs/wave4/w4v-flutter-test.txt`).

**Result:** all nine fixes work live. W4-DEV-3 and W4-DEV-2 have small leftovers. A new
data-loss case is open on the older desktop, so Wave 4 is accepted with the open bugs listed
under "Still open".

| Bug / check | Phone | Tablet | Evidence |
|---|---|---|---|
| W4-DEV-1: new `a/b.ts`, rename, move to docs, delete. No stale tab, and nothing is saved back | pass | — | `w4v-dev1-tabs-after-delete-phone.png` |
| W4-DEV-1: rename an open file → its tab follows (one tab, no copy) | pass | — | — |
| W4-DEV-1: clean open file deleted on the host → "This file is no longer on the computer." | pass | — | — |
| W4-DEV-1: unsaved file deleted on the host, then Save → conflict dialog, file not recreated; "Use the server's" → gone text | pass (Office Mac) | — | `w4v-dev1-save-gone-conflict-phone.png` |
| W4-DEV-2: upload picked after 8–12 s in the picker → uploaded once, no " (1)" copy | pass | pass | `w4v-fakeA.log` (`GONE`, then one `UPLOAD`) |
| W4-DEV-3: search page ("canRead") at tablet size → proj folder with the Search panel | pass (the typed query is not kept) | — | `w4v-dev3-search-to-tablet-phone.png` |
| W4-DEV-3: P7c (src) and P8 (api.ts) at tablet size → proj folder | pass (P8's file is not made the active tab) | — | `w4v-dev3-p8-to-tablet-phone.png` |
| W4-DEV-4: Back with the Outline sheet open closes only the sheet | pass | — | — |
| W4-DEV-5: Outline → exportCompany, then Annotate on and off → same lines stay in view; tap on line 41 → "Note · line 41" | — | pass | `w4v-dev5-*.png` |
| W4-DEV-6: `search.ts` (A) shows U, as designed | pass | pass | — |
| W4-DEV-7: proj, proj2, proj3 of Office Mac all `WATCH … keep` (now 3); no `UNWATCH` on a tab switch; all three watched again after an outage | — | pass | `w4v-fakeA.log` |
| W4-DEV-8: `logo.png` → only ⋮ (Copy path, Copy relative path, Close file); `blob.bin` → "isn't text", only ⋮ | pass | — | `w4v-dev8-image-appbar-phone.png` |
| W4-DEV-9: no `.git`, `node_modules` or `dist`; `.gitignore` still shows | pass | pass | `w4v-p7c-root-phone.png` |
| Outage (companion stopped about 40 s): Save → "Couldn't save list.ts: not connected to the computer", edits kept; after resume Save writes (`SAVE`) | — | pass | `w4v-outage-save-*.png` |
| File changed on the host during the outage → clean tab reloads after reconnect | — | pass | `w4v-reconnect-reload-tablet.png` |
| View-only (Studio): P7c has no FAB, ⋮ = Refresh / Select / Copy path; tree long-press = Copy path / Copy relative path / Select; Select mode offers only Copy paths; editor has no Save or Annotate, typing does nothing | pass | pass | `w4v-viewonly-*.png` |
| FILE-6: two notes → Send to c1 → exact `formatPrompt` text in `ui_send`, "Notes sent to Fix the discount bug" | — | pass | `w4v-fakeA.log` line `UI ui_send` |
| Older desktop: no marks, files open, one watched folder | pass | — | `w4v-fakeC.log` |
| Smoke: pairing ×3 on both, chat send after the reconnects | pass | pairing pass | `w4v-smoke-chat-phone.png` |
| Token check: run and device tokens in logcat (both) and fake logs | none found | none found | — |

Observations:
- Any background longer than about 10 s (Home key, not only the picker) drops the socket and
  reconnects (`GONE`, then a new `WATCH`); 3 s does not. The companion's idle limit is 45 s, so the
  app drops it: the Android emulator seems to cut network access for apps in the background. The
  upload retry covers this. The fixer's idea (a ping stuck behind the upload frame) was not the
  cause: `GONE` comes before the upload.
- When a folder of another computer is on screen, the first computer's watches are all dropped
  (the workspace watches only its own computer). Switching back watches them again and re-lists.
- P7c Back walks the folder history (root → docs → root → a …) before it leaves the page.

Still open (device-lane report): saving an unsaved tab of a file deleted on an older desktop
brings the file back; P8 → tablet does not make the file tab active; the search query is lost on
the phone → tablet switch; Edit and Outline are still shown for a file that failed to load (gone).

No inline fixes; my only edits are the build bump, this section and `docs/OWNERSHIP.md`. Fakes
stopped and their folders deleted; phone density back to 420; both emulators left running.

## Wave 4 acceptance on the emulators (2026-12-25, device lane)

Debug build `com.zico.playdown.mobile.dev` 1.1.0+1000021 on emulator-5554 (phone) and
emulator-5556 (tablet, landscape), fresh app data. Fakes built from
`/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob`: "Office Mac" 10.0.2.2:7499 (full), "Studio" :7500
(view only), "Old Mac" :7501 (`FAKE_BEFORE_W4=1`, full). `tests/ws_check.py --files` on a scratch
fake: ALL PASS. Evidence: `docs/wave4/*.png`, `fakeA.log`, `fakeB.log`, `fakeC-before-w4.log`.

| Check | Phone | Tablet | Evidence |
|---|---|---|---|
| FILE-1 list, breadcrumb, M/U marks, branch, "N items" | pass (A shows as U) | pass | `file1-*`, `t3-tree-src-marks-tablet.png` |
| FILE-1 host file appears within 1 s | pass (≤ 384 ms) | pass (≤ 355 ms) | `file1-refresh-phone-*`, `file1-refresh-tablet-*` |
| FILE-1 view-only read outside the roots → error text | pass | — | `file1-viewonly-outside-after-close-phone.png` |
| FILE-2 new `a/b.ts`, rename, move to docs, delete → `.trash` | pass | new (inline), delete, rename pass | `file2-*`, `t3-*` |
| FILE-2 upload twice → " (1)" | pass | pass | `file2-upload-*`, `t3-upload-twice-tablet.png` |
| FILE-2 upload after > ~5 s in the picker | **fail** ("Not connected") | **fail** | `t3-upload-failed-not-connected-tablet.png` |
| FILE-2 view-only: no actions | pass | pass | `file2-viewonly-*`, `t3-viewonly-*` |
| FILE-3 edit + save (`SAVE`), conflict Replace / Use the server's / Compare first | pass | pass | `file3-*`, `t3c-*` |
| FILE-3 dirty close → Save / Don't save / Cancel | pass | pass | `file3-dirty-close-prompt-phone.png`, `t3b-dirty-close-prompt-tablet.png` |
| FILE-3 Changes (HEAD diff) + gutter | pass | — | `file3-changes-head-diff-phone.png`, `file3-gutter-view-phone.png` |
| FILE-3 bad.json → "Invalid JSON (line 3)" | pass | — | `file3-format-bad-json-phone.png` |
| FILE-3 image viewer; blob.bin / big.log not opened as text | pass | — | `file3-image-viewer-phone.png`, `file3-blob-*`, `file3-big-*` |
| FILE-3 autosave 1 s | not run: no autosave toggle in the UI until SET-4 (wave 5) | | |
| FILE-3 view-only: read only | pass | pass | `file3-viewonly-*`, `t3b-viewonly-*` |
| FILE-4 search "listChats" grouped, no node_modules/dist; hit opens at line | pass (line 4, 77) | pass (line 77) | `file4-*`, `t3-search-*` |
| FILE-4 quick open "lis" → list.ts; tablet "+" → Open file | pass | pass | `file4-quickopen-lis-phone.png`, `t3-find-file-lis-tablet.png`, `t3-quick-open-tablet.png` |
| FILE-5 outline listChats 4 … searchMessages 77; tap jumps; highlight | pass | pass | `file5-*`, `t3-outline-*` |
| FILE-6 two notes → Send → exact prompt, cleared; busy keeps them | pass | pass (send) | `file6-*`, `t3b-note*` |
| Older desktop: no marks, no `stat` (file still opens), one watched folder | pass | pass | `old-mac-*`, `fakeC-before-w4.log` |
| `WATCH … keep` | pass | pass, but only the visible folder tab is watched | `fakeA.log` |
| Phone search page / P7c → tablet size opens the folder (Search panel) | **fail**: lands on T5 | | `resize-after-search-panel-phone-as-tablet.png` |
| Wave 3 carry: session closed during an outage | on reconnect the tab goes (and the closed folder leaves the bar); left as is | | `w3carry-*` |
| Smoke: pairing (deep link, full / view), Home, chat send, terminal | pass | pairing, chat send pass | `smoke-*` |

Bugs found are listed in the device-lane report (stale phone file tabs after rename / move / delete,
upload after the picker, back with the Outline sheet, phone → tablet from pushed file pages,
Annotate toggle scroll reset, minor ones). Fakes stopped, temp folders deleted.

## Wave 4: files, editor, search, outline (2026-12-25), wiring only

Units W4-A (files data), W4-B (browser), W4-C (editor) and W4-D (search) are wired in the
main tree. This is code only: the live FILE-1…6 checks on the emulators are still to run
(device lane). Nothing is committed. Build 1.1.0+1000020.

### Checks

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test` | 1077 pass, 10 skipped (`docs/wave4/wire/flutter-test.txt`) |
| `tool/compare_all.sh` | all 33 screens score the same as the wave 3 verification (`docs/wave4/wire/compare_all.txt`) |

### Wiring

- `analysis_options.yaml`: the `files`, `editor` and `search` folders are out of the exclude
  block. Tests moved to `test/features/{files/data,files/ui,editor,search}`; the per-unit
  `flutter_test_config.dart` files were dropped. Goldens `W4C_P8.png` and `w4d_*.png` are in
  `test/goldens/`. No `native_wip` or package change this wave: `file_picker`, `path`,
  `re_editor` and `re_highlight` came in the pre-step.
- Routes (`lib/app/router.dart`, `lib/app/files_routes.dart`):
  - `/files/:cid?root=&path=` → P7c live;
  - `/files/:cid/edit?root=&path=[&line=]` → P8 live;
  - `/files/:cid/search?root=[&mode=][&q=]` → the search page; a hit opens the editor at its line;
  - with no `root`, the mock P7c / P8 stay (goldens, gallery);
  - `FilesRootWatch` watches the root while any of these is on screen, so the editor reloads
    a clean file changed on the computer even with no browser open.
- Phone ↔ tablet: a live files location opens the tablet folder. The search page opens it
  with the Search panel: `?panel=search` (Search in files) or `?panel=find` (Find file, for
  `mode=names`). A live tablet folder maps back to P7c live.
- `lib/main.dart` (`liveFilesOverrides`): the browser (`RepoFilesPort`) and search
  (`FilesRepoSearchSource`) run over W4-A's `FilesRepo`, so there is one watcher and parser
  per computer. P7c's 🔍 opens the search page.
- Entry points:
  - P7 project card: Files → P7c live, Search → search page;
  - P4 header folder button → P7c live of the session's folder.
- `FilesRepo` watches send `keep:true` (S-D7). An older desktop ignores it and keeps the newest
  folder, which is re-sent after an unwatch.
- Tablet workspace (`workspace.dart`, live folders):
  - Files panel = `LiveFilesPanel`. Renames and deletes retarget or close the open tabs.
  - Search panel = `LiveSearchPanel`: the rail opens "Search in files", the Files 🔍 opens
    "Find file".
  - Outline = `LiveOutlinePanel`.
  - "+" → Open file = quick open.
  - File tabs are `LiveEditorPane`: dirty dot, Save / Don't save / Cancel on ✕, open at a
    line from search. They are kept per folder (`editor.openFiles`, shared with the phone).
  - Meters stays "Coming in a later update" until wave 5.
- Tablet bar: the cached folders of away computers stay on the bar (wave 3 carry-over).
- Forgetting a computer also clears the editor's notes for it (`computers/ui/providers.dart`).
- Tests: 3 wave 2 tests updated for the live panels and routes. New:
  `test/app/integrator_w4_test.dart` (search page → tablet Search panel, `tFolderOf` query).

### Not changed, and why

- Wave 3 carry-over "tabs frozen during an outage": left as it is. The computer cannot report
  a closed session while it is unreachable. On reconnect that tab goes, and the active tab
  moves to a neighbour.
- W4-A's `DocStore` and `NotesStore` (`files.notes.<cid>`) are not used by the UI. The editor
  keeps its own `EditorDocs` / `editor.notes`, as W4-C delivered. Both use the same wire.
  Merging them into one store is optional.

### For the device lane

- Restart the fakes from `/Volumes/Projects/PLAYDOWN/worktrees/pdr-mob` so that S-C10 / FB-8
  are in. Run the FILE-1…6 list in `docs/wave4/units/server-companion.md` §6 on both
  emulators, with a full-access pairing and a view-only one.
- `FAKE_BEFORE_W4=1` as a third computer: no marks, no `stat`, one watched folder.
- Tablet: two folder tabs of one computer should both get `fs_change`. `fake.log` should
  show `WATCH … keep`.
- Rotate or resize from the phone search page to tablet size: the folder opens with the
  Search panel.
- Upload uses the system picker (SAF) on the emulator. Check that the second upload is named
  " (1)".

## Wave 3: chat completeness + terminal (2026-12-25)

Units W3-A (chat cards / rows), W3-B (composer) and W3-C (terminal) are wired. The post-step is
checked live on emulator-5554 (phone) and emulator-5556 (tablet, landscape) with the debug build
`com.zico.playdown.mobile.dev` 1.1.0+1000016 and two fakes: "Office Mac" on 10.0.2.2:7499 and
"Studio" on 10.0.2.2:7500. Evidence: `docs/wave3/` (`fakeA.log`, `fakeB.log` are the fake
logs). Nothing is committed.

### Checks

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test` | 827 pass, 10 skipped (`docs/wave3/flutter-test.txt`) |
| `tool/compare_all.sh` | every screen the same as wave 2 / the scores below (`docs/wave3/compare_all.txt`) |
| `flutter build apk --debug` | OK, installed on both emulators |

### Post-step wiring and fixes

- Chat (`lib/ui/chat/live_chat.dart`): the default composer is W3-B's `LiveComposer` (drafts,
  `/` and `@`, photos, voice, model / effort sheet, mode sheet); composer messages show in the
  chat status bar. The mock-only menu path is gone; goldens keep their composer override.
- `lib/main.dart`: opens the sqflite draft store (`draftStoreProvider`), memory store as fallback.
- Terminal: P4 for a terminal row is `PhoneTerminalView` (placeholder and its texts removed);
  a T4 terminal tab is `TabletTerminalPane`.
- Fixes from the live run:
  - An expanded Edit row crashed with a Flutter error box: diff lines had duplicate keys
    (`ChatDiffBlock`, now keyed by index).
  - Tapping a background-sheet row left the card under the composer; it now lands near the top
    (`live_list.dart` `_reveal` measures after the frame).
  - A command turn read "//effort /effort high"; the leading `/` of the command name is dropped
    (`turns.dart`).
  - The model pill cut "Sonnet 5.5 · High" next to "Ask": the two pills now share the row (each
    half; a short pill leaves the rest to the other). Component golden `chat_parts.png` updated
    for this; the screen goldens did not change.
- Carried-over items:
  - T1 Filter opens the P2 filter as a tablet dialog (480 px, Reset + "Show N sessions", N counted
    over T1's own sessions); filter chips under the title can be removed; saved apart from the
    phone's (`sessions.tablet.filter`).
  - P1 and T1 show "<computer> is offline." when a connection attempt failed
    (`ComputerSessions.offline`), before the "Playdown is closed" lines.
  - The tablet session-tab "+" is hidden while the computer is offline or Playdown is closed.
  - T5 project cards of an offline computer are dimmed, and their Open / New are dimmed and do
    nothing.
- New tests: `test/app/integrator_w3_test.dart` (7); diff keys in `live_rows_test`; background
  reveal position in `live_body_test`.

### Acceptance (live)

| Check | Phone | Tablet | Evidence (`docs/wave3/`) |
|---|---|---|---|
| CHAT-1 Allow / Always / Skip / No + reason; 2-question form (Submit waits for both); plan card modes | pass | pass (Allow) | `chat1-*` |
| CHAT-2 Edit diff coloured; TodoWrite open; Agent nested rows; workflow "Show all" loads steps | pass | pass (diff) | `chat2-*` |
| CHAT-3 thumbnails; viewer loads the full picture; error + Try again after 10 s | pass | thumbnails seen | `chat3-*`, `chat-tablet-open-c1.png` |
| CHAT-4 add sheet, `@file`, draft survives leaving + restart, `/` list, effort (and disabled while busy), photo sent | pass | `/` list, effort pass | `chat4-*` |
| CHAT-4 voice recording | not verified (see gaps); keyboard-dictation fallback shown | not run | `chat4-voice-*` |
| CHAT-5 day divider, long-press copy, background sheet row scrolls to the card | pass | pass (sheet + row) | `chat5-*` |
| TERM-1 scrollback, typing echoes, ^C sends `\x03`, `tail t1 on` streams | pass | pass | `term1-t1-*`, `term1-typing-*`, `term1-tail-*` |
| TERM-1 rotate: one `resize` per rotation | pass | pass | `term1-rotate-*` |
| TERM-1 companion down / up: re-attach, no duplicated text | pass (SIGSTOP / SIGCONT) | — | `term1-companion-stopped-offline-phone.png`, `term1-reattach-no-duplicate-phone.png` |
| TERM-1 view-only: typing disabled (no `input` sent) | pass | — | `term1-view-only-typing-disabled-phone.png` |
| TERM-1 T4 split: chat + terminal | — | pass | `term1-t4-split-*` |
| T1 filter (dialog, Studio only, count, chip remove) | — | pass | `t1-filter-*`, `t1-filtered-studio-only-tablet.png` |
| "<computer> is offline." line | pass | pass | `p1-studio-offline-line-phone.png`, `t1-studio-offline-line-tablet.png` |
| Tablet "+" hidden while offline / Playdown closed | — | pass | `plus-visible-studio-up-tablet.png`, `offline-studio-workspace-plus-hidden-tablet.png`, `plus-hidden-playdown-closed-tablet.png` |
| T5 offline computer: dimmed, Open / New do nothing | — | pass | `t5-offline-studio-dimmed-tablet.png` |

### Known gaps and notes

- Voice: the phone emulator crashed (qemu died) when the app opened the microphone; recording
  was not verified live. Needs a real device or an emulator with working audio input.
- The desktop and companion worktrees `/tmp/pd-mob`, `/tmp/pdr-mob` (and `/tmp/pd-sync`,
  `/tmp/pdr-sync`) disappeared from disk during this run (git lists them as "prunable"; branch
  heads 48a111a / 93bb54e). Any uncommitted wave 1–3 desktop / companion / fake changes there
  are lost and the fakes cannot be started again until they are restored. Because the companion
  binary was gone, "kill / restart the companion" was done as SIGSTOP / SIGCONT.
- Each rotation also re-attaches the terminal (one `attach` + one `resize`); harmless.
- ~~Phone portrait: the terminal key row is wider than the screen~~ (fixed in the verification
  pass below).
- The fake's workflow says "Show all 4 steps" but returns 12 (fake data).
- iOS was not run.

### Verification pass (adversarial, 2026-12-25)

Live run on both emulators against two fakes from `/tmp/pdr-mob` (the worktrees were back on
disk with the wave 3 changes: proto 6, `detach`, FB-6 / FB-7), "Office Mac" 10.0.2.2:7499 and
"Studio" 10.0.2.2:7500, builds 1.1.0+1000017…1000019. The companion was really killed and
restarted this time (not SIGSTOP). Evidence in `docs/wave3/verify/`.

| Found | Severity | Fix | Evidence |
|---|---|---|---|
| Tablet: the on-screen keyboard covered the chat composer and the terminal prompt / key row (the tablet shell has no Scaffold; the terminal even grew to 38 rows behind the keyboard) | high | `tablet_shell.dart` lifts the folder bar + content by the keyboard inset (rail stays full height) and removes the inset below, so inner Scaffolds do not lift twice | `bug-keyboard-covers-composer-tablet.png`, `bug-keyboard-covers-terminal-tablet.png`, `fix-keyboard-lifts-composer-tablet.png`, verifier test |
| Tablet: a companion outage dropped every tab of the open folder ("Waiting for the computer…"), the folder left the bar, and on reconnect the first tab (not the chat the user was on) came back; TERM-1 "re-attach after restart" never held on the tablet | high | `workspace.dart` keeps the tabs while the link is down (not removed, not Playdown closed); `tablet_shell.dart` keeps the active folder on the bar while its computer is away | `bug-outage-drops-tabs-tablet.png`, `bug-reconnect-lands-on-first-tab-tablet.png`, `fix-outage-keeps-chat-tab-tablet.png`, `term1-outage-kept-offline-tablet.png`, `term1-reattach-no-duplicate-tablet.png`, verifier test |
| Phone terminal: a long-press drag (text selection) switched to the next session (W3-C flagged it; not checked) | medium | `live_session.dart`: no session swipe over a terminal body (chips still switch); swipe test reworked | `bug-longpress-drag-switched-session-phone.png`, `fix-term-longpress-selects-copy-bar-phone.png`, `live_session_test.dart` |
| Phone terminal: ~6 rows lost and a blank band above the text: xterm 4.0 insets its rows by `MediaQuery.padding` (system bars) inside a screen that already keeps clear of them (51x40 instead of 51x45) | medium | `live_terminal.dart` removes the padding around `TerminalView` | `bug-term-blank-band-keyrow-cut-phone.png`, `fix-term-no-blank-band-keyrow-fits-phone.png` (fake log `resize t3 51x45`) |
| Phone key row: ^C cut off at the right edge in portrait | low | `key_row.dart`: phone keys 8 px side padding, 4 px gaps; all nine default keys fit 411 dp | same shots, verifier test |
| Terminal: answers the screen gives to queries inside an old replay (`ESC[6n`, `ESC[c`) were sent to the program as typed input | low | `pd_terminal.dart` ignores screen output while a replay is written | `pd_terminal_test.dart` |
| Composer: on a view-only device / Playdown closed, "+", mic and the pills looked live (only Send was dimmed); taps did nothing | low | `composer.dart` dims them when the composer is disabled | `chat1-view-only-note-composer-phone.png` (before) |

Re-run live and passing (phone and tablet unless noted): TERM-1 scrollback, typing echo, sticky
ctrl+c and ^C = `\x03`, arrows (`ESC[A`; `ESC O A` in t4's app-cursor mode), SGR mouse clicks on
t4, t4 redraw at 153x36 on attach (`alt=True redraw`), `detach` forwarded when the last view goes
(`TERM detach t1 (cover lifted)`), rotation = one attach + one resize and no detach, a real
companion kill / restart during `tail t1 on` (no duplicated lines, phone and tablet), view-only
(no `input` / `resize`, keys dimmed, chat note, composer controls do nothing, `ui_pic` still
works); CHAT-1 two-question form and plan card on the tablet (`answers` joined with ", "), Allow
tapped while offline sends nothing and the card stays, a pending cleared during an outage is gone
after the reconnect; CHAT-3 viewer on the tablet (full 1600x1200 picture, error + Try again after
10 s); CHAT-5 long-press copy on the tablet; a message sent offline shows "Waiting for connection"
and is delivered once after the reconnect. Logcat (both emulators), `fake.log` and
`companion.log`: no run token or device token.

Checks: `flutter analyze` no issues; `flutter test` 833 pass, 10 skipped
(`verify/flutter-test.txt`); `tool/compare_all.sh` same scores as wave 3 on all 33 screens
(`verify/compare_all.txt`); `/tmp/pdr-mob` `cargo test` 149 pass; `/tmp/pd-mob` `cargo test --lib
bridge::` 36 pass. New tests: `test/app/verifier_w3_test.dart` (4), one in
`pd_terminal_test.dart`, swipe tests in `live_session_test.dart`.

Still open (carried):
- Voice recording not verified (emulator mic); iOS not run; BEL vibration needs a real device.
- A folder of a computer that has been offline since before the tablet opened it is still not
  on the bar (only the folder on screen is kept); cached tabs during an outage are frozen (a
  session closed meanwhile goes on reconnect).
- Each rotation re-attaches the terminal (harmless); Allow / Send controls give no feedback when
  tapped offline (same as Tauri; Send queues).

### Integrator pre-step (2026-12-25)

- Packages (D-1): `xterm ^4.0.0`, `image_picker ^1.2.4`, `speech_to_text ^7.5.0`,
  `url_launcher ^6.3.3` (all iOS 13 minimum, same as the app).
- Android manifest: `RECORD_AUDIO` (+ `android.hardware.microphone` not required);
  `<queries>` for `android.speech.RecognitionService` (speech_to_text) and `VIEW` http/https
  (url_launcher `canLaunchUrl`). The composer camera reuses the existing `CAMERA` permission
  (image_picker asks for it when it is declared).
- Info.plist: `NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription`,
  `NSPhotoLibraryUsageDescription`; `NSCameraUsageDescription` now also names photos for a
  session.
- Contract stub (W3-B owns, W3-A calls): `lib/features/composer/model_sheet.dart`
  `Future<void> showModelSheet(BuildContext context, {required String computerId, required String sessionId})`,
  for now opens the existing P4d `ModelSheet`.
- No route identity change. Checks: `flutter analyze` no issues; `flutter test` 663 pass,
  10 skipped; `flutter build apk --debug` OK (merged permissions: INTERNET, POST_NOTIFICATIONS,
  CAMERA, RECORD_AUDIO).

## Wave 2: sessions everywhere + session screen shell (2026-12-25)

Units W2-A…W2-D, the desktop track (`/tmp/pd-mob`: S-D1, S-D2, S-D3, S-D6a, S-D16, S-D4,
S-D5) and the companion track (`/tmp/pdr-mob`: S-C4, S-C7, S-C10, `list_dir`, FB-2…FB-5,
proto 5) are done. The post-step is checked live on emulator-5554 (phone) and emulator-5556
(tablet, landscape) with the debug build `com.zico.playdown.mobile.dev` 1.1.0+1000007 and two
fakes from `/tmp/pdr-mob`: "Office Mac" on 10.0.2.2:7499 and "Studio" on 10.0.2.2:7500.
Evidence: `docs/wave2/` (`live-log.txt` holds the timings and fake-log lines). Nothing is
committed.

### Checks

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test` | 652 pass, 10 skipped (`docs/wave2/flutter-test.txt`) |
| `tool/compare_all.sh` | every screen identical to wave 1 / the scores below (`docs/wave2/compare_all.txt`) |
| `flutter build apk --debug` | OK, installed on both emulators (pairings kept across the update) |

### Post-step wiring and fixes

- `lib/main.dart`: reads `sessionsIndexProvider` at start (no hello missed); passes
  `sessionRoot` (W2-A `sessionRootLookupProvider`) through `PlaydownApp` to `buildRouter`, so a
  live session's phone location opens its folder on the tablet.
- Phone home is live by default: `phoneHome*Provider` / `phoneSessionsPortProvider` default to
  the W2-B live adapter (which serves the fixtures while the sessions data is not live), so no
  override list is needed and the mock-only defaults are gone.
- Router: `/resume?folder=<root>&cid=<cid>` passes `computerId` to P3c and maps to
  `tFolderOf(cid, root)` on the tablet.
- P6 bottom-bar badge = the needs-you count (`phoneNeedsYouCountProvider`, same as P1).
- `lib/data/link/link.dart`: `LinkStatus.hello` (the open connection's hello, for late
  listeners; kept current by `{ev:playdown}`), `LinkStatus.playdownClosed`, `Workspace.branch`
  (S-D2, now shown on P7 / T5 project cards). S-C4: `playdown up:false` (or a hello with
  `playdown:false`) clears the link's `sessions` / `workspaces`.
- Index (W2-A): reads a hello that went by before it watched the link.
- `ChatSyncHub.holds/held`: the pending peek no longer detaches a chat kept alive after its
  screen closed (W2-A request 4).
- `expectNew` no longer awaits its stream cancel (W2-D request 3).
- Live folders open with no side panel (the panels are placeholders until wave 4); the
  mock / golden T3 keeps Files.
- Fixes from the live run:
  - P6 / T5 showed stale "6 sessions · 2 needs you · 3 projects" while Playdown was closed;
    the card now says "Playdown is closed" (`ComputerTexts.playdownClosed`, D-3).
  - P1 preview read "Allow Run: …" (the verb); it now leads with the tool name, as the
    design ("Allow Bash: …") and Tauri `compose` (W2-B `pendingPreview`).
  - P5b showed the mock subtitle for a live session; it now names the live session and computer
    (numbers stay the design's until wave 5).
  - `pair_flow_test` waited no time for the background device-name write (flaky under load).
- New tests: `test/app/integrator_w2_test.dart` (9).

### Acceptance (live)

| Check | Result | Evidence (`docs/wave2/`) |
|---|---|---|
| SESS-1: P1 shows both computers' rows, computer · folder, Needs you from both | pass | `sess1-two-computers-p1-phone.png`, `sess2-t1-two-computers-tablet.png` |
| SESS-1: `status t1 blocked` → t1 in Needs you within 1 s | pass (screen changed 0.56 s / 1.19 s after the write, incl. the fake's 0.5 s poll) | `sess1-t1-blocked-needs-you-phone.png`, `live-log.txt` |
| SESS-1/S-C7: `~/…` paths from `hello.home` | pass (`~/proj`, `~/code/side-project`) | `sess4-p2-filter-sheet-phone.png`, `sess5-p3b-browsed-folder-chosen-phone.png` |
| SESS-2: sections and counts match the fake | pass | `sess1-two-computers-p1-phone.png` |
| SESS-2: c1 card shows the Bash preview (S-D1 `pv`) | pass ("Allow Bash: `cargo test --lib cart`?" after the fix) | `sess2-p1-preview-allow-bash-phone.png` |
| SESS-2: card → P4 for that computer + session | pass | `sess2-card-opens-p4-c1-phone.png` |
| SESS-2: tablet card → T3 on that folder, tab active | pass | `sess2-t1-card-opens-t3-tab-active-tablet.png` |
| SESS-3: Allow on c1 → leaves Needs you within 1 s; `ui_allow req=p1` | pass (moved to Working in the 0.8 s shot) | `sess3-before-allow-phone.png`, `sess3-1s-after-allow-phone.png`, `live-log.txt` |
| SESS-3: `pend c1 question` → no buttons, tap opens the chat | pass (answered "Ship it" → `ui_allow req=p2` with answers) | `sess3-question-no-buttons-phone.png`, `sess2-card-opens-p4-c1-phone.png` |
| SESS-3: view-only device shows no buttons | pass (Studio set to view: its card has none, Office Mac's has) | `sess3-view-only-no-buttons-phone.png` |
| SESS-4: filter to Studio → only Studio rows; chip ✕ removes it | pass | `sess4-p2-studio-ticked-phone.png`, `sess4-filter-studio-only-phone.png`, `sess4-chip-removed-phone.png` |
| SESS-4: kill Studio → offline tag, cached folders | pass | `sess4-studio-offline-cached-folders-phone.png` |
| SESS-4: search "build" finds t2 | pass | `sess4-search-build-phone.png` |
| SESS-5: Start agent in win-1 → new "New chat" row, P4 opens within 8 s | pass (`UI_OPEN new c3 win-1`, P4 seen 4.75 s after the tap incl. screen reads) | `sess5-start-agent-opens-p4-phone.png` |
| SESS-5: Terminal → a new tN opens | pass (phone `OPEN win-1 t5`; tablet T2 `OPEN main t6`) | `sess5-start-terminal-opens-p4-phone.png`, `sess5-t2-start-terminal-tablet.png` |
| SESS-5: Resume list; the `rid:c1` row opens c1, no duplicate | pass (P3c "open" row and T2 open row navigate, no `ui_open`). Note: the fake now has 75 rows in main, not 2; P3 leaves open rows out of its 3 (W2-B choice), P3c and T2 show them | `sess5-p3-new-session-phone.png`, `sess5-resume-open-row-opens-c1-phone.png`, `sess5-t2-resume-open-row-tablet.png` |
| SESS-5: switching folder in P3b refreshes the list | pass | `sess5-p3b-where-picker-phone.png`, `sess5-p3-switched-folder-resume-refreshed-phone.png` |
| SESS-5: history without answer → message after 10 s | pass ("The computer did not answer. / Try again"; Try again loads after `history on`) | `sess5-history-timeout-phone.png` |
| SESS-5: P3b "Another folder…" browser (S-D6a `list_dir`) + folder without a window | pass (`WORKSPACE_OPEN …/code/side-project`, `UI_OPEN new c4 win-3`) | `sess5-p3b-another-folder-browser-phone.png`, `sess5-start-agent-closed-folder-opens-window-phone.png` |
| SESS-5: T2 (computer + folder columns, Start agent on Studio) | pass (`UI_OPEN new c3 win-2` on Studio) | `sess5-t2-new-session-tablet.png`, `sess5-t2-start-agent-studio-proj3-tablet.png` |
| SESS-6: groups follow `m`, "open" tag, counts + branch, search | pass (search sent `find:"logging"`) | `sess6-p3c-all-phone.png`, `sess6-p3c-search-phone.png` |
| SESS-7: rename t1 → P1 shows it; empty restores "Terminal 1" | pass (on Studio t1: `RENAME t1 'verifier'`, then `''`) | `sess7-rename-dialog-phone.png`, `sess7-rename-shows-on-p1-phone.png`, `sess7-rename-empty-restores-phone.png` |
| SESS-7: close t2 → gone from all lists | pass (`CLOSE t2`; gone on phone and tablet) | `sess7-close-confirm-phone.png`, `sess7-close-gone-p1-phone.png`, `sess7-close-gone-t1-tablet.png` |
| SESS-7: Stop on c2 while streaming → busy off | pass (Stop at +0.08 s of `working`, row idle at +0.11 s, `ui_interrupt c2`) | `sess7-stop-c2-busy-off-phone.png`, `live-log.txt` |
| SESS-7: P4a lists both computers (" · Studio" suffix); chip and swipe switch | pass | `sess7-p4a-two-computers-phone.png`, `sess7-p4a-chip-switched-to-studio-phone.png`, `sess7-swipe-left-next-phone.png` |
| SESS-7: P5 Meters, Mute; view-only hides Rename / Stop / Close | pass | `sess7-p5-menu-terminal-phone.png`, `sess7-p5-muted-phone.png`, `sess7-p5-meters-opens-p5b-phone.png`, `sess7-view-only-menu-phone.png` |
| SESS-8: bar shows Office Mac proj (1), proj2 (1), proj3 + Studio's | pass | `sess2-t1-two-computers-tablet.png`, `sess8-folder-bar-t5-branch-tablet.png` |
| SESS-8: Keep running hides the tab, session stays on Home | pass (no op sent) | `sess8-close-dialog-tablet.png`, `sess8-keep-running-tab-hidden-tablet.png`, `sess8-keep-running-still-on-home-tablet.png` |
| SESS-8: Stop session removes it on the desktop | pass (`CLOSE t1`) | `sess8-stop-session-removed-tablet.png` |
| SESS-8: reordering survives a restart | pass | `sess8-reordered-tablet.png`, `sess8-reorder-survives-restart-tablet.png` |
| Done when / S-C4: kill the fake bridge → "Playdown is closed", no stale rows | pass on P1, T1, P6 (after the fix), T5; rows back when it returns | `sc4-playdown-closed-p1-phone.png`, `sc4-playdown-closed-t1-tablet.png`, `sc4-playdown-closed-p6-phone.png`, `sc4-playdown-closed-t5-tablet.png`, `sc4-playdown-back-p1-phone.png` |
| Post-step: P6 nav badge = needs-you count | pass | `post-p6-badge-phone.png` |

### Known gaps and notes

- **Terminal screen** (phone placeholder, tablet "opens here in the next update") is wave 3;
  Files / side panels wave 4; P5b numbers wave 5.
- **T1 Filter** button does nothing yet (no tablet filter sheet).
- **Pairing link while Add is open**: fixed in the verification pass (below).
- **T5 detail while Playdown is closed** shows an empty project list with "Open another
  folder…", but no "Playdown is closed" line.
- **Companion `interrupt`**: forwarded for full access since the verification pass (below);
  the app still sends Ctrl-C as input for terminals. The fake has no `ui_answer` (S-D4) or `bid`
  paging; the app does not need them.
- **Stop timing check** used a websocket listener on the fake's run token to tap Stop while c2
  was `working` (the fake's turns last ~1.6 s).
- **iOS**: not run.
- Optional requests not taken: `PdCheckRow` partly-ticked state (W2-B 5), `shellActionsProvider`
  over W2-A `SessionActions` (W2-C 2; both send the same ops).

### Verification pass (adversarial, 2026-12-25)

Live run on both emulators against two fakes ("Office Mac", "Studio"), build 1.1.0+1000011.
Evidence in `docs/wave2/verify/`.

| Found | Fix | Evidence |
|---|---|---|
| Re-pairing a removed computer: the Removed dialog sent the app to Computers and lost the pairing link | `onPairingRoute` in `computers/ui/dialogs.dart`: no redirect while on a pairing route | `ev-removed-dialog-keeps-pairing-tablet.png`, `test/app/verifier_w2_test.dart` |
| A second pairing link while Add is open kept the old code (wave 1 gap) | `PairAddScreen.didUpdateWidget` refills address and code | `ev-second-link-replaces-phone.png` (phone and tablet), verifier test |
| P4 while Playdown is closed: title turned into "Claude"; Allow / Deny and the composer looked live | `live_session.dart` keeps the last name; `live_chat.dart` treats Playdown closed as read-only | `ev-p4-playdown-closed-readonly-phone.png`, `ev-p4-playdown-back-phone.png`, `test/features/session/live_session_test.dart` |
| Chat pending card on a view-only device (or Playdown closed) kept Allow / Deny buttons that did nothing; the composer took text | Read-only card without buttons, desktop note "View only: answer on the computer." (Perm.svelte); composer disabled | `ev-p4-view-only-note-phone.png`, `ev-t3-view-only-note-tablet.png`, verifier test |
| Playdown's own `hello` to the companion was relayed to apps on every Playdown restart: app lost `proto`, `home`, `playdown`; "Companion 0" on T5 / P7 | Companion drops it (`is_playdown_greeting`, `/tmp/pdr-mob/src/bridge.rs`); the app ignores a `hello` with `app` (older companions) | `ev-t5-version-after-playdown-restart-tablet.png`, `bridge.rs` and `web.rs` tests, `test/data/link_test.dart` |
| P7 / T5 paths ignored `hello.home`; T5 of an offline computer listed no folders after a restart | `shortPath(home:)`; `ComputerProjects` seeds from the kept workspaces | `ev-p7-home-paths-phone.png`, `ev-t5-offline-cached-folders-tablet.png` |
| Workflow time stood still between lists | `WorkflowProgress.asOf`, counted from arrival | `ev-wf-t0-phone.png` (1h 2m) → `ev-wf-t75-phone.png` (1h 3m) |
| P1 Allow that could not be sent hid the card for 15 s and left an unhandled error | Hold removed on error | verifier test |
| Companion did not forward `interrupt` | Added to the full-access ops in `web.rs`, view-only dropped; fake logs it | `web.rs` test `stopping_a_terminal_is_for_those_who_may_type` |

Checks: `flutter analyze` no issues; `flutter test` 663 pass, 10 skipped (`verify/flutter-test.txt`);
goldens unchanged; `/tmp/pdr-mob` `cargo test` 142 pass, clippy clean; `tests/ws_check.py --sessions`
ALL PASS (`verify/ws_check-sessions.txt`); logcat on both emulators has no app tokens.

### Integrator pre-step (2026-12-25)

- No new packages and no manifest / Info.plist changes (the wave lists none; D-1).
- Route identity: `/session/:cid/:sid` (+ `/meters`) and `/t/folder/:cid/:root?session=`.
  `Routes.sessionOf`, `sessionMetersOf`, `tFolderOf`; old one-id mock locations redirect
  (`legacyRedirect`), other old ids are still served. `P4Screen`, `P5bScreen` take
  `computerId`; `T3Screen` takes `computerId`, `root`, `sessionId` (all optional, goldens
  unchanged). `buildRouter(sessionRoot:)` for the live phone → tablet mapping (post-step).
- `PrefsStore` (`lib/features/prefs/prefs_store.dart`): typed key/value on sqflite, opened
  in `main.dart` before the first frame; memory store by default for tests and goldens.
- Tests: `test/app/route_identity_test.dart` (13), `test/features/prefs/prefs_store_test.dart` (10).

## Wave 1: pairing, saved computers, multi-address link (2026-12-25)

The integrator's post-step is done and checked live on emulator-5554 (phone, 1080x2400) and
emulator-5556 (tablet, 2560x1600 landscape), both API 35, with the debug build
`com.zico.playdown.mobile.dev` 1.1.0+1000004. The companion and fake bridge were built from
`/tmp/pdr-mob` (companion 0.7.0, protocol 4) and run as two computers: "Office Mac" on
10.0.2.2:7499 and "Studio" on 10.0.2.2:7500. Evidence is in `docs/wave1/`. Nothing is committed.

### Checks

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test` | 402 pass, 10 skipped (`docs/wave1/flutter-test.txt`) |
| `tool/compare_all.sh` | every screen equal to its score below, none lower (`docs/wave1/compare_all.txt`) |
| `flutter build apk --debug` | OK, installed on both emulators |

### Wiring done in the post-step

- `lib/main.dart`: opens `computers.json` through the native platform channel before the
  first frame. It overrides `pdPlatformProvider`, `computerStoreProvider` and
  `computerStoreSeamProvider`, so P0, P6, P7, T5 and pairing show live data. It starts the
  store-to-link feeder and starts at `/welcome` while no computer is saved.
- `lib/app/live.dart` (new): `ComputerLinkFeeder`.
  - Every saved computer is connected with its addresses, the last good one first, plus its
    device token. A forgotten computer's link is removed.
  - What the links learn is written back: `hello` gives access, version, protocol and the
    computer's addresses (S-C2, merged in front of the stored ones, at most 6); online gives
    `lastOnline` and `lastAddr`; offline gives `lastOnline`.
  - Re-feeding after every store change keeps open sockets, and never retries a computer
    that removed this device.
- `lib/app/router.dart`:
  - `/pair`, `/pair/scan`, `/pair/wait` and the `/t/pair…` twins, plus `pair` in the
    phone↔tablet mapping.
  - `/` and `/t` redirect to `/welcome` while no computer is saved. P0 is shown on tablets at
    phone width, because the design has no tablet welcome (D-3).
  - Any location carrying `c` and `a` (the `playdown://pair` link, D-10) redirects to `/pair`
    with the same query.
  - The `PD_LIVE` build no longer opens on `/dev`; `/dev` remains in debug and `PD_LIVE` builds.
- `lib/data/providers.dart` re-exports `computerStoreProvider`, `savedComputersProvider`,
  `savedComputerProvider` and the new link types (W1-B and W1-C requests). It does not
  re-export `accessFromHello`, because the store has a function of the same name.
- Fixes found by the live run:
  - W1-A: `/pair`'s 200 answer now carries the computer's address list (S-C2), and it is
    saved. The companion's `https` kind wins over the kind read from the address
    (`pair_client.dart`).
  - W1-D: P7 now goes back to the list after Forget, or when its computer disappears; before
    the fix it stayed as an empty page (`computer_detail.dart`, new test).
- New tests: `test/app/live_test.dart` (13: feeder, address merge, start and pairing-link
  routes), plus the P7 test above.
- Version 1.1.0+1000004 (D-11: one bump per test build).

### Acceptance (live)

| Check | Result | Evidence (`docs/wave1/`) |
|---|---|---|
| PAIR-1: fresh install shows the notification dialog once on P0 | pass (phone and tablet) | `p0-first-open-phone.png`, `p0-first-open-tablet.png`, `p0-relaunch-no-dialog-phone.png` |
| PAIR-1: Deny keeps the app working | pass | `p0-after-deny-phone.png`, then the whole pairing run below |
| PAIR-1: with a saved computer, cold start opens P1 (T1 on the tablet) | pass | `pair1-coldstart-opens-p1-phone.png`, `pair1-coldstart-opens-t1-tablet.png` |
| PAIR-2: app digits equal the companion's `confirm` | pass (4 runs: 411 673, 493 981, 324 324, 178 833) | `pair2-waiting-digits-phone.png`, `pair2-waiting-digits-tablet.png`, `companion-*-requests.jsonl` |
| PAIR-2: approve full gives Done "Full access." | pass | `pair-done-phone.png`, `pair2-done-tablet.png` |
| PAIR-2: P6 shows "Connected · Wi-Fi · Full access" | pass | `p6-after-pair-phone.png` |
| PAIR-2: declined, cancelled on the computer, wrong code, timeout (120 s) | pass, each with its own text | `pair2-declined-phone.png`, `pair2-cancelled-on-computer-phone.png`, `pair2-wrong-code-phone.png`, `pair2-timeout-phone.png`, `pair-auto-B-timeout.log` |
| PAIR-2: Cancel in the app is logged as `left` | pass | `pair2-cancel-in-app-phone.png`, `companion-A-requests.jsonl` (pid 5) |
| PAIR-2: pairing link (D-10) opens Add filled in, and pairs | pass | `d10-deeplink-phone.png` |
| PAIR-2: QR scan | not done: the scanner opens and asks for the camera, but no scan was made (the map asks for a physical device) | `pair2-scanner-permission-phone.png`, `pair2-scanner-open-phone.png` |
| PAIR-3: kill and restart: still listed, reconnects without pairing | pass (phone and tablet) | `pair3-restart-reconnected-p6-phone.png`, `pair3-restart-reconnected-t5-tablet.png` |
| PAIR-3: `computers.json` holds `sealed:`, never the raw token | pass | `pair3-computers-json-phone.txt`, `pair3-computers-json-tablet.txt` (token shortened) |
| PAIR-3: pairing the same fake again leaves one entry | pass | `pair3-repair-one-entry.txt`, `pair3-repair-one-entry-phone.png` |
| PAIR-4: `[10.0.2.2:1, 10.0.2.2:7499]` typed: connects through the second | pass (`lastAddr` 10.0.2.2:7499) | `pair3-computers-json-phone.txt`, `p6-after-pair-phone.png` |
| PAIR-4: companion killed: "Offline since HH:MM" plus Retry | pass | `pair4-comp1-offline-phone.png`, `comp1-offline-tablet.png` |
| PAIR-4: restart: back within one backoff step | pass (about 12 s, including ~2 s per screen read) | `pair4-restart-reconnected-phone.png` |
| PAIR-4: Retry reconnects at once | pass (2.5 s, including the screen read) | `pair4-retry-reconnected-phone.png` |
| PAIR-4: SIGSTOP drops to offline; CONT brings it back | pass with a note: offline after 64 s, back 2 s after CONT | `pair4-sigstop-offline-phone.png`, `pair4-sigcont-back-phone.png` |
| PAIR-4: kind shown | pass: Wi-Fi on 10.0.2.2; after the SIGSTOP the tablet reconnected through the host's Tailscale address (from S-C2) and showed "Connected through Tailscale" | `pair4-tailscale-tablet.png` |
| PAIR-5: revoke shows the dialog, the card says "Removed", no reconnect attempts | pass (phone and tablet); no TCP connection 35–40 s after | `pair5-revoked-dialog-phone.png`, `pair5-removed-p6-phone.png`, `pair5-revoked-dialog-tablet.png`, `pair5-removed-t5-tablet.png`, `pair5-revoke-netstat-*.txt` |
| PAIR-5: access set to view: "View only" within one reconnect, and saved | pass (phone and tablet); back to full also works | `pair5-access-view-p6-phone.png`, `pair5-access-view-store.txt`, `pair5-access-view-t5-tablet.png`, `pair5-access-full-again-p7-phone.png` |
| PAIR-5: write controls hidden when view only | pass for the wave 1 screens: P7/T5 hide New and Open another folder, the ⋮ menu has only local items. New session, Allow/Deny, Save and kill are on wave 2–5 screens (still mock) | `pair5-view-only-p7-phone.png`, `pair5-view-only-menu-phone.png` |
| COMP-1: two computers, live counts | pass: 5 sessions / 2 need you / 3 projects each. The fake has 3 terminals and 2 chats, so FEATURE_MAP's "6" is a miscount | `comp1-two-computers-phone.png`, `comp1-two-computers-tablet.png` |
| COMP-1: kill B: its card dims, "Offline since …" | pass | `pair4-comp1-offline-phone.png` |
| COMP-2: P7 lists the 3 folders with counts 4/1/0 | pass | `t5-after-pair-tablet.png`, `pair5-view-only-p7-phone.png` |
| COMP-2: Open another folder: new card within 15 s | pass (3 s) | `comp2-open-folder-new-card-phone.png` |
| COMP-2: a bad path shows the error | pass ("There is no folder … on Office Mac.") | `comp2-open-folder-bad-path-phone.png` |
| COMP-2: Rename survives a restart and leaves the companion unchanged | pass | `comp2-rename-persists-after-restart-phone.png`, `comp2-rename-companion-info.json` |
| COMP-2: Forget removes the card, and S-C1 removes the device from `devices.json` | pass (phone and tablet); P7 failed to leave until fixed | `comp2-forget-devices-json-studio.txt`, `comp2-forget-devices-json-office.txt`, `comp2-forget-back-to-list-phone.png`, `comp2-forget-t5-tablet.png`, `comp2-forget-blank-p7-BUG-before-fix-phone.png` |
| COMP-2: version equals the companion crate (0.7.0) | pass | `pair5-view-only-menu-phone.png`, `t5-after-pair-tablet.png` |
| Access read-only (D-5) | pass | `comp2-access-readonly-phone.png` |
| Wave done: `/dev` no longer needed to reach a computer | pass: every check above ran with pairing only. `/dev` is still covered by `dev_connect_test` | — |

### Known gaps and notes

- **Offline detection** runs on the 15 s ping tick, so a silent computer is dropped 40–55 s
  after its last frame (64 s measured, including screen reads). That is the existing W1-C
  design (Tauri does the same). A finer silence timer can come later.
- **QR scan** is unverified until one scan on a physical device.
- **Android API level**: the emulators run API 35, not 34. The notification dialog, its
  "once" behaviour and Deny were checked there.
- **Re-pairing** leaves the old pairing listed on the computer: the old device id stays in
  its `devices.json`. The phone keeps one entry, as in Tauri; see D-8.
- **Still mock (later waves)**: P1/T1 sessions, the folder bar, the P6 bottom-bar badge, the
  Meters tab and the P9 notification row.
- **iOS**: not run. The Swift channel typechecks (W1-B).
- **REL-1** (reading the Tauri app's tokens) is not wired.
- The pairing chip shows "Wi-Fi — not encrypted" in the mockup's spelling (W1-A question 5).

### Verification pass (adversarial, 2026-12-25)

Re-ran the main paths live on both emulators (fresh install, build 1.1.0+1000005) with two
fakes from `/tmp/pdr-mob`. Evidence: `docs/wave1/verify/`. Fixed:

- **Removed dialog only on the computer screens.** A revoke while on P1, T1, Settings or any
  other screen showed nothing until the person opened Computers. The listener now also sits
  in the app builder (on the router's navigator), so "Removed from {name}" shows on any
  screen (`lib/app/app.dart`, `RemovedComputerListener.dialogContext`).
- **Keyboard covered Connect** on the pairing form (tablet landscape, phone landscape): the
  page has no Scaffold, so it could not be scrolled above the keyboard. `PairPage` now pads
  by the keyboard height.
- **Self-unpair sent the token in the URL** (`?dt=`). It now goes in the JSON body (the
  companion accepts both), and an `https` address is asked over https.
- **Forget could report itself as a removal**: after S-C1 the computer closes the link with
  `bye unpaired`, and a 401 seen before the store forgot the computer would open the Removed
  dialog. Forget now claims that dialog first.
- **Access before the first `hello`**: a view-only computer briefly counted as full access
  between the socket opening and its `hello`. The stored access now holds until the hello.
- Tests: `test/features/computers/ui/verifier_w1_test.dart` (6). `flutter analyze` 0 issues,
  `flutter test` all pass, `tool/compare_all.sh` unchanged.

## Phase 1 (UI with mock data)

Date: 2026-12-24. Every screen P0–P9 and T0–T6b is built from mock data. Navigation works
and each screen has a golden test compared with `design/reference`. Nothing is committed.

### Checks

| Check | Result |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test` | 132 tests pass: goldens, interaction and navigation tests, components |
| `flutter build apk --debug` | OK, `build/app/outputs/flutter-apk/app-debug.apk` (184 MB, all ABIs, JIT) |
| `flutter build apk --release --split-per-abi --target-platform android-arm64` | OK, signed with the debug key, `app-arm64-v8a-release.apk` 18.1 MB (18,103,777 bytes) |
| `flutter build ios --simulator --debug` | OK, `build/ios/iphonesimulator/Runner.app`, no signing |
| Debug APK on emulator-5554 (phone) and emulator-5556 (tablet, landscape) | Installed and launched as `com.zico.playdown.mobile.dev`. Screenshots are in `docs/device-shots/`. `com.zico.playdown.mobile` and `dev.playdown.mobile.spike` were not touched. |

### Similarity per screen

`app` = the screen without the status bar and gesture bar (for T0, the whole image), from
`tool/compare_all.sh` with tolerance 16. "Before" is the state after the screen-group audits;
"now" is after the shared-component changes listed below.

| id | group | app before | app now | change | full now |
|---|---|---|---|---|---|
| P0 | phone_a | 98.28 | 98.28 | +0.00 | 97.47 |
| P1 | phone_a | 93.33 | 93.33 | +0.00 | 93.12 |
| P1b | phone_a | 94.44 | 94.60 | +0.16 | 94.23 |
| P2 | phone_a | 95.65 | 95.65 | +0.00 | 96.19 |
| P3 | phone_a | 94.77 | 94.77 | +0.00 | 95.42 |
| P3b | phone_a | 95.94 | 95.94 | +0.00 | 96.45 |
| P3c | phone_a | 91.52 | 91.52 | +0.00 | 92.48 |
| P4 | phone_b | 92.48 | 92.59 | +0.11 | 93.41 |
| P4a | phone_b | 85.04 | 85.04 | +0.00 | 86.80 |
| P4b | phone_b | 98.37 | 98.37 | +0.00 | 98.57 |
| P4c | phone_b | 83.49 | 83.49 | +0.00 | 85.55 |
| P4d | phone_b | 96.59 | 96.59 | +0.00 | 97.01 |
| P4e | phone_b | 94.56 | 94.63 | +0.07 | 95.30 |
| P5 | phone_b | 96.97 | 96.97 | +0.00 | 97.35 |
| P5b | phone_b | 96.30 | 96.30 | +0.00 | 96.76 |
| P6 | phone_c | 94.82 | 94.80 | -0.02 | 95.35 |
| P7 | phone_c | 95.17 | 95.17 | +0.00 | 95.68 |
| P7b | phone_c | 95.03 | 95.03 | +0.00 | 95.55 |
| P7c | phone_c | 95.09 | 95.09 | +0.00 | 95.70 |
| P8 | phone_c | 96.92 | 97.06 | +0.14 | 97.43 |
| P9 | phone_c | 90.36 | 90.36 | +0.00 | 91.56 |
| T0 | tablet_a | 92.52 | 92.52 | +0.00 | 92.52 |
| T1 | tablet_a | 97.24 | 97.25 | +0.01 | 96.13 |
| T2 | tablet_a | 97.35 | 97.36 | +0.01 | 97.59 |
| T3 | tablet_b | 96.18 | 96.36 | +0.18 | 96.67 |
| T3b | tablet_b | 94.70 | 94.85 | +0.15 | 95.29 |
| T3c | tablet_b | 95.35 | 95.38 | +0.03 | 95.74 |
| T3d | tablet_b | 96.64 | 96.71 | +0.07 | 96.96 |
| T3e | tablet_b | 95.55 | 95.62 | +0.07 | 95.96 |
| T4 | tablet_b | 95.75 | 95.78 | +0.03 | 96.11 |
| T5 | tablet_a | 96.15 | 96.16 | +0.01 | 96.45 |
| T6 | tablet_a | 97.49 | 97.50 | +0.01 | 97.68 |
| T6b | tablet_a | 96.43 | 96.44 | +0.01 | 96.74 |

Boxes, colours, radii and row positions are within 1–2 px on every screen. Most of the
remaining gap is text: the references were captured in Chrome on macOS, where Roboto is not
installed, so the text is San Francisco. The goldens use Roboto, which is what the mockup CSS
asks for and what Android draws. Text pixels therefore count as misses, and some lines wrap
at different words. That moves P4a, P4c and P9 the most.

### Shared changes made in this pass

- **Theme line heights** (`lib/app/theme/theme.dart`): the theme now uses a `Typography` with
  no line heights. Material's 2021 typography had been giving every text style without a
  height (CSS `line-height: normal`) a height of 1.43–1.5 inside Material, InkWell, TextField
  and sheets. The local workarounds are removed: `PhoneATextFix` (phone_a),
  `CssLineHeights` (phone_b) and `TaTextReset` (tablet_a).
- **`PdTap`** now keeps the inherited text style, and **`showPdDialog`** uses `PdText.body`.
  Chrome components can take their own `onTap` again.
- **Markdown inline text** (`lib/ui/chat/markdown.dart`) uses a forced strut with the
  block's line height, like the CSS line box. A list item that holds only an inline code chip
  (README "pnpm install") no longer collapses.
- **Shadows**: new `PdShadowBlur` tokens convert CSS blur to Flutter
  (`blurRadius = (css / 2 − 0.5) / 0.57735`). They are used by the FAB, FAB menu, menu,
  dialog, banner, toast, send bar and tab drag ghost; tablet_b's `cssBlur` now calls them.
  `goldenScreen` draws blurred shadows by default (`realShadows: true`).
- **Emoji in tests**: `PdFonts.sansFallback` names Apple Color Emoji / Noto Color Emoji.
  `test/support/fonts.dart` loads Apple Color Emoji from `/System/Library/Fonts` when it
  exists. ✅ 🔄 ⏳ now draw in the chat tables, so the column splits are closer.
- **Icons**: `PdIcons.list` is now `Icons.format_list_bulleted` (round dots, like `i-list`).
  phone_b's local override is removed.
- **`PdRowCheckMark`** is the thin-stroke ✓ from phone_b; phone_b now uses it.
- **`PdCheckRow.onTap`** handles a tap anywhere on the row; P2 now uses it instead of its
  own wrapper.
- **`PdChipRow`**: the padding moved into the scroll view, so a chip that doesn't fit runs
  into the right padding as in CSS. P3b now uses `PdChipRow`.
- **`PdThemeTile`**: the preview fills the tile and the label is centred. tablet_a's local
  `_ThemeTile` is removed; P9 gets the same fix.
- **`PdKbd`** draws ↑ ↓ ← → as icons. tablet_a's local `KeyChip` is removed.
- **`PdStepSlider`**: tapping a label picks its stop.
- **`PdProcessRow`**: the value is always muted (`.proc .v` outranks `.t-warn`).
- **Router**: `/gallery` routes exist only in debug builds.
- **System insets on tablets** (`TabletShell`, tablet_a `TabletScaffold`, tablet_b
  workspace): the bottom and side insets are now applied. On the tablet emulator the
  composer (T3) and the notes send bar (T3b) had been under the gesture handle. Goldens are
  unchanged, because the mockup's tablet frame has only the status bar.

All goldens were regenerated after these changes and checked against the scores above: no
screen lost more than 0.02.

### Not changed (reasons)

| Request | Why not now |
|---|---|
| Draw icons from the mockup's SVG paths (chat, history, terminal, bell, search, back, split, topbar, branch, upload, photo, palette, link, mute; rail set) | This is a cross-app decision: either a small painted-icon set in `lib/app/icons.dart`, or keep Material. No Material glyph is meaningfully closer. Proposed for phase 2 polish; tablet_b's `glyphs.dart` is a starting point. |
| Meter widgets: CSS line heights and an 8 px gap after a bar (`PdMeterCard`, `PdStatTiles`, `PdMeterLine`, `PdMeterBar`) | The screens use local, already-matched copies (phone_b `p5b.dart`, phone_c P7b, tablet_b side panels). Moving them to the shared widgets is a refactor with a regression risk and no pixel gain; do it together with the phase 3 data wiring. |
| `PdCodeView` left-only padding and a 20.625 px line pitch | No screen uses `PdCodeView`. P8 and T3b use local code-line widgets that already match. Merge them when the editor gets real data. |
| `PdSettingsRow` taking an icon widget or angle | P9 works with phone_c's overlay. Small API change, left for phase 2. |
| `PdToolbarButton` / `PdSendBar` taking a widget icon, and `PdFindBar` working in narrow panes | tablet_b has working local versions (`glyphs.dart`, wrapped find bar). Merge them with the icon decision above. |
| `TabletShell` with `onSplit`/`onHideBar` and `PdFolderBar` | The screens use their own scaffolds (tablet_a `TabletScaffold`, tablet_b workspace). One shell should replace them in phase 3. |
| Smaller ✕ on file tabs and the drag ghost; terminal tab icon at 13 px | The difference comes from the SF Mono fallback glyph, not from Flutter. Low value. |
| Markdown table column widths (399/301 vs 418/282 in T3) | They are content-sized as in CSS auto layout. The rest of the difference is glyph widths; recheck once emoji render at Chrome's size. |
| Symbol fallback font for tests (➜ ▾) | No free symbol font in `test/fonts`. On devices the platform falls back by itself. |
| Recapture the references with Roboto installed | A design/foundation decision. It would make the text comparable and raise every score. |

### Known differences

- **Font**: SF in the references vs Roboto in the goldens and on Android (see above). iOS
  uses SF (`CupertinoSystemText`).
- **Emoji** are drawn smaller and a little higher than Chrome draws Apple Color Emoji.
- **Icons**: Material glyphs are heavier or a different shape than the mockup's 1.75–2 px
  stroke icons. Examples: chat, terminal, search, history, `call_split` for branch, filled
  upload, pencil, gauge, palette, link and bell-off; no single four-point star for Auto.
- **Goldens are tied to macOS**: the emoji font is loaded from `/System/Library/Fonts`. On
  Linux CI the emoji draw as boxes and P1b, P4, P4e and T3–T3e would differ.
- **T3b device shot** is opened through the debug gallery (`/gallery/T3b`), because states
  (open editor, find, notes) are not routes.
- The release build warns about `CupertinoIcons` fonts. The app uses none; the warning comes
  from the framework's cupertino package and is harmless.

### Size (Android, release, arm64, debug-signed)

| Item | Size |
|---|---|
| `app-arm64-v8a-release.apk` (file) | 18.1 MB |
| `lib/arm64-v8a/libflutter.so` (engine, stored uncompressed) | 11.6 MB (5.4 MB gzip) |
| `lib/arm64-v8a/libapp.so` (Dart AOT, stored uncompressed) | 6.1 MB (2.4 MB gzip) |
| Dart AOT breakdown (`--analyze-size`) | package:flutter 3 MB, playdown_mobile 488 KB, markdown 113 KB, riverpod 111 KB, go_router 74 KB |
| APK recompressed (approximate download size) | 8.2 MB |

The native libraries are stored uncompressed (AGP default, `extractNativeLibs=false`) so the
system can map them directly. That is why the APK file is 18.1 MB while the download is
about 8 MB. The budget in `PLAN.md` (APK arm64 < 12 MB) is met for the download and missed
for the file. Phase 5 options: ship an app bundle (Play delivers about 8 MB), or set
`packaging.jniLibs.useLegacyPackaging = true` (about 8 MB file, but the libraries are
extracted on install and use more disk).

### Memory (debug build, `dumpsys meminfo com.zico.playdown.mobile.dev`)

| Device | Screen, idle | TOTAL PSS | TOTAL RSS | Java heap | Native heap | Private other |
|---|---|---|---|---|---|---|
| emulator-5554 phone 1080x2400 | P1 | 284.3 MB | 383.9 MB | 10.6 MB | 33.9 MB | 201.8 MB |
| emulator-5556 tablet 2560x1600, landscape | T1 | 288.0 MB | 405.8 MB | 9.6 MB | 39.8 MB | 199.6 MB |

These are debug numbers: JIT mode with the kernel snapshot and the VM service. About
200 MB of "Private other" is the Dart JIT heap and code; a release build is far smaller. The
release build could not be measured on these emulators: its package id is
`com.zico.playdown.mobile`, which is the user's installed Tauri app and must not be
replaced. Phase 5 needs a release or profile build type with its own suffix (for example
`.perf`) to check the < 120 MB idle budget.

### Device screenshots (`docs/device-shots/`)

| File | Route | Matches the reference |
|---|---|---|
| `phone-P1.png` | `/` | Yes: search, chips, Needs you card, Working cards, Idle, FAB, bottom nav with badge |
| `phone-P4.png` | `/session/wave-2-build` | Yes: app bar, bubble, tool row, table with emoji, composer above the gesture bar |
| `phone-P6.png` | `/computers` | Yes: three computer cards, CPU/RAM colours, Retry, FAB |
| `phone-P9.png` | `/settings` | Yes: notifications banner, switches, battery note, theme tiles |
| `tablet-T1.png` | `/t` | Yes: rail, folder bar, card grid, Idle |
| `tablet-T3.png` | `/t/folder/web-app` | Yes: file tree, mixed tabs, chat table, composer (now above the gesture handle) |
| `tablet-T3b.png` | `/gallery/T3b` | Yes: Outline panel, editor toolbar, find bar, git gutter, note, send bar |

The device is 411 dp wide (phone) and 1280x800 dp (tablet), so the layout is the same as
the mockup but with more space. Text is in the platform font (Roboto).

### What phase 2 needs

1. **Protocol / data layer in Dart**: pairing (QR + code), LAN/Tailscale link, several
   computers, sessions, the Claude chat stream, permissions, file read/write, search,
   outline, meters and terminal. Start with the understand step over `playdown/src/remote`,
   `mobile/src-tauri/src/*` and `playdown-remote/src/*` (see `PLAN.md`).
2. **Providers to replace**: `lib/data/mock/providers.dart` and `Mock.*` are the only data
   sources. Each screen reads from them, so phase 3 can swap providers screen by screen.
3. **One tablet shell**: replace tablet_a `TabletScaffold` and the tablet_b workspace
   scaffold with `TabletShell`, adding `onSplit`, `onHideBar` and `PdFolderBar` with an
   active tab.
4. **Merge the local copies** into shared components once real data flows: meters, code
   lines, toolbar and send-bar icons, settings row icon angle, process row.
5. **Icon decision**: a small painted icon set from the mockup SVGs, or keep Material.
6. **Terminal**: the xterm renderer is not built yet; T4 and the terminal sessions show
   static lines.
7. **Release builds to measure**: add a build type with its own suffix for release-mode
   RAM and startup checks, and use an app bundle for the size budget.
8. **Golden portability**: if CI runs on Linux, vendor an emoji font with a licence that
   allows it, or mark the emoji goldens as macOS-only.

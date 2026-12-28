# Feature map and build order (phase 2 + 3: protocol and live wiring)

Status 2026-12-25. This file covers every feature the Flutter app still lacks. For each one it gives
the design screens, the protocol, the Tauri reference, the packages, the server gaps, the fake
gaps and an acceptance check. A build order in waves follows, then the decisions only the user
can make. **Performance work is out of scope** (that is phase 5). Where a choice affects speed,
this file picks the simplest correct behaviour.

Sources: the five domain research reports (pairing, sessions, terminal and chat, files,
meters/settings/notifications), all read-only over the reference checkouts. Anything not read
straight from code is marked INFERRED.

Path prefixes:

| Prefix | Path | What |
|---|---|---|
| **FL** | `/Volumes/Projects/PLAYDOWN/playdown-mobile` | this app |
| **MK** | `FL/design/mockup.html` | approved design v5 |
| **PD** | `/tmp/pd-sync` | desktop Playdown + the Tauri mobile app (reference checkout) |
| **TR** | `PD/mobile/src-tauri/src` | Tauri app, Rust side |
| **PR** | `/tmp/pdr-sync` | companion `playdown-remote` (reference checkout) |
| **FB** | `PR/tests/fake_bridge.py` | fake desktop used for live tests |

"Desktop change" means the Playdown repo (checked out at PD). "Companion change" means the
playdown-remote repo (checked out at PR). The checkouts under /tmp are references. Server work
happens in the real repos and then gets pulled into the checkouts.

---

## 0. What exists today

- **Live:**
  - `/dev` connect screen (address + per-run token, `FL/lib/screens/dev/dev_connect.dart`).
  - `PdLink`/`LinkHub` (`FL/lib/data/link/link.dart`): one link per computer, ping 15 s,
    drop after 40 s of silence, backoff 1→10 s, socket closed 30 s after going to the
    background, `refused`/`revoked` never retried.
  - Chat sync v2: engine, store, paging, send with `cid`, Stop, mode/model menus, and the
    first-question / permission / plan cards (`FL/lib/data/sync/**`, `FL/lib/ui/chat/live_chat.dart`).
- **Mock only:** every other screen. They read `FL/lib/data/mock/cubits.dart` / `Mock.*`.
- **Packages:** `flutter_bloc`, `go_router`, `markdown`, `path_provider`, `sqflite`. No QR,
  crypto, secure storage, terminal, picker, speech, notification or editor package yet.
- **Platform:**
  - Android manifest has only `INTERNET` + `usesCleartextTraffic="true"`.
  - `MainActivity.kt` is empty.
  - `ios/Runner/Info.plist` has no camera, local-network or background keys.
- **Blocker for files and meters during development:** `rpc` works only on a paired-app connection
  (`?dt=`). The `/dev` token connection gets `not available on this connection`
  (`PR/src/web.rs:553-562, 693-701`). Every live check from wave 1 on uses a paired app.

---

## 1. Live test harness (used by every acceptance check)

```sh
# L0: one fake computer (fake desktop + real companion) on the host
cd /tmp/pdr-sync && cargo build
tests/fake_up.sh /tmp/pdr-fake.A 7499          # prints folder, port, token, stop line
D=/tmp/pdr-fake.A
# The emulator reaches the host at 10.0.2.2:7499 (RFC1918, so allowed_host passes; the
# companion classifies it as "lan").

# L1: open pairing and read the code
echo '{"cmd":"pair","open":true}' >> $D/ctl
grep '"event":"pairing"' $D/out.jsonl | tail -1        # app.code, app.link (playdown://pair?...)
# after the app sends /pair:
grep '"event":"request"' $D/out.jsonl | tail -1        # pid, confirm (6 digits), via
echo '{"cmd":"decide","pid":1,"approve":true,"access":"full"}' >> $D/ctl

# L2: a second computer
tests/fake_up.sh /tmp/pdr-fake.B 7500     # same host name until companion --name exists (S-C3)

# L3: fake desktop controls (file read and removed every 0.5 s)
echo 'busy on' > $D/cmd ; echo '!close win-1' > $D/cmd ; echo '{...any json line...}' > $D/cmd

# L4: companion supervisor controls
echo '{"cmd":"revoke","id":"<deviceId>"}' >> $D/ctl            # deviceId: "devices" line in out.jsonl
echo '{"cmd":"access","id":"<deviceId>","access":"view"}' >> $D/ctl

# L5: outages
kill -STOP $(cat $D/companion.pid)   # computer asleep (CONT to wake)
kill $(cat $D/fake.pid)              # Playdown closed, companion still up
kill $(cat $D/companion.pid)         # computer offline; restart with tests/fake_up.sh $D 7499

# Screens: adb -s emulator-5554 exec-out screencap -p > shot.png   (phone)
#          adb -s emulator-5556 ...                                  (tablet, landscape)
```

Every wave also has to pass:
- `flutter analyze` with 0 issues;
- `flutter test` green;
- `tool/compare_all.sh`, with no screen falling below its score in `docs/STATUS.md`.

Screens must read data through feature providers. Golden tests override those providers with
the mock fixtures (`ProviderScope(overrides: …)`), so goldens stay deterministic.

---

## 2. Feature catalogue

Format per feature: **Design** · **Protocol** · **Tauri ref** · **Packages** · **Server gap** ·
**Fake gap** · **Accept**. Server gap ids (S-Cn companion, S-Dn desktop) and fake gap ids (FB-n)
point to sections 3 and 4.

### 2.1 Pairing, computers, link

#### PAIR-1 Welcome and first-open notification permission (P0)
- **Design:** MK:547-571. Hero, "Pair a computer". The Android notification dialog shows at first
  open, before pairing. A refusal does not block; P9 can ask again. P0 is the start route while
  no computer is saved (INFERRED).
- **Protocol:** none.
- **Tauri ref:** none at first open. Asked only on "Keep connected" (`PD/src/tablet/Settings.svelte:62-64`)
  through `requestNotify` (`PD/mobile/src-tauri/gen/android/app/src/main/java/com/zico/playdown/mobile/Alerts.kt:105-119`).
- **Packages:** native channel `pd/platform` (`canNotify`, `requestNotify`,
  `openNotificationSettings`), or `permission_handler` (decision D-1). Manifest `POST_NOTIFICATIONS`.
- **Server gap:** none. **Fake gap:** n/a.
- **Accept:**
  - Fresh install on the API 34 emulator: the dialog appears once on P0.
  - Deny: the app keeps working.
  - After a computer is saved, cold start opens P1, not P0.

#### PAIR-2 Pairing flow: QR, code, confirm digits (new screens; design gap)
- **Design:** P6 FAB "Add computer" (MK:1007), T5 "Add" (MK:1291), P0 "Pair a computer". No pairing
  screens are drawn. Per D-3, port the Tauri stages in v5 components:
  - Add (Scan QR / Enter code manually: Address, Code, This device's name);
  - Scanner;
  - Connecting ("Reaching a or b", Cancel);
  - Waiting: "Approve on "{computerName}"", digits shown as `123 456`, "Press **Approve** on the
    computer only if it shows this same number.", chip "Tailscale — encrypted" or
    "Wi‑Fi — not encrypted" (warn style) plus the address, Cancel;
  - Done: "Paired with X", "Full access." / "View only.";
  - Error: "Couldn't pair" + text, Back / Try again.
  Back during pairing cancels.
- **Protocol:**
  - QR / link: `playdown://pair?c=K7Q2-9XMF&a=<ip:port>…&n=<name>`, at most 6 `a`
    (`PR/src/control.rs:115-118`).
  - `GET /info` → `{name, proto:3, version, pairing}`. No key needed (`PR/src/web.rs:327-338`).
  - `POST /pair` body ≤ 4096 bytes `{code, deviceName, platform, nonce}`. Nonce is 8–64 chars of
    `[A-Za-z0-9_-]` (`web.rs:355-359`).
  - The server waits up to 120 s for a person, so the client should wait 135 s. Cancel = close
    the connection.
  - Answers: 200 `{token, access, deviceId, computerName}`; 400 `bad_request`;
    403 `invalid_or_expired`|`declined`; 408 `timeout`; 409 `cancelled`|`full`; 429 `busy`
    (`web.rs:380-395`, `control.rs:447-468`).
  - Code: 8 chars of `ABCDEFGHJKMNPQRSTUVWXYZ23456789`, dash/space/case ignored. The window
    lasts 10 min; 5 wrong codes close it (`PR/src/pairing.rs:15-27`).
  - Digits = first 4 bytes of `SHA-256("<CODE upper, no dash>:<nonce>")`, big-endian,
    mod 1 000 000, zero-padded to 6. Vectors: `K7Q2-9XMF`+`nonce-a` → `129724`;
    + `0123456789abcdef0123456789abcdef` → `302636` (`pairing.rs:33-37, 193-200`).
- **Tauri ref:**
  - Parsers: `PD/src/tablet/paircode.ts:11-34`. Error texts: `paircode.ts:37-62`.
  - Screens: `PD/src/tablet/TabletApp.svelte:233-346, 526-577`.
  - Rust side: `TR/pair.rs:16-125` (`reach()` tries `/info` per address, connect 3 s, read 4 s;
    `proto<2` → `update_playdown`; `pairing!=true` → `invalid_or_expired`); limits at
    `TR/lib.rs:36-73` (code ≤ 32, deviceName ≤ 200, 1–6 addresses each passing `allowed_host`).
  - Cancellable 135 s HTTP: `TR/http.rs`.
  - Device name default: Android model, saved as `pd-device-name`.
- **Packages:** `mobile_scanner` (QR; unbundled ML Kit, INFERRED); `crypto` (SHA-256);
  `Random.secure` for the nonce; `dart:io HttpClient` (cancel = `close(force:true)`); device
  model through the native channel. Manifest `CAMERA`; iOS `NSCameraUsageDescription`,
  `NSLocalNetworkUsageDescription`.
- **Server gap:**
  - none required;
  - optional S-C2 (current addresses in `hello` / `/info`);
  - S-C3 (`--name`, test only).
- **Fake gap:** FB-1 (scripted approve helper). Via is always `lan` locally; Tailscale cannot be
  exercised.
- **Accept:**
  - Unit: both digit vectors; `parsePairLink` / `parseAddrs` / `allowedHost` / `kindOf` cases
    ported from `TR/pair.rs:131-160`; every error code maps to its text.
  - Live (L0+L1): Enter code with `10.0.2.2:7499`.
    - The app's digits equal `confirm` in the `request` line.
    - `decide` with full → Done "Full access.".
    - The computer appears in P6 "Connected · Wi‑Fi · Full access".
  - Repeat with:
    - `"approve":false` → "declined" text;
    - `{"cmd":"pair","open":false}` while waiting → "cancelled";
    - no decision for 120 s → "timeout";
    - a wrong code → "invalid_or_expired";
    - Cancel in the app → the companion logs the request as `left`.
  - QR: covered by the unit test of the link, plus one physical-device scan of the `app.qr` /
    `app.link` from L1 (the emulator camera is not reliable).

#### PAIR-3 Saved computers and token at rest
- **Design:** implied by P6/T5 lists, P7 Rename / Forget / Keep connected, "Offline since 13:10".
- **Protocol:** the token is shown once. Keep `token, deviceId, computerName, access,
  addrs[{addr,kind}]`.
- **Tauri ref:**
  - `TR/store.rs`: `computers.json`, atomic `.tmp`+rename, mode 0600.
  - Token stored `"sealed:"+base64(iv12‖AES-GCM)` with the AndroidKeyStore alias
    `playdown-tokens` (`Alerts.kt:57-93`). A token that will not unseal drops that computer.
  - `add()` replaces an entry with the same name and a shared address (`store.rs:137-146`).
  - `set_access()` writes `hello.view_only` back. `forget()` is local only.
- **Packages:** native Keystore/Keychain channel with the same alias and format (makes REL-1
  migration possible), or `flutter_secure_storage` (D-1). Metadata as JSON in app support dir.
- **New phone fields:** `alias` (Rename), `keepConnected` (per computer, default true per
  `FL/lib/data/models.dart:42`), `lastOnline`, `lastAddr`, `version`, `proto`.
- **Server gap:** none. Note: `deviceId` changes on every re-pair, so chats stored under the old id
  are orphaned (INFERRED). Accepted for now; see D-8.
- **Fake gap:** none (the same folder and port keeps `devices.json`).
- **Accept:**
  - Pair, kill and restart the app: the computer is still listed and reconnects with no pairing.
  - `adb shell run-as com.zico.playdown.mobile.dev cat files/…/computers.json` shows `sealed:`,
    never the raw token.
  - Re-pair the same fake: one entry, not two.

#### PAIR-4 Multi-address link, which address answered, LAN vs Tailscale
- **Design:**
  - P6 status lines "Connected · Tailscale · Full access", "Connected · Wi‑Fi · …",
    "Offline since 13:10 · View only" + Retry (MK:981-1015).
  - T5 "Connected through Tailscale · Full access · Companion 0.7.0" (MK:1298).
  - T2 / P3b pickers show the kind per computer.
- **Protocol:**
  - `ws://<addr>/ws?dt=<token>`; 401 on upgrade = removed.
  - `GET /auth?dt=` → 204 or 401 (`web.rs:477-487, 504-511`).
  - `hello {tailscale, version, proto, view_only, device}` (`web.rs:573-584`).
  - Ping ≤ 15 s; the companion closes after 45 s of silence.
- **Tauri ref:**
  - `TR/link.rs:91-104` tries the stored order with a 4 s connect each, 401 → `revoked`.
  - `allowed_host` / `kind_of` at `TR/pair.rs:16-47`.
  - Foreground health check on visibility/online at `PD/src/remote/link.svelte.ts:256-312`.
- **Flutter work:**
  - `LinkTarget` becomes a list of addresses. Try the last good address first, then the rest in
    stored order.
  - `LinkStatus` gains `addr`, `kind`, `tailscale`, `device`.
  - `retryNow()` resets the backoff.
  - `LinkHub.paused(keep:)` keeps keep-connected computers open (used in wave 6).
  - Record `lastOnline`.
- **Packages:** none (`dart:io`). `connectivity_plus` is optional (network-change recheck; deferred).
- **Server gap:** S-C2 (addresses frozen at pairing go stale on DHCP or Tailscale change);
  S-C4 (Playdown-closed signal).
- **Fake gap:** cannot make one address reachable and another dead with real Tailscale. Simulate
  with a dead first address (`10.0.2.2:1`) plus a live second one.
- **Accept:**
  - Store `[10.0.2.2:1, 10.0.2.2:7499]` by hand-typed pairing: it connects and shows the second.
  - L5 kill companion → card "Offline since HH:MM" + Retry. Restart → Connected within one
    backoff step. Retry reconnects at once.
  - SIGSTOP → dropped after 40 s and shows offline. CONT → back.

#### PAIR-5 Removed and access change; view-only
- **Design:** access shows in status lines; P7 ⋮ "Access (view only / full)" (MK:1041). No
  "removed" screen is drawn. Port Tauri's dialog "Removed from {name}" ("That computer no longer
  lists this device. Pair again from Settings ▸ Devices ▸ Pair a device.", "Back to computers").
- **Protocol:**
  - Revoke or access change closes the socket with no reason frame (`web.rs:644-655`). On
    reconnect, 401 = removed; otherwise a new `hello.view_only`.
  - View-only devices get `input/resize/open/close/rename` and `ui_*` writes dropped silently,
    `rpc` writes refused with "this device is view-only", `ui_send` refused with
    `ui_ack why:"readonly"` (`web.rs:68-78, 797-807`).
- **Tauri ref:** `TabletApp.svelte:381-390, 449-457, 483-523`; access write-back `TR/link.rs:66-71`.
- **Packages:** none.
- **Server gap:**
  - Access toggle on the phone is impossible today (D-5; options S-C6 self-downgrade, or an
    upgrade request kind);
  - optional S-C5 reason frame.
- **Fake gap:** none (real companion `ctl`). `ws_check.py` does not assert revoke or access
  (not needed by the app).
- **Accept:**
  - L4 revoke → dialog appears, P6 shows "Removed"; `companion.log` shows no repeated connect
    attempts.
  - L4 access view → within one reconnect the status shows "View only" and the store is updated.
  - Every write UI is hidden: New session, Allow/Deny, ⋮ write items, Save, FAB, kill.

#### COMP-1 Computers list (P6, T5 left pane)
- **Design:** MK:981-1015, 1291-1296.
  - Card: avatar, name (alias or `computerName`), status dot + line, "N sessions · N needs you ·
    N projects", CPU / RAM coloured (wave 5), chevron.
  - Offline card at .75 opacity + Retry; FAB "Add computer"; gear → Settings.
  - T5: tonal "Add", current card outlined.
- **Protocol:** link status, `sessions` (count, `status=="blocked"`), `workspaces` count. CPU/RAM:
  see MET-1.
- **Tauri ref:** `TabletApp.svelte:412-441` (only chips per stored address, no live state).
- **Packages:** none.
- **Server gap:** S-C4 (otherwise a computer with Playdown closed shows stale counts as Connected).
- **Fake gap:** two instances share one host name until S-C3 / FB-1.
- **Accept:**
  - L0+L2 both paired: two cards with live counts matching FB (A: 6 sessions / 2 needs you /
    3 projects).
  - Kill B → its card dims with "Offline since …".

#### COMP-2 Computer detail (P7 tabs + ⋮, T5 right pane)
- **Design:** MK:1017-1043, 1297-1305.
  - Tabs Projects / Meters / Sessions.
  - Project cards: name, mono path, "open", "branch · N sessions · N needs you", Files / Search /
    New. A recent folder row with Open. "Open another folder…".
  - ⋮: Rename, Access, Keep connected (per computer), Companion version, Forget.
- **Protocol:**
  - Projects: `workspaces {ws, root, name, open, sessions, blocked}`.
  - "Open another folder…" → rpc `workspace_open {path}` (write) → `{ws, existing}`. Then wait
    for that `ws` in `workspaces` (15 s). Errors: "the folder must be a full path", "no such
    folder", "not a folder".
  - Version: `hello.version`.
  - Forget: local only (no app unpair endpoint; `/api/unpair` is for browser cookies, `web.rs:306-324`).
- **Tauri ref:**
  - `TabletApp.svelte:125-209, 226-230, 443-525`.
  - `PD/src/tablet/project.ts` (`pd-recent:<computer>` ≤ 8, `pd-seen:<computer>` ≤ 12).
  - "There is no folder X on Y".
- **Packages:** none.
- **Server gap:**
  - S-D2 branch in `workspaces`;
  - S-C1 app self-unpair (D-6);
  - Rename is a local alias; there is no protocol for it.
- **Fake gap:** no branch; `workspace_open` exists (FB:657-672).
- **Accept:**
  - P7 lists FB's 3 folders with counts 4/1/0.
  - "Open another folder…" with a path inside the fake folder → a new `win-3` card within 15 s.
  - A bad path shows the error text.
  - Rename persists across restart and does not change the companion's view.
  - Forget removes the card. With S-C1, `devices.json` no longer lists the device.
  - Version equals the companion crate version.

### 2.2 Sessions

#### SESS-1 Live session index across computers (data for P1, T1, P2, P4a, folder bar)
- **Protocol:**
  - `sessions [{id, label, title?, custom?, status idle|working|blocked|done, kind?:"claude-ui", ws}]`
    and `workspaces`, replayed after `hello` and resent on every change (`PD/BRIDGE_PROTOCOL.md:30-38`;
    `PD/src-tauri/src/bridge.rs:20-37, 338-392`).
  - Display name = `custom || title || label`.
  - Status mapping: `blocked`→Needs you; `working`→Working; `idle` and `done`→Idle. A
    `working→done` transition is "Finished" (used in wave 6).
  - Key everything by computer + id. Folders are keyed by computer + `root`, since `ws` labels
    are not stable.
- **Tauri ref:** one computer at a time (`PD/src/tablet/Dock.svelte:72, 235-257`). There is no
  cross-computer index.
- **Packages:** none. Cache the last `workspaces` per computer (sqflite) so P2 / P3b can show an
  offline computer's folders.
- **Server gap:**
  - S-C4 Playdown-closed flag;
  - S-C7 `hello.home` for `~/…` paths (fallback, INFERRED: rewrite `/Users/<x>/`, `/home/<x>/`).
- **Fake gap:** FB-2 (`status <id> <st>` command, `done`, c2 streamer broadcasting its
  working/idle).
- **Accept:** with L0+L2, P1 shows A's and B's rows, Needs you = blocked rows from both, and
  computer · folder on each `where` line. `echo 'status t1 blocked' > $D/cmd` moves t1 into
  Needs you within 1 s.

#### SESS-2 P1 Sessions home and T1 cards
- **Design:**
  - P1 (MK:574-618): search, "Filter · N", removable filter chips; sections Needs you / Working /
    Idle (Idle collapsed by default with a Show toggle).
  - Card: avatar with status dot, title, "UI" badge, computer · folder, preview line, time.
  - FAB "New session"; bottom nav badge = needs-you count.
  - T1 (MK:1184): rail Home badge, 3-column grid. Needs-you cards have no buttons; a tap opens
    the folder tab with that session active.
- **Protocol:**
  - Preview "Allow Bash: `pnpm test`?" needs pending detail. Today it is only in a `ui` event
    after `ui_attach` (`pending[] {r,n,v,d,cmd,diff,always,q,plan}`).
  - Workflow progress "phase 3 of 7 · 1h 2m" needs the `wf` tool row.
  - Time ("now", "2m") has no source.
- **Tauri ref:** Dock sections (`Dock.svelte:235-257`).
- **Packages:** none (relative time by hand).
- **Server gap:**
  - S-D1 (`pv`, `wf`, `since`, `agent` on session rows) for preview, progress, time and the
    agent-terminal icon;
  - fallback until S-D1: no preview line, client-side time of the last status change.
- **Fake gap:** FB-2, FB-3 (pending variants), and S-D1 fields once the desktop has them.
- **Accept:**
  - Sections and counts match FB.
  - The c1 card shows the Bash preview (via S-D1 `pv`, or the SESS-3 peek).
  - Tapping a card opens P4 for that computer + session.
  - Tablet: tapping opens T3 on that folder with the tab active.

#### SESS-3 Allow / Deny from the P1 card
- **Design:** P1 card Allow (filled) / Deny (MK:584-593). T1 has none.
- **Protocol:**
  - `{op:"ui_allow", id, req, always?, mode?, answers?}`, `{op:"ui_deny", id, req, message?}`.
    `req` = `pending[].r`.
  - No reply. Success = the next `sessions` row leaves `blocked`. A stale `req` is silently
    ignored (`PD/src/lib/claude-ui/remote.ts:515-531`).
  - Show buttons only for a simple request (has `r`, no `q`, no `plan`) and full access
    (`TR/monitor.rs:81-90`). Otherwise a tap opens the chat. Terminals have no pending.
- **Tauri ref:** `TR/monitor.rs:245-266` (attach, read `pending`, detach, 3 s wait).
- **Packages:** none.
- **Server gap:**
  - S-D1 `pv`, so the card can work without attaching;
  - optional S-D4 answer event.
  - Interim (INFERRED): `ui_attach {v:2, have}` from the chat store, read `pending`, then
    `ui_detach`.
- **Fake gap:** FB-3 (re-arm pending; question / plan samples).
- **Accept:**
  - Allow on c1 → within 1 s c1 leaves Needs you, and `fake.log` shows `ui_allow req=p1`.
  - After `pend c1 question`, the card shows no buttons and opens the chat.
  - A view-only device shows no buttons.

#### SESS-4 Search and P2 filter sheet
- **Design:** MK:654-676.
  - Status chips.
  - Tri-state check per computer with nested folders (name, mono path, count); an offline
    computer is dimmed with an "offline" tag.
  - Reset; "Show N sessions".
- **Protocol:** `workspaces` + link state. Search is client-side over name, folder and computer.
- **Tauri ref:** none.
- **Packages:** none (filters persisted in sqflite / prefs).
- **Server gap:** S-C7 (home path). **Fake gap:** none beyond L2.
- **Accept:**
  - Filter to B only → P1 shows only B's rows, and the chip "B ✕" removes the filter.
  - Kill B → B shows offline with its cached folders.
  - Search "build" finds t2.

#### SESS-5 New session (P3, T2) and Where picker (P3b)
- **Design:**
  - P3 (MK:679-702): Where row + Change, segmented Agent | Terminal, "Resume in <folder>"
    (3 rows + All; hidden for Terminal), "Start agent".
  - T2 (MK:1186-1203): Computer column (Tailscale / Wi‑Fi / offline), Folder column,
    "Another folder…".
  - P3b (MK:705-728): computer chips, "Open on X" radios with counts, Recent, "Another folder…"
    (folder browser), "Use <folder>".
- **Protocol:**
  - Agent: `{op:"ui_open", ws?, resume?, title?}`. `ws` is honoured but not documented.
  - Terminal: `{op:"open", ws, agent:false}`.
  - Neither returns an id: wait 8 s for a new id in that `ws` (`Dock.svelte:153-171`).
  - Resume list: `{op:"ui_history", ws?}` → `{ev:"ui_history", cwd, sessions:[{id,t,p,m,sz,rid}]}`,
    at most 60, broadcast to every phone, no `ws` echo. Match `cwd` to `workspaces.root`. No
    answer when the folder is remote, so use a timeout.
  - Resume: if `rid` is set, open that row; else `ui_open {ws, resume:id}`.
  - Folder not open: rpc `workspace_open`.
  - View-only: `ui_open` / `open` dropped. Offer only open folders, no browser, no typed path.
- **Tauri ref:** `Dock.svelte:153-198, 327-348`; `TabletApp.svelte:125-209`; `project.ts`.
- **Packages:** none.
- **Server gap:**
  - S-D3 (`ws` / request-id echo, message count `c`, `cwd` for folders without a window);
  - S-D6a `list_dir` + S-C7 home for the "Another folder…" browser (until then: typed absolute
    path, as Tauri);
  - D-4: what "Agent" means.
- **Fake gap:** FB-4 (`ui_history` honours `ws` / `cwd`, `ui_open` honours `resume` / `title`,
  `open` honours `agent`).
- **Accept:**
  - Start agent in `win-1` → a new "New chat" row appears in win-1 and P4 opens on it within 8 s.
  - Terminal → a new `tN` opens.
  - The Resume list for main shows FB's 2 entries; the one with `rid:c1` opens c1 instead of
    duplicating.
  - Switching folder in P3b refreshes the list.
  - A history request with no answer times out with a message after 10 s (INFERRED value).

#### SESS-6 Resume "All" (P3c)
- **Design:** MK:731-751. Search messages; groups Yesterday / This week / Earlier; row = title,
  quoted first message, "21:40 · 142 messages · feat/projects"; "open" tag.
- **Protocol:** `ui_history` only (`t`, `p` = last prompt, `m`, `sz`, `rid`).
- **Tauri ref:** flat list (`Dock.svelte:327-348`).
- **Packages:** none.
- **Server gap:** S-D3 (`f` first prompt, `c` count, `br` branch, `find` content search, paging
  past 60). Until then show `p`, grouped by `m`, with client filtering over `t` / `p`.
- **Fake gap:** FB-4 (fields, more than 60 rows).
- **Accept:** groups follow `m`; the "open" tag shows on `rid` rows; search filters. With S-D3,
  the counts and branch show.

#### SESS-7 Session screen shell (P4 header, P4a switcher, swipe, P5 menu)
- **Design:**
  - P4a (MK:788-820): chip panel "Open sessions · N" across computers (" · <computer>" suffix);
    swipe left/right switches.
  - P5 (MK:924-948): Rename, Meters, Mute alerts, Stop, Close session.
- **Protocol:**
  - Rename: `{op:"rename", id, name}` (≤ 80 chars after cleaning; empty restores the automatic
    name); confirmed by `custom`.
  - Stop: chat `{op:"ui_interrupt", id}`; terminal: no op (interim `input` with `\x03`).
  - Close: `{op:"close", id}` kills the PTY or the chat.
  - Mute: local (key: chat `meta.sid`, terminal id).
- **Tauri ref:** `Dock.svelte:103-143` (confirm "Close "<name>"? The process will be killed.").
- **Packages:** none.
- **Server gap:** optional S-D5 terminal interrupt.
- **Fake gap:** FB-5 (`rename` / `close` for chat rows).
- **Accept:**
  - Rename t1 → P1 shows the new name; empty restores "Terminal 1".
  - Close t2 → gone from all lists.
  - Stop on c2 while streaming → busy off.
  - P4a lists rows from both computers; tapping switches; swipe switches.

#### SESS-8 Tablet folder bar, mixed tab list, close dialog (T0, T1 rail, T3 frame)
- **Design:**
  - Folder bar: folder name, small computer name, needs-you badge (= `workspaces.blocked`, INFERRED),
    trailing + → T2. Home badge on the rail.
  - T0 legend (MK:1183): session tab icons, ✕; closing a running session → "Keep running" (local
    hide) / "Stop session" (`close`).
  - T3: one mixed list per folder (sessions now; files in wave 4), long-press reorder, "Hide bar".
- **Protocol:** `workspaces`, `sessions.filter(ws)`, `close`.
- **Tauri ref:** `PD/src/tablet/Workspace.svelte:142-204`; `Dock.svelte:295-312`.
- **Packages:** none (`ReorderableListView`).
- **Server gap:** S-D1 `agent` for the agent-terminal icon.
- **Fake gap:** FB-5.
- **Accept:**
  - Tablet: the bar shows A:main (1), A:win-1 (1), A:win-2, plus B's folders.
  - "Keep running" hides the tab while the session stays on Home.
  - "Stop session" removes it on the desktop.
  - Reordering survives a restart.

### 2.3 Chat completeness (protocol already sufficient unless noted)

#### CHAT-1 Pending cards: multi-question, plan, permission
- **Design:** none in-chat (design gap, D-3: port Tauri `Perm.svelte`).
- **Protocol:**
  - `pending.q` = ≤ 4 `{q, h, m (multi), o[≤8]{l,d}}` → `ui_allow {req, answers:{<q>: "l1, l2"}}`;
    Skip = `ui_deny {req}`.
  - Plan → `ui_allow {req, mode:"acceptEdits"|"default"}`.
  - Permission → Yes, "Yes, <always>" (`always:true`), No + optional reason (`ui_deny message` ≤ 2000).
- **Tauri ref:** `PD/src/tablet/phone/chat/Perm.svelte:14-81`.
- **Flutter today:** first question only; picking is disabled when there is more than one
  question; no always / reason / plan modes.
- **Fake gap:** FB-3.
- **Accept:** with `pend c1 question2`:
  - both questions render; Submit is enabled only when each has a pick;
  - `fake.log` shows `answers` joined with ", ";
  - plan card sends `mode`;
  - "Yes, always" sends `always:true`.

#### CHAT-2 Tool rows expanded; workflow card; agent steps
- **Design:** only collapsed rows (MK:153-156, 766, 1218). Expanded = design gap (D-3, port Tauri).
- **Protocol:**
  - Tool row `cmd`, `out`, `diff[[sign,text]]`, `todos`, `plan`, `res`, `kids`, `now`, `ms`,
    `id`, `bg`; `s` = run|ok|err|off; rows `tl`, `think`, `note`, `compact`
    (`BRIDGE_PROTOCOL.md:93-95`).
  - Workflow: `wf {st,nm,tid,ph,cur,nx,more,ag[],tk,tu,ms,el}`.
  - `{op:"ui_steps", id, tool, agent}` → `{ev:"ui_steps", …, count, steps[≤400]}`. Read-only.
    Lost on lag; retry with a 4 s throttle, at most 3 tries.
- **Tauri ref:**
  - `PD/src/tablet/phone/chat/Row.svelte`, `Diff.svelte`, `Workflow.svelte`, `Agent.svelte`;
  - `ctx.svelte.ts:27-121` (open state, steps throttle, local elapsed ticker).
- **Packages:** none.
- **Fake gap:** FB-6 (plan rows, `err` / `off`, `bg`, Agent `now`).
- **Accept:**
  - In c1 the Edit row opens a coloured diff, TodoWrite opens by default, Agent shows nested rows.
  - The workflow card shows phases. "Show all N steps" sends `ui_steps` and lists 12 fake steps.

#### CHAT-3 Pictures (thumbnails and viewer)
- **Design:** none (design gap, D-3).
- **Protocol:**
  - Turn `i`, `ims[]` (≈144 px JPEG data URL, `""` until ready).
  - `{op:"ui_pic", id, k, n}` → `{ev:"ui_pic", …, mime, data}`. Lost on lag, so use a timeout
    with a retry.
  - Accept only `^data:image/(jpeg|png|gif|webp);base64,`.
- **Tauri ref:** `PhoneChat.svelte:196-223, 655-678`; `Turn.svelte:57`.
- **Packages:** none (`Image.memory`, `InteractiveViewer`).
- **Fake gap:** FB-6 (`""` thumbnails, a large image).
- **Accept:** turn `c1-last` shows a thumbnail; a tap opens the viewer; the full picture loads.
  With the fake not answering, a retry/error shows after 10 s.

#### CHAT-4 Composer: attachments, @path, effort, slash list, drafts, voice
- **Design:**
  - P4b (MK:827-840): "Add to message": Photos / Camera as chips; File = picker over this
    project's folder that inserts `@path`.
  - P4d (MK:873-886): "Effort · High", Auto, 5 stops.
  - P4e (MK:899-918): voice row with timer, waveform, live transcript (tentative words grey),
    ✕ / ■ / Send; fallback text.
- **Protocol:**
  - `ui_send {id, text, files?, cid?}`: ≤ 6 files `{name ≤ 200, mime ≤ 100, data b64 ≤ 8 M chars}`,
    text ≤ 64 000, request ≤ 16 MiB. `ui_ack why: big | empty | readonly | busy`.
  - jpeg/png/gif/webp go to Claude as images; others are saved under `~/.playdown/uploads`.
  - `@path` uses rpc `list_dir_tree` (paired only; view-only limited to roots).
  - Effort: `{op:"ui_effort", id, level: low|medium|high|xhigh|max|auto}`, or
    `{level:"ultracode", on}`. Ignored while busy. Read `meta.effort`, `meta.levels`,
    `meta.ultraOk`.
  - Slash list: `cmds [[name, hint]]`, kept from the last v2 attach.
  - Drafts: local. Voice: on-device.
- **Tauri ref:**
  - `PhoneChat.svelte:311-434, 454-468, 592-642`;
  - `PD/src/tablet/phone/chat/lib.ts:68-86` (images ≤ 1600 px JPEG q0.85; files ≤ 5 MB;
    total ≤ 12 MB base64);
  - slash matching `PR/src/page.html:2522-2582`.
- **Packages:** `image_picker`, `speech_to_text` (decision D-1); `file_picker` is not needed
  here (File = project picker).
  - Android: `RECORD_AUDIO`, camera.
  - iOS: camera, photos, microphone and speech-recognition usage strings.
- **Server gap:** none required. Optional: `ui_warm` (slash list before the first send),
  `voice_transcribe` rpc. Both deferred.
- **Fake gap:** FB-6 (`ui_effort` changes state, `levels` includes `xhigh`, size limits and
  `big` / `readonly` acks).
- **Accept:**
  - Attach a gallery image → chip → send → the turn shows `i:1`.
  - File → pick `README.md` → composer text has `@README.md `.
  - Effort High → `fake.log` `ui_effort high`, and the pill updates. Disabled while busy.
  - Typing `/` lists the 3 fake `cmds`.
  - A draft survives leaving and coming back, and an app restart.
  - Voice on an emulator with a mic: partial words grey, ■ keeps the text.

#### CHAT-5 Day dividers, copy, background bar, turn meta
- **Design:** "14:01 · 28s · $0.42 total" (MK:771). Dividers, copy and the background bar are
  not drawn (design gap, D-3).
- **Protocol:**
  - Turn `ts` / `te`, `ms`, `cost` (sent but not documented, S-D16).
  - `meta.bg[] {id,k,nm,ty,ln,el}`, `meta.wfs[] {id,nm,ag}`.
- **Tauri ref:**
  - `Turn.svelte:20-58`; `PD/src/lib/claude-ui/tools.ts:306-320` ("Today", "Yesterday",
    "Mon, 22 Dec");
  - copy button with a ✓ for 1.5 s;
  - background pill and sheet `PhoneChat.svelte:524-562, 643-651`.
- **Packages:** none (`Clipboard`, `SelectionArea`).
- **Fake gap:** FB-6 (multi-day `ts`, non-empty `bg` / `wfs`, `cost` on turns).
- **Accept:** a divider between turns on different days; long-press on a user bubble copies; the
  pill "N agents running" opens the sheet, and tapping a row scrolls to the card.

### 2.4 Terminal

#### TERM-1 Terminal renderer and phone terminal screen
- **Design:**
  - No phone terminal screen exists (design gap, D-3: port `PhoneTerminal.svelte` into v5,
    full-screen at the session route for terminal rows).
  - T4 (MK:1274-1289): right pane `#010409` / `#c9d1d9`, key row `ctrl esc tab ↑ ↓ ^C`.
- **Protocol:**
  - `attach {id}` → `scrollback {id, data:b64}`: a 64 KiB ring plus a DEC-mode restore suffix.
  - `output {id, data:b64}`.
  - `input {id, data:b64}`.
  - `resize {id, cols ≤ 500, rows ≤ 300}`: last client wins and shows "in use on another device"
    on the desktop.
  - Re-attach after every reconnect.
  - View-only: `input` / `resize` dropped.
  - No detach op, no sequence numbers; output dropped on lag (`bridge.rs:235, 1148-1155`;
    `PR/src/bridge.rs:259`).
  - A `scrollback` goes to every device attached to that id.
- **Tauri ref:**
  - `PD/src/tablet/phone/terminal/PhoneTerminal.svelte`: attach + reset + resize (631-650);
    re-attach on open (730-736); sticky Ctrl; mouse and SGR (113-167); key bar and A−/A+ 8–20;
    paste; links rewrite of localhost to the reached address and `hello.tailscale` (`links.ts`).
  - `PD/src/tablet/RemoteTerminal.svelte` (tablet).
- **Flutter rules:**
  - Treat every `scrollback` as a full replacement (reset, then write).
  - Decode with a chunked UTF-8 decoder (`allowMalformed`).
  - Re-attach on link open and on app resume.
  - Debounce resize 250 ms; never resize when view-only.
  - Suppress bell vibration while writing a replay.
- **Packages:** `xterm` (pub.dev, pure Dart; check Dart 3.12 compatibility first, D-1).
  `HapticFeedback`, `Clipboard`; `url_launcher` for links (D-1).
- **Server gap:**
  - S-C8 + S-D8 terminal `detach` (otherwise output keeps flowing and the desktop stays covered);
  - optional S-C9 (scrollback only to the asker);
  - optional S-D9 (forced redraw on attach for alt-screen TUIs and view-only devices).
- **Fake gap:** FB-7 (ANSI, alt screen, DEC modes, BEL, live output, > 64 KB, split UTF-8,
  resize recorded, detach).
- **Accept:**
  - Open t1 on the phone: the scrollback shows; typing echoes; ^C from the key row sends `\x03`
    (`fake.log`).
  - `echo 'tail t1 on' > $D/cmd` (FB-7) streams coloured lines.
  - Rotate → `resize` logged once after 250 ms.
  - Kill / restart the companion → the terminal re-attaches with no duplicated text.
  - View-only → typing is disabled.
  - Tablet T4 split shows chat + terminal.

#### TERM-2 Terminal prefs (T6b terminal section)
- **Design:** MK:1316-1331. Text size slider (13 px), Extra keys row (on) with
  `esc tab ctrl alt ↑ ↓ ← → ^C` + Edit (editor not drawn), Cursor Block / Bar / Line, Vibrate on
  bell, Copy when text is selected.
- **Protocol:** none.
- **Tauri ref:** none (only fixed keys, font 8–20).
- **Mapping (INFERRED):** Bar = vertical bar, Line = underline. Alt = ESC prefix.
- **Packages:** none.
- **Accept:** each pref changes the live terminal at once and survives a restart; BEL from FB-7
  vibrates; a BEL inside the replay does not.

### 2.5 Files and editor

#### FILE-1 File list and tree (P7c, T3 Files panel)
- **Design:**
  - P7c (MK:1080-1106): app bar folder + "computer · branch", breadcrumb, folder rows
    "6 items", file rows "4.1 KB · 14:01", git M / U marks; long press → Rename, Move,
    Copy path, Delete.
  - T3 panel: tree with M marks, New file / New folder typed inline into the tree, Search icon.
- **Protocol:**
  - `list_dir_tree {path}` → `{nodes[{name,path,is_dir,children?}], truncated}`. At most 60 000
    nodes; skips `node_modules .git target dist build .svelte-kit .next .cache`
    (`PD/src-tauri/src/lib.rs:61-235`).
  - `is_dir`.
  - `fs_watch {path}` → `fs_change {paths}`. One watched folder per device; a new watch replaces
    the old one; re-send it on reconnect (`bridge.rs:969-998`; `rpc.rs:159-241`).
  - Errors to show as text: view-only, "outside the folders open in Playdown",
    "not available remotely", "Playdown is not running", "not available on this connection".
- **Tauri ref:** `PD/src/lib/stores/workspace.svelte.ts:29-141`; `FileTree.svelte`;
  `PD/src/tablet/Workspace.svelte:154-168` (refresh 150 ms after `fs_change`);
  `PD/src/remote/core.ts:12-76`.
- **Packages:** `path`; `intl` optional (D-1).
- **Server gap:**
  - S-D6 `git_status {root}` (M/U marks + branch);
  - `list_dir {path}` with `size`, `mtime`, `items` (P7c meta, and avoids pulling 60k nodes);
  - S-D7 several watches per device (tablet folder tabs).
  - Until then: no marks, no size/time, "N items" from `children.length` when not truncated.
- **Fake gap:** FB-8 (populated git project, replace-per-`cid` watch, `fs_unwatch`, desktop
  error texts, view-only read check).
- **Accept:**
  - P7c lists the fake project; the breadcrumb goes up.
  - Create a file on the host → the list refreshes within 1 s.
  - Read outside the roots on a view-only device → error text, not an empty list.
  - With S-D6: M on an edited file, U on a new one, branch in the header.

#### FILE-2 File actions and upload
- **Design:** P7c long press, FAB + (Upload from phone / New folder / New file), T3b multi-select.
- **Protocol:**
  - `create_file {path}` (creates parents), `create_dir {path}`, `rename_path {from,to}`
    (= move; refuses to overwrite), `delete_path {path}` (OS Trash).
  - `import_file {dir, name, dataBase64}` → final path. Name rules: one plain name ≤ 255 bytes;
    " (n)" added when taken. Total request ≤ 16 MiB, so the device caps at 10 MB:
    "<name> is over 10 MB: not uploaded.". All are writes.
- **Tauri ref:** `PD/src/lib/fileActions.ts:30-346` (Move = typed folder, refuses `..`;
  delete confirm "Move "x" to Trash?"; toasts).
- **Packages:** `file_picker` (D-1).
- **Server gap:** optional chunked import for > 12 MB or progress (deferred).
- **Fake gap:** FB-8 (desktop texts, Trash-like delete, refuse overwrite, name checks, size limit).
- **Accept:**
  - New file `a/b.ts` → appears; Rename; Move to `docs`; Delete → file gone from the folder
    (and in the fake's `.trash`).
  - Upload a gallery image → file present with " (1)" on the second upload.
  - View-only → none of these offered.

#### FILE-3 Read, edit, save, conflict (P8, T3b, T3c)
- **Design:**
  - P8 (MK:1109-1139): file tabs, code view, Outline toggle, ✎ → edit → Save.
  - T3b (MK:1220-1243): toolbar Edit | Preview, Annotate, Find, Go to line, Changes, Save, ⋮
    (Format / Minify JSON, Zoom, Copy path, Copy relative path, Open in browser); find bar with
    replace; git gutter; ● dirty tab → Save / Don't save / Cancel.
  - T6b editor prefs (wrap, line numbers, tab 2 / 4, autosave 1 s, Markdown as preview, text size).
- **Protocol:**
  - `fs_read_stamped {path}` → `{text, stamp}`.
  - `fs_write_stamped {path, contents, expect}` → `{stamp}` | `{conflict}`; `expect:null` = force.
  - `read_image_data_url` (≤ 25 MB).
  - `git_head_content {root, path}` for Changes and the gutter.
  - No size guard before reading.
- **Tauri ref:**
  - `PD/src/lib/stores/groups.svelte.ts:102-192, 241-259, 315-409` (ordered saves per path,
    conflict dialog Replace / Use the server's / Compare first, JSON format texts);
  - `EditorPane.svelte:37-60` + `editor/gitGutter.ts`; `DiffPane.svelte`;
  - `PD/src/lib/fileKind.ts`.
- **Packages:** an editor (`re_editor` + `re_highlight`, or a custom view on the existing
  code-line widgets, D-1); a line diff (hand-written Myers, INFERRED); `markdown` already present.
- **Server gap:**
  - S-D6 `stat {path}` → `{size, mtime, dir, text}` (or allowlist `is_text_file` + `path_info`)
    to refuse huge or binary files;
  - "Open in browser" and HTML preview have no route (D-9; default hide).
- **Fake gap:** FB-8 (`git_head_content`, `read_image_data_url`, binary and large files,
  `edit <path> <text>` command to cause a conflict).
- **Accept:**
  - Open `src/list.ts`, edit, Save → host file changed.
  - `echo 'edit proj/src/list.ts x' > $D/cmd`, then save on the phone → conflict dialog; all
    three choices behave.
  - Close a dirty tab → three-way prompt.
  - Autosave on → saved 1 s after typing stops.
  - Changes shows the HEAD diff; the gutter marks changed lines.
  - Format JSON on a bad file → "Invalid JSON (line N)".
  - An image opens in the viewer.

#### FILE-4 Search: quick open and search in files
- **Design:** P7 Search (contents), P7c 🔍 (names + contents), tablet rail Search (Quick open +
  Search in files), "+" → Open file.
- **Protocol:** `search_in_files {root, query}` → `[{path, line, text}]`: case-insensitive
  substring, ≤ 500 results, files ≤ 1.5 MB, no cancel. Name search runs client-side over the tree.
- **Tauri ref:** `GlobalSearch.svelte` (200 ms debounce, sequence number); `QuickOpen.svelte` +
  `fuzzy.ts`.
- **Packages:** none.
- **Server gap:** none (cancel deferred).
- **Fake gap:** FB-8 (skip list, caps).
- **Accept:** a search for a word in the fake project lists hits grouped per file; a tap opens at
  the line; quick open "lis" finds `list.ts`.

#### FILE-5 Outline (P8 sheet, T3 panel)
- **Design:** symbols with line numbers and nesting for code (`listChats 4`, `canRead 22`, …);
  the current one highlighted.
- **Protocol:** none.
- **Tauri ref:** Markdown headings only (`PD/src/lib/markdown/render.ts:138-190`).
- **Packages:** none (per-language regex patterns for TS/JS, Dart, Go, Rust, Python + ported
  Markdown headings).
- **Server gap:** none. **Fake gap:** code fixtures (FB-8).
- **Accept:** a fixture `list.ts` shows the expected symbols; a tap jumps; scrolling moves the
  highlight.

#### FILE-6 Annotate → send to a session (T3b)
- **Design:** tap a line → "Note · line 59"; send bar "N notes in M files · Clear · Send to <session> ▾".
- **Protocol:** `ui_send {id, text, cid}` (≤ 64 KB). Busy → `ui_ack why:"busy"`.
- **Tauri ref:** `PD/src/lib/stores/annotations.svelte.ts:82-111` (`formatPrompt` text to keep
  identical); `AnnotationPanel.svelte`.
- **Packages:** none (sqflite). Keep notes per computer + path. Clear only after the turn with
  that `cid` arrives (INFERRED).
- **Server gap:** none. **Fake gap:** none (`ui_send` is simulated).
- **Accept:** two notes → Send to c1 → c1 shows a user turn with the exact prompt format; the
  notes are cleared afterwards; busy keeps them.

### 2.6 Meters

#### MET-1 Computer meters (P7b, P5b card, T4 left, P6 / T5 cards)
- **Design:**
  - P7b (MK:1045-1077): CPU / RAM rings with "10 cores · Normal", "25.0 / 32 GiB · Busy"; legend
    <60 / 60–85 / >85.
  - Top processes with a CPU ▾ picker.
  - Long-press a process → stop in two steps, full access only.
- **Protocol:**
  - rpc `sys_sample` → `{cpu_busy|null, cores, mem_total, mem_used, pressure}`. The first call
    returns `cpu_busy:null`; poll 2 s.
  - `top_processes {by, limit ≤ 50}` → `{supported, rows[{pid, started, name, app, cpu (share of
    one core), mem, own}]}`. macOS only.
  - `kill_process {pid, started, force}` (write).
- **Tauri ref:**
  - `PD/src/lib/stores/meters.svelte.ts:153-219, 377-480` (leases while visible; warm-up second
    read at 400 ms);
  - `MetersPanel.svelte:34-64` (arm, confirm within 3 s, Force after 2.5 s, re-read after 700 ms);
  - `PD/src/lib/meters/format.ts`.
- **Packages:** none.
- **Server gap:** none.
- **Decisions with defaults:** thresholds follow the design (60 / 85, already in `meterLevel()`);
  process % = `cpu / cores` clamped to 100 (INFERRED default); `supported:false` → "macOS only
  for now".
- **Fake gap:** FB-9 (changing values, null first reading, `pressure:null`, `by` / `limit`,
  `supported:false`, kill errors).
- **Accept:**
  - P7b shows 37 % / 21.0 of 32 GiB from the fake; the ring colour changes when FB-9 pushes 70 %.
  - Long-press node → Stop → `KILL` in `fake.log`.
  - View-only → no long-press.
  - Polling stops when leaving the screen (`fake.log` quiet).

#### MET-2 Session meters (P5b "This session", T4)
- **Design:** "240k tokens · $0.42 cost · 1h 2m running", "Context used 68 %" (yellow ≥ 60,
  red ≥ 85), "9 agents running in the workflow".
- **Protocol:**
  - `meta.tok` (current context, not cumulative), `meta.cost`, `meta.wfs[].ag` + `meta.bg`
    (k=agent) for the agents count. Only while attached.
  - Terminals: `agent_meters {ids}` (needs `pd-meter` on the computer).
- **Tauri ref:** `PhoneChat.svelte:237-247`; `meters.svelte.ts:499-518`.
- **Server gap:**
  - S-D10 `meta.ctx` (context window size) for %;
  - `meta.t0` for running time;
  - optional `in` / `out` totals.
  - Until then: hide Context %, use the running workflow's `wf.el` for the duration
    (INFERRED default).
- **Fake gap:** FB-9 (`wfs` / `bg` non-empty, `ctx` / `t0` once added, `agent_meters` rows).
- **Accept:** P5b for c1 shows 41.2k tokens and $0.37; with S-D10 the context bar shows the
  right %.

#### MET-3 Claude limits and Codex line (P5b, P7b, T4)
- **Design:** "5-hour 72 % · resets in 2h 10m", "Weekly 41 %"; P7b "Codex · not logged in · Log in".
- **Protocol:**
  - Only `agent_meters` rows' `five_hour` / `seven_day` (needs `pd-meter` and terminal ids).
  - `agent_providers` (Claude only; 15 s call, call it once).
  - quota-axi is not on the allowlist.
- **Tauri ref:** `MetersPanel.svelte:147-168, 310-344`.
- **Server gap:** S-D11 read rpc `limits` (Claude + Codex merged on the desktop) mirrored in
  the companion allowlist; optional S-D12 `agent_login {provider}`. Until then show limits only
  from `agent_meters`; Codex row hidden; "Log in" reads "log in on the computer".
- **Fake gap:** FB-9 (`agent_providers` connected, `agent_meters` with limits).
- **Accept:** with the fake rows: 72 % yellow bar, "resets in" counts down; with S-D11 the Codex
  line shows.

### 2.7 Settings

#### SET-1 P9 / T6 settings persistence and Notifications section
- **Design:** MK:1141-1177, 1307-1316.
  - Note about banners vs pushes.
  - "Notifications are off" card + Turn on (re-ask; if Android will not ask again, open app
    notification settings).
  - Toggles Needs you, Finished, Details on the lock screen (dimmed without permission).
  - Muted projects ›.
- **Protocol:** none (muted list built from cached `workspaces` roots, stored as
  `(computer, root)`).
- **Tauri ref:** `Settings.svelte:42-159`; `Alerts.kt:98-129`; `TR/alerts.rs:15-32`.
- **Packages:** native channel or `permission_handler` (D-1); prefs in sqflite or
  `shared_preferences` (D-1).
- **Accept:**
  - Deny at P0 → P9 shows the card. Turn on → system dialog, or the settings page after a
    permanent denial. Returning with permission hides the card (rechecked on resume).
  - Toggles persist.

#### SET-2 Staying connected
- **Design:** one global toggle "Keep connected in the background · 2 of 3 computers connected
  now", battery note + "Open battery settings"; per-computer exception in P7 ⋮ / T5 switch.
- **Protocol:** none.
- **Tauri ref:** `Settings.svelte:124-146`; `Alerts.kt:121-129`.
- **Accept:** the count matches live links; turning a computer off in P7 removes it from the
  count while in the background (wave 6); battery settings open.

#### SET-3 Appearance and About
- **Design:**
  - Theme tiles Auto / Dark / Dimmed / Light; "Auto follows the time of day, the same as on the
    computer."; Wallpaper colours (Material You).
  - About "Playdown <version> · Build <n>", licences.
- **Protocol:** none.
- **Tauri ref:**
  - `themeForTime()` in `PD/src/lib/stores/settings.svelte.ts:44-52`: dark 18:00–06:00,
    dimmed 06:01–10:00, light 10:01–15:00, dimmed 15:01–17:59; rechecked every 60 s and on focus.
  - Palettes `PD/src/app.css:15, 49, 82`, `PD/src/tablet/m3.css:34`.
  - System bars recoloured.
- **Packages:** `dynamic_color` (D-1, Android 12+ only); `package_info_plus` or build defines (D-1).
- **Server gap:** none.
- **Accept:** each theme recolours every screen (goldens stay on dark); Auto switches at the
  schedule (test with a fake clock); About shows the pubspec version.

#### SET-4 Terminal & editor prefs (T6b, P9 row)
- **Design:** see TERM-2 and FILE-3. No phone sub-page is drawn (D-3: reuse the T6b layout as
  a phone page).
- **Accept:** prefs set here are read by the terminal and the editor (see their checks).

### 2.8 Notifications and background (Android first)

#### NOTIF-1 Alert decision ("needs you" / "finished")
- **Protocol:** `sessions` transitions only.
- **Tauri ref:** `TR/alerts.rs:53-127`, with tests to port:
  - the first snapshot after each connect is a baseline;
  - any → `blocked` = Needs you; only `working` → `done` = Finished;
  - 30 s cooldown per session; muted projects skipped; toggles applied.
- **Flutter additions:**
  - per-session mute (`computer + meta.sid` for chats, `computer + id` for terminals);
  - mutes keyed by computer + root;
  - an alert is withdrawn when the session leaves `blocked`.
- **Server gap:** S-D1 `pv` for the preview text.
- **Fake gap:** FB-2 (`status` command, `done`), FB-3.
- **Accept:** Dart unit tests mirror `alerts.rs` tests. Live: `status t2 done` (from working) →
  one Finished; repeating within 30 s → none.

#### NOTIF-2 In-app banner (P1b) and tablet toasts (T3e)
- **Design:**
  - P1b (MK:621-651): top banner; "<name> needs you", computer · folder, preview, ✕, no buttons;
    tap opens the session; Needs you stays until answered or closed; Finished hides after 4 s;
    "+1 more · …" pill; no banner for the session on screen.
  - T3e (MK:1273): top-right toasts, at most 3, swipe right to close, green 4 s timer line,
    Home badge rises.
- **Protocol:** none beyond NOTIF-1. Needs foreground links to every saved computer.
- **Tauri ref:** none (Tauri drops alerts while visible, `TR/monitor.rs:274-280`).
- **Packages:** none (`Overlay`).
- **Accept:**
  - On P6, `status t1 blocked` on B → banner "Terminal 1 needs you · B · main". Tap → P4 for t1.
  - While P4 shows t1, no banner.
  - Allow on c1 elsewhere → its banner disappears.
  - Tablet: 4 alerts → 3 toasts.

#### NOTIF-3 System notifications, actions, open-from-notification
- **Design:** push only in the background or when closed; tap opens the session (tablet: folder
  tab + active session).
- **Protocol:** `ui_allow` / `ui_deny {id, req}` for action buttons (simple requests, full access).
- **Tauri ref:**
  - `Alerts.kt:25-44, 137-185`: channel `alerts` high importance; key `"{computer}/{session}"`;
    public lock-screen version; `setAuthenticationRequired(true)` on actions.
  - `ActionReceiver.kt`; `MainActivity.kt:34-66`.
  - Open request held until the link is up, 15 s (`TabletApp.svelte:85-123`).
  - Composition `TR/monitor.rs:43-90`.
- **Flutter additions:** cancel by key when the session leaves `blocked` (Tauri did not);
  optionally separate channels for Needs you and Finished.
- **Packages:** native Kotlin port, or `flutter_local_notifications` (D-1, D-7).
  - Manifest: `POST_NOTIFICATIONS`, receiver not exported.
  - `MainActivity` keeps `singleTop`.
- **Server gap:** S-D1 `pv`.
- **Fake gap:** FB-2, FB-3.
- **Accept:**
  - App in the background, `status t1 blocked` → notification "Needs you — main · A".
  - Tap (cold and warm start) → P4 for t1.
  - c1 pending → Allow button → `fake.log ui_allow`, notification gone.
  - `status t1 idle` → notification withdrawn.
  - Lock screen with details off shows "A session needs you".

#### NOTIF-4 Background connection (keep connected)
- **Design:** P9 / T5 toggles; PLAN phase 4.
- **Protocol:**
  - The same `/ws?dt=` socket, ping ≤ 15 s; 401 = stop.
  - An unattached device receives full lists on every change.
- **Tauri ref:**
  - `TR/monitor.rs:99-187` (one watch per computer, backoff 2→30 s);
  - `ConnectionService.kt` (silent `watching` channel, `specialUse` foreground service,
    `START_NOT_STICKY`);
  - manifest `PD/mobile/src-tauri/gen/android/app/src/main/AndroidManifest.xml:3-42`;
  - no boot receiver ("open Playdown once to resume").
- **Packages:** per D-7.
- **Server gap:** optional S-C12 alerts-only stream (less traffic); S-C13 push relay for iOS
  (phase 6, out of scope).
- **Fake gap:** FB-2.
- **Accept:**
  - Keep connected on, app in the background for 10 min (`adb shell dumpsys deviceidle force-idle`
    as an extra check): the alert still arrives.
  - A computer with keep-connected off closes its socket 30 s after background (companion log).
  - The "Watching N computers" notification count is right.

### 2.9 Release

#### REL-1 Migrate paired computers from the Tauri app
- **Tauri ref:**
  - `computers.json` in Tauri `app_data_dir` (`TR/lib.rs:180, 190`); tokens sealed with
    Keystore alias `playdown-tokens` (`Alerts.kt:57-93`);
  - WebView localStorage holds recent / seen folders and device name. Do not migrate (INFERRED).
- **Work:** on first start of the release build, if the Flutter store is empty and the Tauri file
  exists, import entries (same alias, same format); then drop the old file.
- **Packages:** none (vault channel from wave 1).
- **Accept:** install the Tauri 1.0.0 APK, pair L0, install the Flutter release APK over it
  (same id and key) → the computer is listed and connects without pairing. Check the exact file
  path first with `adb shell run-as com.zico.playdown.mobile find . -name computers.json`.

#### REL-2 iOS minimum
- `Info.plist`: camera, local network, microphone / speech, photos.
- Keychain vault.
- Background = in-app banners only.
- APNs relay is phase 6 (out of scope).
- Hide "Open battery settings" and "Wallpaper colours" on iOS.

### 2.10 Browser

#### BROWSER-1 Browse web pages over a paired computer's network
- **Design:** not drawn (D-3). Phone: back · address bar (host + lock; tapped = full address) ·
  reload · tab count (sheet) · ⋮ (Forward, New tab, Copy link, Clear cookies and data); progress
  line; the page below. Tablet: the tabs in a row above the same bar, + for a new tab.
- **Entry points:**
  - P7 computer detail app bar: globe button "Browser" (live, full access, not removed).
  - T5 right pane header: tonal "Browser" button (live, online, full access); the header keeps the
    name on one line by switching to two lines 120 px earlier.
  - Routes `/browser/:cid[?url=]` and `/t/browser/:cid[?url=]` (phone ⇄ tablet map without `url`).
- **Protocol (companion, proto 7):** `GET /tunnel?dt=<token>&to=<host:port>[&plain=1]` upgrades to
  a WebSocket = one TCP connection made from the computer (its DNS, VPN, proxy). Upgrade answers:
  401 not paired, 403 view-only, 404 no such name, 407 the computer's proxy wants a password, 503
  busy (`tunnel::MOST`), 504 timeout, else refused. `PR/src/tunnel.rs`, `PR/src/proxy.rs`,
  `PR/src/web.rs` `tunnel_upgrade`; `PROTO = 7`.
- **App:**
  - `lib/features/browser/data/local_proxy.dart`: HTTP proxy on 127.0.0.1 (free port, random
    user/password + realm per run; 407 without them). CONNECT for https/wss/ws, one tunnel per
    plain `http://` request (`plain=1`).
  - `pd/browser` channel (`PdBrowserChannel.kt`, `AppDelegate.swift handleBrowser`): `setProxy`
    (Android `androidx.webkit` PROXY_OVERRIDE, no direct fallback, `localhost` included; iOS 17
    `WKWebsiteDataStore.proxyConfigurations`, `allowFailover = false`) and `clearData`. If the
    WebView cannot take the proxy, no page opens ("This phone can't do that").
  - `browser_controller.dart`: tabs per computer kept in prefs (`browser.tabs`, ≤ 30), 5 live
    pages, all pages let go after 10 min hidden; `target=_blank` → new tab; `mailto:/tel:/sms:` →
    other app; downloads refused with a notice; HTTP auth, bad certificate (trust per run), JS
    alert/confirm/prompt as dialogs; per-host failure reason from the tunnel shown on the error page
    with Try again / Try http://.
  - View-only device → "This device can only look"; companion proto < 7 → "Update the companion"
    (the companion also refuses with 403 / the app refuses before connecting).
- **Packages:** `webview_flutter` (+ `_android`, `_wkwebview`), Gradle `androidx.webkit` (D-1).
- **iOS:** `Info.plist` `NSAppTransportSecurity` `NSAllowsArbitraryLoadsInWebContent` +
  `NSAllowsLocalNetworking`.
- **Accept:** see STATUS.md "Browser (BROWSER-1)" → "For the device lane".

---

## 3. Server changes (desktop and companion), by id

"Req" = needed for a design element that would otherwise be hidden. "Opt" = improvement; the app
works without it. Every new desktop rpc must also be added to:
- the desktop allowlist `PD/src-tauri/src/rpc.rs:25-34` (`class`) and `looked_at` (`:133-142`,
  view-only root check);
- the companion `RPC_READ` / `RPC_WRITE` (`PR/src/web.rs:56-64`);
- `PD/src/remote/core.ts:12-16` (`REMOTE`) if the Tauri app is still kept;
- FB.

**Compatibility rule:** the app must detect each new field or op (absent field, or
`not available remotely`) and fall back. Never require a new desktop or companion.

### Companion (playdown-remote)

| Id | Change | Where | Wave | Kind |
|---|---|---|---|---|
| S-C1 | App self-unpair: `POST /unpair` authenticated by `dt` (no cookie or origin checks) → `devices.revoke(device.id)`, 204; or WS op `{"op":"unpair"}` | next to `api_unpair` `web.rs:306`; `devices.rs` revoke | 1 | Req if D-6 = yes |
| S-C2 | Current addresses: `addrs:[{addr,kind}]` (from `app_addrs`, `main.rs:64-75`), plus `https` URL when Serve is on, in `hello` (`web.rs:573`) and `/info` (`web.rs:327`) | web.rs, main.rs | 1 | Opt (stale DHCP/Tailscale addresses) |
| S-C3 | `--name <text>` overrides the host name in `/info` and `computerName` | `main.rs:79-92` | 1 | Opt (multi-computer tests) |
| S-C4 | Playdown-connected signal: `hello.playdown: bool` + `{"ev":"playdown","up":bool}` on bridge connect/drop; optionally clear `last_sessions`/`last_workspaces` on drop | `PR/src/bridge.rs:271-346, 343`, `web.rs:573-613` | 2 | Req (stale "Connected" lists) |
| S-C5 | Reason frame `{"ev":"bye","why":"revoked"|"access"}` before closing | `web.rs:644-655` | 1 | Opt |
| S-C6 | Access self-downgrade `{"op":"access","access":"view"}` → `devices.set_access` (never upgrade) | web.rs op handling | 1 | Only if D-5 = (b) |
| S-C7 | `hello.home` = the computer user's home folder | `web.rs:573-584` | 2 | Req for `~/…` paths and the folder browser start |
| S-C8 | Terminal `{"op":"detach","id"}`: remove from `attached` (`web.rs:716-726`) and forward to the bridge | web.rs + bridge op | 3 | Req |
| S-C9 | Send a `scrollback` only to the connection that asked | `web.rs:661-665` | 3 | Opt (client resets on every scrollback) |
| S-C10 | Mirror every new desktop rpc in `RPC_READ`/`RPC_WRITE`; refuse `ui_history` with `cwd` from view-only devices (`web.rs:760-762`) | web.rs:56-64 | 2, 4, 5 | Req with each desktop rpc |
| S-C12 | Alerts-only subscription `{"op":"watch","mode":"alerts"}` → only `{"ev":"alert",kind,id,ws,name,project,ask?}` lines (baseline + cooldown in the hub) | web.rs / bridge.rs hub | 6 | Opt |
| S-C13 | Push-token registration + relay | new | phase 6 | Out of scope |
| S-C14 | `GET /tunnel?dt&to[&plain]` (proto 7): one TCP connection from the computer per WebSocket, for BROWSER-1 (done, commit `ff56979`) | `src/tunnel.rs`, `src/proxy.rs`, `web.rs` `tunnel_upgrade` | browser | Req (BROWSER-1) |

### Desktop (Playdown)

| Id | Change | Where | Wave | Kind |
|---|---|---|---|---|
| S-D1 | Session row extras: `pv` (first pending `{r,n,v,d,cmd,q?:[first question],plan?:bool}`), `wf` (`{nm,cur,of,el}` of the running workflow), `since` (ms status entered), `agent:true` on terminals started with the agent command | `SessionInfo` `bridge.rs:20-37`; `terminal.svelte.ts:305-324` (bridge_sync); `claude-ui/session.svelte.ts:84-88`; agent paths `terminal.svelte.ts:525-530`, `claude-ui/store.svelte.ts:97-101` | 2 | Req (P1 preview, progress, time, Allow/Deny without attach, banner/push text, agent icon) |
| S-D2 | `branch` on each `workspaces` entry | `bridge.rs:367-382` | 2 | Req (P7/T5 project cards, P7c header) |
| S-D3 | `ui_history`: echo `ws` and an optional request id `q`; rows gain `f` (first prompt, already computed `claude_history.rs:186-187`), `c` (user message count), `br` (git branch from transcript `gitBranch`, INFERRED); accept `cwd` (full-access only) for folders without a window; `find` (content search); `before`/`limit` paging past 60 (keeps `MAX_LIST` 200) | `claude_history.rs:159-236`; `remote.ts:458-478`; `bridge.rs:635-638` | 2 | Req (P3/P3c rows, P3b resume for a not-open folder, P3c search) |
| S-D4 | `{ev:"ui_answer",id,req,ok}` after `ui_allow`/`ui_deny` | `remote.ts:515-531` | 2 | Opt |
| S-D5 | `{op:"interrupt",id}`: SIGINT to the PTY foreground process | bridge.rs ops | 2 | Opt (interim Ctrl-C via `input`) |
| S-D6 | New read rpcs: `list_dir {path}` → `[{name,path,is_dir,size,mtime,items?}]` (one level; **S-D6a, wave 2** for the P3b browser); `git_status {root}` → `{branch, files:[{path,mark:"M"|"U"|"A"|"D"}]}` (`git status --porcelain=v1 -z -b --untracked-files=all`, 10 s); `stat {path}` → `{size,mtime,dir,text}` (or allowlist `is_text_file` + `path_info`, `lib.rs:271-320`) | `lib.rs`, `git.rs`, `rpc.rs` | 2 (list_dir), 4 | Req (folder browser, M/U marks, size/time, safe open) |
| S-D7 | `fs_watch` keyed by `(cid, path)` with a small cap per device; `fs_unwatch {path}` | `bridge.rs:969-998` (`:986` replaces) | 4 | Req (tablet folder tabs live) |
| S-D8 | Bridge `detach {id}` → `Held::release()` for that id | `bridge.rs:755-785` | 3 | Req (with S-C8) |
| S-D9 | Force a redraw (SIGWINCH) on attach | bridge.rs attach | 3 | Opt |
| S-D10 | `meta.ctx` (context window tokens of the current model), `meta.t0` (ms the session/run started); optional cumulative `in`/`out` | `remote.ts:240-282` (`simpleMeta`), model records it | 5 | Req (Context %, running time) |
| S-D11 | Read rpc `limits` → `{claude:{five_hour,seven_day}, codex:{logged_in, five_hour?, seven_day?}}` merged from `pd-meter` + quota-axi, providers chosen by desktop settings | rpc.rs + quota module | 5 | Req (limits without `pd-meter`, Codex line) |
| S-D12 | `agent_login {provider}` write: opens a terminal running `login_cmd` | bridge/rpc | 5 | Opt |
| S-D13 | `open_in_browser` / HTML preview for devices | rpc.rs:393 | — | Only if D-9 changes |
| S-D14 | Chunked `import_begin/chunk/end` | rpc.rs | — | Deferred |
| S-D15 | `search_cancel` / tag | lib.rs search | — | Deferred |
| S-D16 | Docs: `BRIDGE_PROTOCOL.md` lists `ws` on `ui_open`/`ui_history` and turn `cost` | BRIDGE_PROTOCOL.md:41, 62-63, 93 | 2 | Req (docs) |

---

## 4. Fake bridge changes (PR/tests), by id

| Id | Change | Wave |
|---|---|---|
| FB-1 | `tests/pair_auto.sh <dir> [full|view]`: open the window, print the code, wait for `request`, print `confirm`, approve. `fake_up.sh` passes `NAME=` through to `--name` (needs S-C3) | 1 |
| FB-2 | `status <id> <idle|working|blocked|done>` command (broadcast `sessions`/`workspaces`); the c2 streamer calls `lists_changed()` when busy flips (FB:378-410); a `done` path; win-2 gets a session | 2 |
| FB-3 | `pend <id> bash|question|question2|plan|clear`: re-arm pending with a simple Bash request, one or two AskUserQuestion items (headers, descriptions, one multi-select) or a plan | 2 |
| FB-4 | `ui_history` honours `ws`/`cwd` (cwd = that window's root), returns `f`, `c`, `br`, more than 60 rows with paging, `find`; `ui_open` honours `resume` (focus if open, else new with that sid) and `title`; `open` honours `agent` (+ `agent:true` row field); S-D1 fields `pv`/`wf`/`since` when the desktop has them | 2 |
| FB-5 | `rename` and `close` work on chat rows | 2 |
| FB-6 | Chat fixtures: plan rows, `s:"err"`/`"off"`, `bg` labels, Agent `now`; `ims:""` then filled; a large picture for `ui_pic`; `ui_effort` changes `meta.effort` and adds a turn; `levels` incl. `xhigh`; turns with `cost`; turns across several days; non-empty `meta.bg`/`meta.wfs`; `ui_send` file limits with `big`/`readonly` | 3 |
| FB-7 | Terminal fixtures: ANSI colours, alt-screen app, DEC modes (mouse, bracketed paste), BEL, `tail <id> on|off` live output, > 64 KB scrollback ring, UTF-8 split across chunks, `resize` logged, `detach` handled (with S-C8) | 3 |
| FB-8 | Files: a git-initialised project with depth (`src/list.ts` with symbols, JSON, Markdown, an image, a binary, a 3 MB file); `git_head_content`, `read_image_data_url`, `fs_unwatch`; one watch per `cid` (replace); desktop error texts; `create_file` creates parents; `rename_path` refuses overwrite; delete moves to `<dir>/.trash`; view-only read check against roots; `import_file` name/size rules; full skip list and caps in tree/search; `edit <path> <text>` command; `list_dir`, `git_status`, `stat` once S-D6 lands | 4 |
| FB-9 | Meters: `sys_sample` with a null first CPU, varying values, `meter <cpu> <mem>` command, `pressure:null` mode; `top_processes` honours `by`/`limit`, `FAKE_PROCS=unsupported`; kill errors; `agent_providers` connected; `agent_meters` rows with `five_hour`/`seven_day`/`context_size`; `meta.ctx`/`t0` and `limits` once S-D10/S-D11 land | 5 |

---

## 5. Build order

### Ownership model (applies to every wave)

- **Integrator** (one agent per wave) owns the shared integration points:
  - `lib/app/router.dart`, `lib/app/app.dart`, `lib/main.dart`, `lib/data/providers.dart`,
    `lib/data/models.dart`, `lib/data/mock/**`, `lib/screens/registry.dart`,
    `lib/app/shell/phone_shell.dart`;
  - `pubspec.yaml` (+ lock), `android/app/src/main/AndroidManifest.xml`,
    `android/app/build.gradle*`, `ios/Runner/Info.plist`, `docs/STATUS.md`,
    `docs/OWNERSHIP.md`;
  - plus any shared file listed under the wave.
- The integrator runs **first** (pre-step: packages, permissions, contract stubs) and **last**
  (wiring routes and providers, live acceptance, STATUS).
- **Units** own only the folders listed. New code goes in `lib/features/<x>/**` with tests in
  `test/features/<x>/**`.
  - A unit that needs a change in a file it does not own writes the request in its report.
  - Units expose cubits and services from their own folder (`registerXxx(Deps)`, `lib/app/di`).
  - Screens they own read those. Golden tests stub them with mock data.
- **Contracts** below let units work in parallel against each other's interfaces. Each unit
  tests with fakes of the others.
- Server and fake changes for a wave are a separate track. They should land before or during the
  wave's units; the integrator's live acceptance needs them. The app falls back when they are
  absent.

### Wave 1: Pairing, saved computers, multi-address link (user priority)

**Pre-step (integrator):**
- `pubspec`: `mobile_scanner`, `crypto`, plus D-1 picks.
- Manifest: `CAMERA`, `POST_NOTIFICATIONS`, optional `playdown://pair` intent filter (D-10).
- Info.plist: camera, local network.
- Version per D-11.
- Write the contract stubs below as empty files in the owners' folders, then hand over.

**Units (parallel):**

| Unit | Owns | Delivers | Features |
|---|---|---|---|
| W1-A Pairing core | `lib/features/pairing/data/**`, `test/features/pairing/data/**` | `parsePairLink`, `parseAddrs`, `allowedHost`, `kindOf`, `confirmDigits`, `PairClient` (`/info` reach in order, `/pair` with 135 s cancellable wait), `PairError` codes + texts (port `paircode.ts:37-62`) | PAIR-2 |
| W1-B Platform + store | `lib/platform/**`, `android/app/src/main/kotlin/**` (incl. `MainActivity.kt`), `ios/Runner/*.swift`, `lib/features/computers/data/**`, `test/features/computers/data/**` | `pd/platform` channel: `seal`/`unseal` (Keystore alias `playdown-tokens`, AES-256-GCM, `sealed:` format; iOS Keychain), `deviceName`, `platformName` ("Android 14"), `canNotify`, `requestNotify` (+ permanently-denied detection), `openNotificationSettings`; `ComputerStore` (JSON metadata, atomic write, add/replace rule, alias, keepConnected, lastOnline, lastAddr, version, setAccess, forget) | PAIR-1 (platform part), PAIR-3 |
| W1-C Link | `lib/data/link/**`, `test/data/link_test.dart` | `LinkTarget` with an address list + last-good-first; `LinkStatus.addr/kind/tailscale/device`; `retryNow()`; `onHello` hook (access write-back); `LinkHub.paused(keep:)`; `lastOnline` events; keep chat sync tests green | PAIR-4, PAIR-5 (link part) |
| W1-D Pairing + computers UI | `lib/features/pairing/ui/**`, `lib/features/computers/ui/**`, `lib/screens/phone_a/p0.dart`, `lib/screens/phone_c/p6.dart`, `p7.dart`, `lib/screens/phone_c/widgets/computer_detail.dart`, `lib/screens/tablet_a/t5.dart`, their tests | P0 flow with permission ask; pairing screens (Add, Scanner, Connecting, Waiting with digits and security chip, Done, Error); P6/T5 live cards (status line, counts, Retry, offline dim); P7 header, Projects tab (workspaces, workspace_open), ⋮ (Rename, Access read-only per D-5, Keep connected, Companion version, Forget per D-6); Removed dialog; view-only hiding | PAIR-1, PAIR-2 UI, PAIR-5 UI, COMP-1, COMP-2 |

**Contracts (signatures; owners create them):**

```dart
// W1-B lib/features/computers/data/computer.dart
class SavedAddr { final String addr; final String kind; }          // 'tailscale'|'lan'|'https'
class SavedComputer { final String id; final String name; final String? alias;
  final List<SavedAddr> addrs; final String access; final DateTime added;
  final bool keepConnected; final DateTime? lastOnline; final String? lastAddr;
  final String? version; final int? proto; }
abstract class ComputerStore {
  List<SavedComputer> get all; Stream<List<SavedComputer>> changes();
  Future<void> add(SavedComputer c, String token);    // replaces same name + shared addr
  Future<String?> token(String id);
  Future<void> update(String id, {String? alias, String? access, bool? keepConnected,
      DateTime? lastOnline, String? lastAddr, String? version, int? proto, List<SavedAddr>? addrs});
  Future<void> forget(String id); }
// W1-B lib/platform/platform.dart
abstract class PdPlatform { Future<String> seal(String v); Future<String?> unseal(String v);
  Future<String> deviceName(); Future<String> platformName();
  Future<bool> canNotify(); Future<NotifyAsk> requestNotify();      // granted|denied|permanentlyDenied
  Future<void> openNotificationSettings(); }
// W1-A lib/features/pairing/data/pairing.dart
class PairLink { final String code; final List<String> addrs; final String? name; }
PairLink? parsePairLink(String raw); List<String> parseAddrs(String typed);
bool allowedHost(String addr); String kindOf(String addr); String confirmDigits(String code, String nonce);
sealed class PairProgress {}   // PairReaching(addrs) | PairWaiting(confirm, addr, kind, computerName)
class PairResult { final String token, access, deviceId, computerName, addr, kind; final List<SavedAddr> addrs; }
class PairError implements Exception { final String code; final List<String> tried; String get text; }
abstract class PairSession { Stream<PairProgress> get progress; Future<PairResult> get result; void cancel(); }
PairSession startPairing({required List<String> addrs, required String code,
    required String deviceName, required String platform});
// W1-C lib/data/link/link.dart (changes)
LinkTarget({required List<LinkAddr> addrs, String? deviceToken, String? token, String? preferred});
// LinkStatus adds: String? addr, String? kind, String? tailscale, String? device
// PdLink.retryNow(); LinkHub.paused({Set<String> keep = const {}}); PdLink.hellos (Stream<Map>)
```

**Post-step (integrator):**
- Router: start at `/welcome` when the store is empty. Add `/pair`, `/pair/scan`, `/pair/wait`
  (+ tablet twins).
- `providers.dart`: `computerStoreProvider`, and `LinkHub` fed from the store (targets, token
  lookup); `hello.view_only` → `store.update(access)`; `lastOnline` writes.
- `/dev` keeps working.
- STATUS.

**Server / fake track:**
- S-C3 + FB-1 (tests). Recommended in this wave: S-C1 (if D-6), S-C2, S-C5.

**Wave 1 done when:** the PAIR-1…5, COMP-1, COMP-2 acceptance checks pass on the phone and the
tablet emulators with L0/L1/L2/L4/L5, and `/dev` is no longer needed to reach a computer.

### Wave 2: Sessions everywhere + session screen shell

**Pre-step (integrator):**
- Route identity: session routes carry the computer (`/session/:cid/:sid`,
  `/t/folder/:cid/:root`). Add redirects from the old ids for the gallery.
- `PrefsStore` stub (`lib/features/prefs/prefs_store.dart`, owned by the integrator: typed
  key/value on sqflite).

| Unit | Owns | Delivers | Features |
|---|---|---|---|
| W2-A Sessions data | `lib/features/sessions/data/**`, `test/features/sessions/**` | `SessionsIndex` across `LinkHub` (keys computer+id, status mapping, display name, home rewrite), cached `workspaces` per computer, filters + search model, actions (`newChat(ws)`, `newTerminal(ws)`, `resume`, `rename`, `close`, `interrupt`, `allow`, `deny`), `expectNew` 8 s, `history(ws|cwd)` with timeout and cwd↔root match, pending peek (S-D1 `pv` else v2 attach + detach), recent/seen folders, hidden tabs + tab order, per-session mutes | SESS-1, SESS-3 (data), SESS-5 (data) |
| W2-B Phone home + new session | `lib/screens/phone_a/p1.dart`, `p2.dart`, `p3.dart`, `p3b.dart`, `p3c.dart`, `widgets/**`, `mock_extra.dart`, `lib/features/sessions/ui/phone/**`, tests | P1 live (sections, counts, preview, Allow/Deny, search, filter chips), P2, P3 (Agent per D-4 / Terminal, Resume), P3b (open folders, recent, typed path or `list_dir` browser), P3c | SESS-2, SESS-3, SESS-4, SESS-5, SESS-6 |
| W2-C Session screen | `lib/screens/phone_b/p4.dart`, `p4a.dart`, `p5.dart`, `live_session.dart`, `session_view.dart`, `mock_extra.dart`, `lib/features/session/**`, tests | P4 for chat rows (existing `LiveChatBody`) and a terminal placeholder until wave 3, P4a cross-computer switcher + swipe, P5 Rename / Meters link / Mute / Stop / Close with confirm, view-only hiding | SESS-7 |
| W2-D Tablet home + workspace frame | `lib/screens/tablet_a/t0.dart`, `t1.dart`, `t2.dart`, `tablet_a/widgets/**`, `lib/app/shell/tablet_shell.dart`, `lib/screens/tablet_b/workspace.dart`, `lib/screens/tablet_b/t3.dart`, `t3d.dart`, `lib/features/sessions/ui/tablet/**`, tests | One `TabletShell` (STATUS item 3: folder bar with active tab, `onSplit`, `onHideBar`), T1 grid + rail badge, T2, folder bar live, mixed tab list (sessions), T0 close dialog (Keep running / Stop session), reorder | SESS-2 (tablet), SESS-5 (tablet), SESS-8 |

**Post-step (integrator):** wire `PhoneShell` badge to the needs-you count; routes; providers;
STATUS.

**Server / fake track:**
- S-D1, S-D2, S-D3, S-D6a (`list_dir`), S-D16, S-C4, S-C7, S-C10. Optional S-D4, S-D5.
- FB-2, FB-3, FB-4, FB-5.

**Done when:** the SESS-1…8 checks pass with two fake computers (L2), including S-C4 (kill the
fake bridge → the sessions show the "Playdown is closed" state, not stale rows).

### Wave 3: Chat completeness + terminal

**Pre-step (integrator):** `pubspec`: `xterm`, `image_picker`, `speech_to_text`, `url_launcher`
(per D-1); manifest `RECORD_AUDIO`; Info.plist microphone, speech, photos.

| Unit | Owns | Delivers | Features |
|---|---|---|---|
| W3-A Chat rows and cards | `lib/ui/chat/**` except `composer.dart`, `lib/data/sync/**`, `test/ui/chat/**`, `test/data/chat_sync_test.dart` | Multi-question / plan / permission cards (always, deny reason), expandable tool rows (diff, todos, kids, cmd/out, plan, res), workflow card + `ui_steps` with throttle, pictures + `ui_pic` viewer with timeout, day dividers, copy, background bar + sheet, status bar, `cmds` exposed; calls W3-B's model/effort sheet | CHAT-1, CHAT-2, CHAT-3, CHAT-5 |
| W3-B Composer | `lib/ui/chat/composer.dart`, `lib/features/composer/**`, `lib/screens/phone_b/p4b.dart`, `p4c.dart`, `p4d.dart`, `p4e.dart`, `composer_sheets.dart`, tests | Attachments (photos, camera, 1600 px JPEG, limits), `@path` project picker over `list_dir_tree`, effort sheet (`ui_effort`, Auto, Ultracode when `ultraOk`), slash list, drafts (own table), voice (`speech_to_text`, timer, waveform, tentative words, fallback text). Exposes `showModelSheet(...)` for W3-A | CHAT-4 |
| W3-C Terminal | `lib/features/terminal/**`, `lib/screens/tablet_b/t4.dart`, `test/features/terminal/**` | `PdTerminal` (attach / replace on scrollback / output / input / resize debounce / re-attach on open and resume / detach when supported), key row with sticky Ctrl/Alt, paste, links with localhost rewrite, bell vibration (not during replay), cursor style, text size; phone terminal screen widget; T4 right pane; `TerminalPrefs` keys on `PrefsStore` | TERM-1, TERM-2 (runtime) |

**Post-step (integrator):** route terminal rows to the terminal screen; STATUS.

**Server / fake track:** S-C8 + S-D8 (detach). Optional S-C9, S-D9. FB-6, FB-7.

**Done when:** the CHAT-1…5 and TERM-1 checks pass on both emulators.

### Wave 4: Files, editor, search, outline

**Pre-step (integrator):** `pubspec`: `file_picker`, `path`, editor package (D-1).

| Unit | Owns | Delivers | Features |
|---|---|---|---|
| W4-A Files data | `lib/features/files/data/**`, `test/features/files/data/**` | `FilesRepo` per computer over `PdLink.rpc` (list via `list_dir` else `list_dir_tree`, read/stamped, image, write with expect/force → stamp/conflict, create, mkdir, rename, trash, import with 10 MB cap, search, head, git_status, stat), watch / unwatch re-sent on reconnect, `fs_change` stream, error → text mapping, `DocStore` (content / saved / stamp, ordered saves per path, reload when clean), annotation store | FILE-1…3 (data), FILE-6 (data) |
| W4-B File browser | `lib/screens/phone_c/p7c.dart`, `lib/features/files/ui/browser/**`, tests | P7c (breadcrumb, meta, M/U marks, long-press menu, FAB menu, upload, move folder picker, delete confirm, multi-select); tablet Files panel widget with inline new file/folder row | FILE-1, FILE-2 |
| W4-C Editor | `lib/screens/phone_c/p8.dart`, `lib/screens/phone_c/widgets/code_lines.dart`, `lib/screens/tablet_b/t3b.dart`, `t3c.dart`, `lib/screens/tablet_b/widgets/code_lines.dart`, `lib/features/editor/**`, tests | View / edit, Markdown preview, find/replace, go to line, JSON format/minify, text size, changes diff + gutter, save + conflict dialog, dirty prompt, autosave, outline (P8 sheet + panel widget), annotate + send to a session, `EditorPrefs` keys | FILE-3, FILE-5, FILE-6 |
| W4-D Search | `lib/features/search/**`, tests | Quick open (fuzzy over the tree), search in files (debounce, stale-drop), entry widgets for P7 Search, P7c 🔍 and the tablet rail panel | FILE-4 |

**Shared files owned by the integrator this wave:** `lib/screens/tablet_b/workspace.dart`,
`t3.dart`, `t3d.dart`, `lib/screens/tablet_b/widgets/side_panels.dart`, `panes.dart`,
`lib/screens/phone_c/p7.dart` (Files/Search buttons). The integrator wires the panels and file
tabs into the mixed tab list and the routes `/files/:cid?root&path`, `/files/:cid/edit`.

**Server / fake track:** S-D6 (`git_status`, `stat`), S-D7, S-C10. FB-8.

**Done when:** the FILE-1…6 checks pass on both emulators (paired app, full and view-only).

### Wave 5: Meters + settings

**Pre-step (integrator):** `pubspec`: `dynamic_color`, `package_info_plus` (D-1).

| Unit | Owns | Delivers | Features |
|---|---|---|---|
| W5-A Meters | `lib/features/meters/**`, `lib/screens/phone_c/p7b.dart`, `lib/screens/phone_b/p5b.dart`, `lib/screens/phone_c/p6.dart` + `lib/screens/tablet_a/t5.dart` (CPU/RAM on cards only), tests | Leased `sys_sample` poller (2 s, warm-up, only while visible), top processes (by, limit 10), kill in two steps + Force, session meters from `meta` (+ `ctx`/`t0` when present), limits (`limits` rpc else `agent_meters`), T4 meters panel widget | MET-1, MET-2, MET-3 |
| W5-B Settings + theme | `lib/screens/phone_c/p9.dart`, `lib/screens/tablet_a/t6.dart`, `t6b.dart`, `lib/screens/tablet_a/widgets/settings_page.dart`, `lib/features/settings/**`, `lib/app/theme/**`, tests | Persisted prefs (notifications toggles, lock-screen details, muted projects as computer+root, keep connected global), permission card (re-ask / settings), battery settings link (platform call added by request to W1-B's channel → done by this unit in `lib/platform/**` this wave), Light + Dimmed palettes from desktop CSS, Auto schedule, wallpaper colours (Android 12+), About, phone Terminal & editor page reusing T6b sections | SET-1…4 |

**Integrator:** wires the T4 meters panel into `side_panels.dart`; STATUS.

**Server / fake track:** S-D10, S-D11, optional S-D12, S-C10. FB-9.

**Done when:** the MET-1…3 and SET-1…4 checks pass.

### Wave 6: Notifications and background (Android)

**Pre-step (integrator):** manifest `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_SPECIAL_USE`, the
service with `PROPERTY_SPECIAL_USE_FGS_SUBTYPE`, receiver (not exported); `pubspec` per D-7.

| Unit | Owns | Delivers | Features |
|---|---|---|---|
| W6-A Alerts + banners | `lib/features/alerts/**`, `lib/screens/phone_a/p1b.dart`, `lib/screens/tablet_b/t3e.dart`, `lib/screens/tablet_b/widgets/toast.dart`, `lib/ui/chrome/notifications.dart`, tests | Dart port of `alerts.rs` + tests, per-session and per-(computer, root) mutes, withdraw on unblock, banner stack (phone) and toasts (tablet, max 3, 4 s timer), suppression for the session on screen, Home badge | NOTIF-1, NOTIF-2 |
| W6-B Android notifications | `android/app/src/main/kotlin/**` (alerts, service, receiver, `MainActivity` intent handling), `lib/platform/**`, tests | Channels, post / cancel by key, public lock-screen version, Allow/Deny actions with auth required, open intent → Dart (cold and warm, held until the link is up, 15 s), foreground service "Watching N computers" | NOTIF-3, NOTIF-4 (native) |
| W6-C Background policy | `lib/data/link/**`, `lib/features/background/**`, tests | `LinkHub` keeps keep-connected computers in the background, the rest close after 30 s; service on/off from the store + prefs; "2 of 3 connected" provider | NOTIF-4, SET-2 (live count) |

**Integrator:** routes for the notification open, providers; STATUS.

**Server / fake track:** optional S-C12. FB-2/3 already present.

**Done when:** the NOTIF-1…4 checks pass on the phone emulator, including cold start from a
notification.

### Wave 7: Release

- **W7-A Migration:** owns `lib/features/migration/**` and a Kotlin file under
  `android/app/src/main/kotlin/**/migration/`. Delivers REL-1.
- **W7-B iOS minimum:** owns `ios/**` except `Info.plist` (integrator). Delivers REL-2.
- **Integrator:** version, signing (same key as Tauri), applicationId release build, STATUS.

---

## 6. Decisions only the user can make (blocking)

| # | Decision | Blocks | Recommended default |
|---|---|---|---|
| D-1 | **Package policy.** OWNERSHIP says "no new packages", and PLAN says "light". Approve this list: `mobile_scanner`, `crypto`, `xterm`, `image_picker`, `speech_to_text`, `file_picker`, `path`, `url_launcher`, `dynamic_color`, `package_info_plus`, an editor (`re_editor` + `re_highlight`) | waves 1, 3, 4, 5 | Approve the list. Use **native channels** instead of `flutter_secure_storage`, `permission_handler`, `device_info_plus`, `flutter_local_notifications` and the background-service plugins (Tauri already has the Kotlin for these). Prefs on the existing sqflite instead of `shared_preferences`. |
| D-2 | **Are desktop and companion changes in scope** (section 3)? Without them the P1 preview, branch names, M/U marks, file size/time, Context %, Codex limits, terminal detach and the Playdown-closed state cannot match the design | waves 2–5 | Yes for every "Req" row. The app hides each element when the server lacks the field, so old desktops keep working. |
| D-3 | **Screens the design does not draw:** pairing flow, Removed dialog, phone terminal screen, expanded tool rows / workflow card, picture viewer, question cards, background bar, day dividers, phone Terminal & editor page | waves 1, 3, 5 | Port the Tauri behaviour and texts into the v5 components. No new mockup round. |
| D-4 | **"Agent" in P3/T2:** chat UI (`ui_open`) or the agent in a terminal (`open {agent:true}`)? | wave 2 | Agent = `ui_open` (chat UI, the "UI" badge). Terminal = `open {agent:false}`. |
| D-5 | **P7 "Access (view only / full)":** the protocol lets only the computer change access | wave 1 | Read-only row: "Full access · Change it on the computer: Settings ▸ Devices". No server change. |
| D-6 | **Forget:** local only, or also remove the device on the computer (frees one of 12 slots, voids the token)? | wave 1 | Add S-C1 self-unpair. Fall back to local-only on older companions. |
| D-7 | **Background engine (wave 6):** native Kotlin socket + Kotlin alert tracker, or a foreground service that keeps the app process (and the same Dart `LinkHub` + Dart tracker) alive | wave 6 | Foreground service + the main Dart engine (one tracker, one link stack). Measure in phase 5 (performance, out of scope now). |

### Non-blocking defaults (applied unless the user says otherwise)

| # | Topic | Default |
|---|---|---|
| D-8 | Chat store key after a re-pair (`deviceId` changes) | Accept the orphaned cache; no companion computer id for now. |
| D-9 | HTML Preview / "Open in browser" (T3b ⋮) | Hidden on devices in v1 (Tauri on Android had no HTML preview either). |
| D-10 | `playdown://pair` deep link (system camera opens the app) | Add the intent filter in wave 1 (no server change). |
| D-11 | Version for About/store | Superseded by DECISIONS.md D-11: build number = `major*1000000 + minor*1000 + patch` (1.1.0+1001000); no bump per test build; release APK `--target-platform android-arm64` without `--split-per-abi`. |
| D-12 | Allow/Deny buttons on system notifications | Keep (Tauri parity): simple requests only, full access only, phone unlocked. |
| D-13 | Process CPU % (can exceed one core) | Divide by `cores`, clamp to 100. |
| D-14 | Meter thresholds | Design's 60 / 85 for both CPU and RAM (ignore macOS pressure). |
| D-15 | iOS background alerts | In-app only until phase 6 (APNs relay decision). |

---

## 7. Out of scope now

- **Performance and size (phase 5):**
  - racing addresses in parallel;
  - lazy and visible-only rendering;
  - poll tuning;
  - ABI split;
  - background traffic measurement (S-C12 is optional for that reason).
- **iOS push / APNs relay (phase 6).**
- **Deferred server items:** chunked uploads (S-D14), search cancel (S-D15), `ui_warm`,
  `voice_transcribe`, HTTPS-via-Tailscale publishing beyond S-C2.

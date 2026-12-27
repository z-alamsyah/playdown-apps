# Chat sync v2 on the phone: status (2026-12-24)

Spec: `docs/CHAT_SYNC.md` (section 5 + addenda). Data layer: `lib/data/sync/`, `lib/data/link/`.
UI: `lib/ui/chat/live_*.dart`, `lib/screens/phone_b/live_session.dart`, the tablet live tab, and the debug screen `/dev`.
Nothing is committed.

## Result

- `flutter analyze`: 0 issues.
- `flutter test`: 189 passed, 2 skipped (the live tests). Those 2 were also run against a fresh fake companion (v2 and `FAKE_OLD_DESKTOP=1`) after the fixes, and both passed.
- Goldens: all 62 PNGs under `test/` are byte-identical before and after (shasum compare).
- Live test: run on emulator-5554 (phone) and emulator-5556 (tablet, landscape) against the `/tmp/pdr-sync` fake bridge and companion. Only `com.zico.playdown.mobile.dev` was reinstalled. Every fake process I started is stopped.

## Review findings, all fixed

| # | Problem | Fix | Test |
|---|---|---|---|
| 1 | The binding addendum was not built: stored turns older than the window were never re-checked. After a desktop restart, or a rewind while no phone watched, stale turns would stay forever. | Track `_freshLo`, the lowest ix confirmed this session (from a matching `win` or a covering page). Stored turns below it are shown at once, then checked by a background `ui_page` with `have` (no spinner, one at a time, top down). Only changed turns are replaced. `_freshLo` resets on reconnect. A scroll past the store while a check is out waits for it and then asks (`_wantOlder`). | `chat_sync_test` "review fixes" group (5 tests) + 2 updated tests |
| 2 | A `ui_page` that left before a rewind and arrived after it reset `n` back up. The turns the rewind removed could then come back. | A page only ever lowers `n`. | "a page older than a rewind…" |
| 3 | `ChatStore.flush` chained on `_running`. One failed transaction broke every later write and read for the life of the app. | The transaction error is caught, so the chain keeps going. | (code path) |
| 4 | `loadOlder` left `_storeBusy` true if a store read threw, so paging stopped for good. | `try/finally`. | (code path) |
| 5 | The markdown/row caches in `LiveChatList` grew with every turn scrolled through. The old trim only dropped rows outside the view, and after scrolling to the top that is the whole chat. | LRU with at most 160 entries (`LiveChatList.cacheMax`). | `live_chat_test` "keeps the parsed-row caches bounded" (600 turns) |
| 6 | `PdLink.disconnect()` did not emit `close`. Open chats still thought they were connected, and a send stayed "sending" until the 20 s timeout instead of going to "Waiting for connection". | `close` is emitted when a socket was open. | `link_test` "disconnect tells the chats…" |
| 7 | The debug connect screen showed the token / paired key in plain text, so it ended up in screenshots. | Both fields are obscured. | screenshot `a2` |
| 8 | Check pages asked for `n=50`, which also pulled in turns below the view that nobody asked for. Live, this showed as `sent=25` on c2. | A check asks only for `fresh − lowest shown`. | "a check asks only for the shown turns…" |

I also added debug-only instrumentation, `lib/data/sync/debug.dart`. It prints `PDSYNC <epoch ms> …` lines in debug builds only: store read, ui, page ask/answer, send confirmed, first content, bubble drawn, and the view range with an `ok` check that turns are contiguous with no send duplicated by a turn. It never logs the token, the address query or message text.

Reviewed and found OK:
- `cid`: 22 characters from `Random.secure`, about 132 bits.
- Sockets and timers: generation counter, all timers cancelled in `close()`.
- Engines linger 60 s after a chat is left (longer while a message is unsent).
- No flashing: a view is emitted only on change, and a send's bubble is removed in the same view that adds its turn.
- SQL runs on sqflite's native thread. Only the JSON decode of at most 50 rows runs on the UI isolate.

## Live evidence (`docs/sync-shots/`)

| Goal | Result | Evidence |
|---|---|---|
| a. First open shows the newest turns | c1 (230 turns): view `180..229` drawn 146 ms after the tap | `a1-phone-first-open-uncached.png`, `a-phone-open-timing.log` |
| a. Reopen after killing the app: content in the first frame, no Loading | Store read 32–48 ms; first frame with 50 turns 120–133 ms after the tap; content already visible during the route transition. Attach went with `have=50` and got 0 turns back. | `a2-phone-reopen-after-kill-transition.png`, `a-phone-open-timing.log` |
| b. Scroll to the very top, each ix once | Pages before=180→130→80→30 reached ix 0. Final view `0..229 len=230 ok=true atTop=true`. DB: 230 rows, 230 distinct ix, 0..229. | `b-phone-paging.log`, `b-phone-db-check.txt`, `b3-phone-very-top.png` |
| b. No jump when a page lands | The fake was paused (SIGSTOP) with the page out and the user scrolled into the spinner row. After it landed, everything below the spinner row is pixel-identical (diff only in the spinner row → turn 129). | `b1-phone-page-in-flight.png`, `b2-phone-page-landed-same-position.png` |
| c. Streaming: appends while at the bottom | Tablet c2: follows the bottom with Stop showing | `c1-…-t0.png`, `c2-…-t9s.png` |
| c. Scrolled up: nothing moves | Over 9 s and about 2 new turns, the transcript area is pixel-identical; only the Send/Stop button changed | `c3-tablet-scrolled-up-t0.png`, `c4-tablet-scrolled-up-t9s.png` |
| d. Send: bubble at once with spinner, replaced by the turn | Bubble with spinner, composer cleared, cursor kept; the turn replaced it in the same place | `d1b-phone-send-spinner-3-frames.png`, `d1-…png`, `d2-phone-send-confirmed-turn.png` |
| d. busy → Not sent · Retry → Retry → one turn | "Not sent · Retry" shown. Retry reused the cid (fake log: same cid twice, delivered once). DB: exactly one turn with each cid (ix 230, 231). | `d3-phone-busy-not-sent-retry.png`, `d4-phone-retry-confirmed.png`, `d-phone-db-cid-check.txt` |
| e. Companion killed mid-stream and restarted (same folder/port, paired keys) | Both apps reconnected. Tablet c2 got the 3 missed turns (`have=50 sent=3`); view `ok=true`; DB 116 rows = 116 distinct, 80..195, n=196. Phone c1 re-checked its stored range in 4 pages, each with 0 turns back. | `e-tablet-companion-restart.log`, `e-tablet-db-check.txt`, `e-phone-companion-restart.log`, `e1-tablet-after-companion-restart.png` |
| e. `rewind c1 200` | View `0..199 len=200 ok=true`; DB 200 rows, 0..199, n=200 | `e-phone-rewind.log`, `e-phone-db-after-rewind.txt`, `e2-phone-after-rewind-200.png` |
| f. `FAKE_OLD_DESKTOP=1` | 40-turn window, no `ui_page` sent (fake log: 0), no spinner at the top. Send confirmed by text match in 309 ms. | `f1/f2/f3-phone-old-desktop-*.png`, `f-phone-old-desktop.log` |

## Measured numbers (debug build, emulator, companion on the host at 10.0.2.2)

| What | Value |
|---|---|
| Time to first content, cached, cold app start (tap → frame with turns) | 133 / 127 / 120 ms (store read 47 / 48 / 32 ms) |
| Time to first content, cached, engine still in memory (back + reopen) | 26 ms |
| Time to first content, uncached (nothing stored) | 146 ms (c1, first query of the app); 57 ms (c2, warm app); 161 ms (tablet c2) |
| Page load (ask → merged into the view) | 9 / 15 / 8 ms (load pages); 3–15 ms for check pages |
| Send → bubble drawn | 12 / 10 / 20 ms |
| Send → confirmed (turn with the cid replaces the bubble) | about 305 ms (retry) and 309 ms (old desktop). The fake echoes after about 300 ms, so the phone adds about 5–10 ms. The 1646 ms in the log is the send made while the fake was paused for the screenshot. |

On loopback the network is about 10 ms, so cached and uncached opens look alike here. The point of the cached path is that it does not depend on the network: on a real LAN or Tailscale link, the uncached time grows by at least one round trip, and the cached time stays the same.

## Known gaps

- **Memory per open chat is not capped.** Every turn held for an open chat (`_held` and the view) stays in memory: scrolling to the top of a 2000-turn chat keeps 2000 turn maps, and a chat that streams while open keeps growing. Per-row widget caches are capped (finding 5), and an engine is closed 60 s after its chat is left.
- **A check can move content in one case.** When a check replaces stored rows whose content really changed (a rewind below the window while unwatched), a changed row below the viewport in the older half can shift what is on screen. A desktop restart changes hashes but not content, so it does not cause this.
- **Old desktop (v1):** the window slides as turns arrive, so the oldest shown turn drops away. Scrolled to the very top, that can move content (the spec's v1 behaviour).
- **Offline open not shown on device.** The debug screen lists chats from the live `sessions` event, so a chat cannot be opened while disconnected. The store path itself is covered by the "kept chat in the first frame" tests.
- **Unsent messages are kept in memory only.** They do not survive an app restart.
- The emulator's `network delay` did not affect host loopback traffic. A slow page was simulated by pausing the fake bridge (SIGSTOP/SIGCONT).
- Streaming-append was verified live on the tablet; the phone uses the same `LiveChatList`.
- UI simplifications listed in the UI report remain:
  - tool rows do not expand;
  - "Picture" is shown instead of a thumbnail;
  - no day dividers or copy button;
  - questions are single-question only;
  - attach, voice and drafts are not wired;
  - `/dev` has no Settings entry.
- `build/app/outputs/flutter-apk/app-debug.apk` has a paired key for the (now stopped) fake companion built in through `PD_DEV_WS`. Do not share it.

## Files changed in this pass

- `lib/data/sync/chat_sync.dart`: re-validation, page `n` guard, `_storeBusy` `try/finally`, check-page size, debug logs.
- `lib/data/sync/store.dart`: the write chain survives a failed transaction.
- `lib/data/sync/debug.dart` (new): debug-only `PDSYNC` logging.
- `lib/data/link/link.dart`: `disconnect()` emits `close`.
- `lib/ui/chat/live_list.dart`: LRU-capped caches, debug view/first-content/bubble logs.
- `lib/ui/chat/live_chat.dart`: send-tap mark.
- `lib/screens/dev/dev_connect.dart`: obscured address/token fields, tap mark.
- Tests:
  - `test/data/chat_sync_test.dart`: 5 new tests, 2 updated.
  - `test/data/link_test.dart`: 1 new test.
  - `test/ui/chat/live_chat_test.dart`: 1 new test.

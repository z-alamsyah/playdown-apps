# Chat sync v2: local cache, paging, instant send

Goal: opening a session is instant (from the phone's own store), new turns are appended,
older turns load as you scroll up (20 at a time, see "In parts"), and a sent message appears at once.
No blinking, no duplicates, no lost turns. Old clients (Tauri app, page.html) keep working:
every change below is additive.

Chain: phone (Flutter) ⇄ WebSocket ⇄ companion (playdown-remote) ⇄ line socket ⇄
desktop hub (playdown `src-tauri/src/bridge.rs`) ⇄ desktop frontend (`src/lib/claude-ui/remote.ts`).

## Today (v1)

- Frontend keeps the last 40 turns of a chat (`MAX_TURNS`), polls every 250 ms, and sends
  `bridge_ui_state {offset, from, turns[from..]}`. The hub keeps that window and serves a
  `ui_attach` from it (whole window). The companion forwards ops and fans `ui` events out to
  phones that watch the chat; it coalesces attaches (`ui_attach` / `ui_reask`).
- Turn `k` keys come from a process-wide counter: not stable across restarts or reloads.
- `ui_send` has no id and no answer; a message dropped (busy, files failed) is silent.

## v2 additions

### 1. Turn identity: absolute index + hash
- Every turn object sent to phones gets `ix` (absolute index in the chat, 0 = first turn)
  and `h` (hash of the turn's JSON without `ix`/`h`; 32-bit FNV-1a, base36). The frontend
  already stringifies every turn in `push()`; hash that string.
- Every `ui` event gets `n` (total turns in the chat) and `win`: `[[ix, h], …]` for the
  hub's whole window (≤ 50 turns). `win` lets a phone check its copy and find what it lacks.
- `MAX_TURNS` becomes 50.
- `meta.sid` = the Claude session id (uuid) when known. Phones key their store by
  computer + `sid` (the row id `id` changes across desktop restarts); before `sid` is known,
  by computer + `id`.

### 2. Attach with what the phone already has
`{"op":"ui_attach","id":…,"v":2,"have":[[ix,h],…]}` (≤ 50 pairs: the phone's newest turns).
- The hub replies with the normal `ui` event, but `turns` holds only the turns of its window
  whose `ix` is missing from `have` or whose `h` differs (plus `n`, `win`, meta, pending,
  cmds). `from`/`offset` stay as today for v1 readers; v2 readers use `ix` per turn.
- Without `v:2` / `have`: exactly today's behaviour.
- Companion: forward the phone's own `ui_attach` line (with `have`) to the hub instead of a
  synthetic one, both for the first watcher and for a re-ask. Fan-out stays as today: other
  phones that watch the same chat get the reply too, which is harmless (merging is idempotent,
  see 5).

### 3. Older turns: paging
`{"op":"ui_page","id":…,"before":<ix>,"n":50,"have":[[ix,h],…]}` → read-only (view-only
phones may). The hub passes it to the frontend (`bridge://ui`), which answers from
`s.chat.turns` (the full chat, not just the window) via a new command
`bridge_ui_page {id, before, turns}`; the hub sends
`{"ev":"ui_page","id":…,"before":…,"n":<total>,"turns":[…with ix,h]}` to companions watching
that chat (same fan-out as `ui`). Turns in `have` with the same hash are left out. `n` ≤ 100.
`before` = 0 → empty page with `turns: []` = the very top was reached.

### 4. Send with a client id, and an answer
- `ui_send` gets `cid` (≤ 64 chars, phone-made, unique per message).
- The frontend keeps the `cid` on the user turn it creates (`ChatModel` user turn field) and
  `simpleTurn` emits it as `cid`. That turn arriving in the stream IS the confirmation.
- If the message is not sent (busy, starting, empty after file saving failed, unknown chat),
  the frontend emits `{"ev":"ui_ack","id":…,"cid":…,"ok":false,"why":"busy|starting|empty|gone"}`
  through the hub (fan-out like `ui`). Optionally `ok:true` once the turn exists.
- The frontend remembers the last 200 `cid`s per chat and ignores a repeated `ui_send` with a
  known `cid` (a retry after a lost connection must never send twice).

### 5. Phone rules (Flutter)
- **Store**: SQLite (sqflite, system SQLite) table `turns(chat, ix, h, json)` PK (chat, ix),
  table `chats(chat, n, meta, updated)`. Keep at most 60 chats (least recently opened go).
- **Open**: read the newest 50 turns from the store and draw them in the same frame the page
  appears (no "Loading…" when the store has them). Then send `ui_attach v:2` with `have`.
- **Merge** (`ui`, `ui_page`): for every turn, put it at `ix` (replace if `h` differs, skip if
  equal). If `n` < what the store holds, drop turns with `ix ≥ n` (rewind / fork). After a `ui`
  event, compare `win` with the held turns: any `ix` in `win` that is missing or has another
  `h` → send `ui_attach v:2` again with the current `have` (at most once per 2 s). Never
  "clear and reload" — that is what blinks.
- **Paging**: the list is a reversed `ListView` (newest at the bottom, anchored), so adding
  older turns at the far end never moves what is on screen. Scrolling within ~1.5 screens of
  the top loads the next 50 from the store; when the store has no more (lowest held `ix` > 0
  and no lower rows), send `ui_page before=<lowest ix>` and show a small spinner row at the
  top; at `ix` 0 show nothing more. Only visible rows are built (`ListView.builder`), keyed by
  `ix`.
- **Instant send**: on Send, add a local bubble with `cid` and a small spinner at the bottom,
  clear the composer, keep the view at the bottom. When a turn with that `cid` arrives, remove
  the local bubble in the same state update that adds the turn (same look → no visible swap).
  `ui_ack ok:false` → the bubble shows "Not sent · Retry" (Retry reuses the `cid`).
  Offline → the bubble waits ("Waiting for connection") and is sent on reconnect with the same
  `cid`. 20 s without the turn or an ack → "Not sent · Retry". Old desktop (no `cid` echo):
  the first new user turn whose text starts with the local text confirms it.
- **Old desktop** (turns without `h`): no store validation; behave as v1 (whole window,
  replace), paging off.

## Addenda after the desktop/companion review (binding)

- A v2 attach reply is a **contiguous suffix**: the window from the first turn the phone lacks
  or holds differently. `ui_page` events carry `from` (lowest ix covered); ask `before = from`
  next. Pages may stop early (~2 MB); an empty page with `from > 0` means "all skipped by
  `have`", keep paging. Top = `from == 0`.
- The real desktop never sends `ui_ack ok:true`; the turn with the `cid` is the confirmation.
  Treat every `ok:false` as not sent; `why` ∈ `busy | starting | empty | gone | readonly | big`.
- `cid`: 1–64 chars of `A-Z a-z 0-9 . _ : -`, otherwise the message is refused.
- Check `hello.proto ≥ 3` before using `ui_page` / `have`; an older companion drops them
  silently (then: v1 behaviour, paging off).
- **Re-validate stored turns older than the window**: when the user scrolls into turns that
  came from the store (not received this session), send `ui_page` with `have` for that range
  (unchanged turns are skipped, so it is cheap) and merge. Needed because after a desktop
  restart every hash changes (turn keys reset, `ui_pic` uses them), and a rewind below the
  window while no phone watched leaves stale stored turns. Show stored turns immediately; the
  merge replaces only what changed (no blink).
- `ui_page` / `ui_ack` are not replayed if a companion lags: re-ask a page after a timeout
  (e.g. 8 s); sends rely on the 20 s timeout.

## In parts (companion proto 10)

Made by the companion (`src/shape.rs`) from what the desktop already sends; the desktop is
unchanged. The wire format is in the companion's README, "From proto 10 on". In the app:

- Opening shows 10 turns, then 20 and 20 more come by themselves; scrolling up loads 20 at a
  time. From the phone's own store it is the same 10, 20, 20.
- A turn over 64 KB comes with its last rows only (`SyncTurn.cut` = rows left out). "Show N
  earlier steps" and copying the reply load all of it (`ChatSync.loadWhole`).
- While Claude writes, only what changed comes (`steps.dart`), on top of the version held
  here. A change that does not fit is dropped and the turn asked for again.
- With an older companion everything works as before: 50 turns at once, whole turns.

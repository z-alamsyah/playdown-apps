# W5-A Meters: unit report (wave 5)

Features: MET-1 (computer meters), MET-2 (session meters), MET-3 (Claude limits + Codex line).
Status: done. All code lives in new folders. No existing file was edited and no package was added.
Tests: `flutter test test_wip/W5-A` passes 44 of 44. `flutter analyze lib/features/meters test_wip/W5-A` reports no issues.

## What the integrator must do (summary)

1. P7b: in `computer_detail.dart`, replace `_MetersTab(computer: c)` with `ComputerMetersTab(computer: c)`.
2. P5b: make `P5bScreen.build` return `P5bLiveScreen(sessionId: sessionId, computerId: computerId)`.
3. P6 and T5: watch `meteredComputerViewsProvider` in place of `computerViewsProvider` (one line in each screen).
4. T4: in `workspace.dart`, show `LiveMetersPanel(...)` for the live Meters panel in place of `TabletPanelSoon`.
5. Move the tests into `test/features/meters/` and remove the `lib/features/meters/**` analyzer exclude.

The exact edits are in the integration steps section below. Steps 1, 2 and 4 keep the goldens unchanged: tests show the new widgets render pixel-identical to the current ones in mock mode.

## Files

| File | What |
|---|---|
| `lib/features/meters/meters.dart` | Barrel: one import for screens |
| `lib/features/meters/meter_texts.dart` | Texts the mockup does not draw (D-3, taken from the desktop MetersPanel) |
| `lib/features/meters/data/meter_wire.dart` | Lenient parsers: `SysSample`, `ProcRow` / `TopProcs`, `LimitWindow`, `TermMeter`, `LimitsReading` / `CodexLimits` (S-D11), `AgentProvider`, `epochTime` |
| `lib/features/meters/data/meter_format.dart` | Formatting: `ramLine` "25.0 / 32 GiB", `coresLine`, `levelWord` Normal/Busy/High, `formatTokens` "41.2k"/"240k", `formatCost`, `formatRunning` "1h 2m", `resetsIn` "resets in 2h 10m", `processPercent`, `agentsLine` |
| `lib/features/meters/data/meter_engine.dart` | `ComputerMeters`: one engine per computer, leased polling; `MeterPort`; `MeterError`; `isNotAvailable` |
| `lib/features/meters/data/meter_providers.dart` | Riverpod providers and view models (listed below) |
| `lib/features/meters/data/meter_actions.dart` | `meterActionsProvider`: sort (saved as a pref), stop / force, Codex login |
| `lib/features/meters/ui/meter_widgets.dart` | Ring gauge, legend, "CPU ▾" label + menu, process row, two-step stop dialog, a note line that clears itself, `MeterClock` ticker |
| `lib/features/meters/ui/computer_meters_tab.dart` | `ComputerMetersTab`: live P7b Meters tab, drop-in for `_MetersTab` |
| `lib/features/meters/ui/p5b_live.dart` | `P5bLiveScreen`: live P5b, same constructor as `P5bScreen` |
| `lib/features/meters/ui/t4_meters_panel.dart` | `LiveMetersPanel`: live T4 side panel |
| `test_wip/W5-A/*` | `fakes.dart` (fake port + fake clock), `format_wire_test.dart`, `engine_test.dart`, `golden_match_test.dart`, `live_ui_test.dart`, `flutter_test_config.dart` (loads the test fonts) |

## How it works

- **Leases** follow the desktop `meters.svelte.ts`. Each autoDispose provider holds a lease on `ComputerMeters` while a widget watches it. No lease, app in the background, or computer offline means no timer runs and no rpc is sent.
- **sys_sample** is read when the first lease starts, again after 400 ms (warm-up, because CPU needs two readings), then every 2 s. If the first read is still in flight when the warm-up fires, one more read is taken after it lands. Several views share one poller.
- **top_processes** `{by, limit: 10}` is read every 3 s. The "CPU ▾" menu offers CPU or RAM: rows on screen are re-sorted at once, then read again. The choice is saved in PrefsStore as `meters.procsBy`.
- **Bar values:** CPU is `cpu / cores`, clamped to 100. RAM is `mem / mem_total`.
- **Supported flag:** `supported:false` shows "macOS only for now.". A "not available" error is treated the same way.
- **Stopping a process** takes two steps: a long press, then a confirm dialog ("Stop node?" → Stop).
  - It sends `kill_process {pid, started, force:false}` and reads the list again 700 ms later.
  - If the process is still listed 2.5 s after it was asked to quit, the next long press offers "Force quit node?".
  - Result lines: "Asked node to quit." or "Force quit node.". On an error, the computer's own text is shown, e.g. "The process has already ended.".
  - No stop is offered on Playdown's own process, on a view-only device, or in mock mode.
- **Agents**, read only while a limits or terminal-session view is on screen:
  - `agent_meters {ids: the computer's terminal ids}` every 5 s;
  - `limits` (S-D11) every 60 s; a reading younger than 60 s is reused when the view reopens;
  - `agent_providers` once (15 s timeout).
- **Fallbacks:**
  - Without `limits` ("not available remotely"), Claude's limits come from the freshest terminal status line that has limits, and the Codex line is hidden.
  - With S-D11, the Codex line shows. "Log in" calls `agent_login {provider:"codex"}` (S-D12). If the computer answers "not available", or the device is view-only, the line reads "… · log in on the computer".
  - With no readings at all, the card shows the desktop note: "Limits show after the next Claude Code reply in a Playdown terminal." When Claude Code is installed but its status line is not connected, it shows "No account connected. Connect your agents in Settings to see their plan limits here."
- **Session meters (MET-2):**
  - Chat sessions use `meta`: `tok` (tokens), `cost`, `ctx` for "Context used %" (the bar is hidden without `ctx`), `t0` for running time (ms, seconds also accepted). Without `t0`, the running workflow's time is used (`wf.el` + asOf). The agents line comes from `wfs[].ag` + `bg`(k=agent), e.g. "9 agents running in the workflow".
  - Terminal sessions use their `agent_meters` row: `context_used`, `cost_usd`, `context_used / context_size`.
  - "resets in" and the running time count on through `MeterClock`, which ticks every 15 s in live mode only.
- **Unknown values** read "n/a", never 0. While offline the rings show "Meters show when the computer is online.", not stale numbers.
- **Mock mode:** while `metersLiveProvider` is false (`computersLiveProvider` false: goldens, gallery, other groups' tests), every provider returns the design's fixtures (Mock.*) and nothing is read.

## Public API (providers)

| Provider | Type | Used by |
|---|---|---|
| `metersLiveProvider` | `Provider<bool>` (= `computersLiveProvider`) | all |
| `meterPortProvider` | `Provider<MeterPort>` (`MetersLinkPort` over `computerLinksProvider`) | engine |
| `meterClockProvider` | `Provider<SyncClock>` | engine, `MeterClock` |
| `meterVisibleProvider` | `Provider<ValueListenable<bool>>` (AppLifecycleListener) | engine |
| `computerMetersProvider(cid)` | `Provider.family<ComputerMeters,String>` | actions |
| `meterLeaseProvider((cid, kind))` | autoDispose lease, kind ∈ sys / procs / agents | internal |
| `computerSysProvider(cid)` | `SysView` {online, cpu, ram, cores, ramUsed, cpuWord, ramWord} | P7b, P5b, T4 |
| `computerProcessesProvider(cid)` | `ProcessesView` {supported, loading, by, rows[ProcView], error} | P7b, T4 |
| `computerLimitsProvider(cid)` | `LimitsView` {fiveHour, weekly, codex, note, loginSupported} | P7b, P5b, T4 |
| `sessionMetaProvider(SessionKey)` | `Json?` (defaults to `chatMetaProvider(ChatRef)`; a test seam) | session meters |
| `sessionMeterViewProvider(SessionKey)` | `SessionMeterView` {listed, tokens, cost, running(now), contextPercent, agentsLine, shortLine} | P5b, T4 |
| `meteredComputerViewsProvider` | `List<ComputerView>`: `computerViewsProvider` plus CPU/RAM on online computers (holds their sys lease) | P6, T5 |
| `withMeters(view, sys)` | helper | |
| `meterActionsProvider` | `setProcsBy`, `forceable`, `stop`, `login` | widgets |
| `MeterPrefs.procsBy` | `PrefKey<String>` `meters.procsBy` | |

Names do not clash with the mock providers: I renamed mine to `sessionMeterViewProvider` because `data/mock/providers.dart` already has `sessionMetersProvider`.

## Contracts used

- `ComputerLinks` (`features/computers/ui/wiring.dart`): `status`, `changes`, `rpc`. Terminal ids come from `LinkStatus.sessions` rows whose `kind != 'claude-ui'`.
- `chatMetaProvider` (`ui/chat/chat_providers.dart`); `liveSessionProvider` and `sessionsOfComputerProvider` (sessions data); `computerViewsProvider`, `computerViewProvider` and `computerViewOnlyProvider` (computers UI); `prefsStoreProvider`.
- Wire formats follow FEATURE_MAP section 3 and the desktop sources (`meters.rs`, `procs.rs`, `meter_bridge.rs`). For S-D11, each window is `{used_percentage 0..100, resets_at epoch s}`; `used` as a 0..1 share or `percent` are also accepted, and resets in ms are accepted. For S-D10, `meta.ctx` is in tokens and `meta.t0` is epoch ms.

## Tests and results

`flutter test test_wip/W5-A` passes 44 of 44.

- `format_wire_test.dart` (15): parsers, formats, session view (chat with and without `ctx`/`t0`, terminal, mock).
- `engine_test.dart` (12):
  - no lease means no reads; immediate read, 400 ms warm-up, then 2 s;
  - shared leases; warm-up while the first read is held;
  - offline and background pause and resume;
  - procs `by`/`limit`, re-sort, unsupported, unknown command;
  - stop, 700 ms re-read, Force after 2.5 s, error text, forgetting a process that left the list;
  - limits fallback to terminals; S-D11 Codex line plus login fallback; notes; limits reuse within 60 s.
- `golden_match_test.dart` (3), mock mode, matching only (never writes):
  - `P5bLiveScreen` matches `test/goldens/P5b.png`;
  - P7's page with `ComputerMetersTab` matches `test/goldens/P7b.png`;
  - `LiveMetersPanel` matches the mock `MetersPanel` pixel for pixel.
- `live_ui_test.dart` (14), fake computer:
  - P7b: rings (n/a, then 37 %), limits, processes; sort menu (RAM, saved); long press → Stop → `kill_process` → "Asked node to quit." → Force quit after 2.5 s; Cancel; error line clears after 3.5 s; no stop on Playdown itself or when view-only; unsupported; offline; leaving the tab stops polling; Codex Log in falling back to "log in on the computer".
  - P5b: chat (136k, $0.42, 1h 2m, 68 %, agents line); no context bar without `ctx`; terminal; session gone.
  - T4 live panel.
  - P6/T5 cards: CPU/RAM only on online computers, and the lease is released.
  - Mock mode gives the design numbers.

## Integration steps (exact)

1. **P7b** (`lib/screens/phone_c/widgets/computer_detail.dart`, owner W1-D):
   - Add `import '../../../features/meters/meters.dart' show ComputerMetersTab;`.
   - In `_ComputerDetailState.build`, change `1 => _MetersTab(computer: c),` to `1 => ComputerMetersTab(computer: c),`.
   - Delete `_MetersTab`, `_LimitLine`, `_SortLabel`, `_SmallDownTriangle`, `_RingGauge` and `_Legend` once nothing uses them. Keep `ProcessRow` if anything else imports it.
   - `p7b.dart` needs no change. The P7b golden is unchanged (verified).
2. **P5b** (`lib/screens/phone_b/p5b.dart`): replace the body of `P5bScreen.build` with `P5bLiveScreen(sessionId: sessionId, computerId: computerId)` (import `features/meters/meters.dart`).
   - Alternative: in `lib/app/router.dart:313`, build `P5bLiveScreen(...)` directly.
   - The P5b golden is unchanged (verified).
3. **P6** (`lib/screens/phone_c/p6.dart`) and **T5** (`lib/screens/tablet_a/t5.dart`): change `ref.watch(computerViewsProvider)` to `ref.watch(meteredComputerViewsProvider)` (import `features/meters/meters.dart`).
   - The cards (and T5's Meters tab, which reads the same `ComputerView.cpu/ram/cores/ramUsed`) then show live CPU/RAM.
   - Mock mode returns the same views, so the goldens are unchanged.
4. **T4** (`lib/screens/tablet_b/workspace.dart`, `_sidePanel`), live branch: for `SidePanel.meters` return
   `LiveMetersPanel(computerId: widget.computerId!, sessionId: active == null ? null : _liveSessions[active.id]?.id)`
   in place of `TabletPanelSoon` (`active` = `_panes[_focus].current`, already computed there).
   - Optional: the mock branch may also use `LiveMetersPanel(computerId: _computer.id)` (pixel-identical to `MetersPanel`, verified), or keep `MetersPanel`.
   - `side_panels.dart` needs no change.
5. **Tests:**
   - Move `test_wip/W5-A/*.dart` to `test/features/meters/` and delete `test_wip/W5-A/flutter_test_config.dart` (`test/` has its own).
   - In `golden_match_test.dart`, change `'../../test/support/frames.dart'` to `'../../support/frames.dart'`.
   - Remove `lib/features/meters/**` from the `analyzer: exclude:` block in `analysis_options.yaml`.
6. **Routes:** none new. `/session/:cid/:sid/meters` (P5b) and `/computers/:cid?tab=meters` (P7b) already exist. The P5b "More" link pushes the latter.
7. **Platform, Kotlin, Swift, manifest:** none.
8. **Packages:** none.

## Server and fake needs for live acceptance

- **Companion (S-C10):** mirror `limits` in `RPC_READ` and `agent_login` in `RPC_WRITE` (with S-D11/S-D12). `sys_sample`, `top_processes`, `kill_process`, `agent_meters` and `agent_providers` are already allowlisted.
- **Fake (FB-9):**
  - `sys_sample` with a null first CPU and varying values;
  - `top_processes` honouring `by`/`limit`, plus `FAKE_PROCS=unsupported`;
  - `kill_process` logging `KILL`, plus error modes;
  - `agent_meters` rows with `five_hour`/`seven_day`/`context_size`;
  - `agent_providers`;
  - `meta.ctx`/`t0` and `limits` once S-D10/S-D11 land.
- Acceptance MET-1 "polling stops when leaving the screen" is covered by the leases (see the known limit below).

## Notes and known limits

- **"Only while visible"** means while the widget is mounted and the app is in the foreground. go_router keeps a page mounted under a pushed route, so P6 keeps reading `sys_sample` for its online computers while P7 is open on top. That is one call per computer every 2 s. If this matters, the integrator can skip `meteredComputerViewsProvider` when `TickerMode.of(context)` is false (performance is out of scope).
- Process stop wording follows the FEATURE_MAP acceptance ("Stop"). The flash texts are the desktop's.
- The phone has no CPU sparkline (not in the design). `cpuHistory` is kept on the engine (60 readings) in case a later design wants it.

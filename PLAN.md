# Playdown Mobile (Flutter) — work plan

One Flutter app for Android + iOS, phone and tablet/iPad. It replaces the Tauri mobile app
(`playdown/mobile`). The approved design is the source of truth:

- `design/mockup.html` — mockup v5 (approved 2026-12-24)
- `design/reference/NN-<screen>.png` — one PNG per screen, captured from the mockup with the
  yellow callout dots hidden. Phone 360x760 frame (8px bezel), tablet 1180x720 frame (10px bezel).
  Bezel, status bar ("14:04") and gesture bar are part of the frame, not the app.

## Rules

- **100% match the design.** Same layout, spacing, colours, radii, text (English UI strings,
  exactly as in the mockup), icons as close as Material Icons allow.
- **Light by default.** Minimal dependencies, no heavy packages, nothing that wakes the device
  when idle. Budget targets (checked in phase 5): APK arm64 < 12 MB, idle RAM < 120 MB.
- Same `applicationId` as the Tauri app (`com.zico.playdown.mobile`) so the release is an update.
  Debug builds use the suffix `.dev` so they install next to the Tauri app.
- Version 2.0.0 (build 2000001), above the Tauri 1.0.0 (1000001).

## Phases

| # | Phase | Output | How |
|---|---|---|---|
| 1 | **UI with mock data** (this run) | Every screen P0–P9 and T0–T6b, navigation working, golden tests matched against `design/reference` | Workflow: Foundation → Components → Screens (build + audit per group) → Verify |
| 2 | Protocol / data layer in Dart | Pairing (QR + code), LAN/Tailscale link, multi-computer, sessions, Claude chat stream, permissions, files read/write, search, outline, meters, terminal (xterm) | Understand workflow over `playdown/src/remote`, `mobile/src-tauri/src/*`, `playdown-remote/src/*` first, then build |
| 3 | Wire UI to data | Mock fixtures replaced by live state | |
| 4 | Background + notifications | In-app banner when foreground, push only when background; companion sends only needs-you / finished; idle when nothing to watch; Doze-friendly | Measure native service vs Dart isolate before choosing |
| 5 | Performance and size | Lazy views, only the visible chat rendered, split per ABI, size + RAM report | |
| 6 | iOS | Background limits (no sockets in background) → APNs via relay; decision needed | |
| 7 | Release | Same signing key as the Tauri app, migrate paired computers, store listing | |

## Phase 1 breakdown

**A. Foundation (1 agent)** — `flutter create` (android, ios), tokens from the mockup CSS
variables, theme, icons map, golden harness with a device frame identical to the mockup,
`tool/compare.py` (side-by-side + diff score against the reference), routes for every screen
(stubs), mock fixtures, `docs/OWNERSHIP.md`.

**B. Shared components (2 agents, in parallel)**
- Chat: markdown renderer (GFM tables, code, lists), message bubbles, tool rows, workflow row,
  composer (+ · Mode · Model · mic · send, voice state).
- Chrome: app bars, cards, chips, sheets, bottom nav, FAB, banner/toast, rings, settings rows,
  tablet rail, folder bar, mixed session/file tabs with ✕, code view.

**C. Screens (5 groups; each = builder → auditor)**
| Group | Screens |
|---|---|
| Phone A | P0, P1, P1b, P2, P3, P3b, P3c |
| Phone B | P4, P4a, P4b, P4c, P4d, P4e, P5, P5b |
| Phone C | P6, P7, P7b, P7c, P8, P9 |
| Tablet A | T0, T1, T2, T5, T6, T6b |
| Tablet B | T3, T3b, T3c, T3d, T3e, T4 |

Builders touch only their own screen folders and golden tests. Auditors compare every golden
against its reference, fix differences, and report what is left.

**D. Verify (1 agent)** — `flutter analyze` clean, `flutter test` green, debug APK installed on
the phone and tablet emulators and screenshotted, size report, iOS simulator build, `docs/STATUS.md`.

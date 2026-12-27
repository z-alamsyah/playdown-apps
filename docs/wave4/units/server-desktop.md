# Server track, desktop (waves 4 and 5): S-D6, S-D7, S-D10, S-D11, S-D12

Worktree `/tmp/pd-mob` (repo playdown, branch `feat/mobile-app-features`). Nothing committed or pushed.

## 0. Read this first: the worktree was lost and has been rebuilt

- At 06:40 WIB `/tmp/pd-mob` was gone: git listed it as "prunable", and the directory did not exist. All the
  wave 2 and wave 3 desktop work in it was uncommitted. `/tmp/pdr-mob` was also missing then; it exists
  again now, rebuilt by someone else.
- How I rebuilt it:
  - `git worktree add -f /private/tmp/pd-mob feat/mobile-app-features`.
  - Applied the dangling stash `f2eed0c`. That is the wave 2 agent's own `git stash` from 03:31, when it
    ran a clippy comparison.
  - Replayed every later file change from this workflow's agent transcripts, in time order, and only the
    changes whose tool result was a success:
    - the 3 untracked files the stash could not hold: `src/lib/claude-ui/rowinfo.ts`,
      `src/lib/stores/agentcmd.ts`, `tests/rowinfo.test.mjs`;
    - one wave 2 `terminal.rs` edit;
    - the wave 3 S-D8 / S-D9 edits to `terminal.rs`, `bridge.rs`, `BRIDGE_PROTOCOL.md` and `README.md`.
- Check: the rebuilt tree matches the wave 3 agent's last recorded state. `cargo test` gives 238 passed
  and 8 ignored, the same counts. `pnpm check` 0 errors, the node tests pass, and the only clippy
  warnings are the 2 that were already there.
- Not recoverable: anything that was never written through a tool call, for example a manual edit. None
  is known.
- Snapshots: each is a dangling commit in the playdown repo, with no ref; open one with
  `git show <id>`.
  - rebuilt wave 2 + 3 state: `fc510bf8b93a4fdcb453fb4b644638d9498ac22b`
  - final, with this unit: `ab3004c48bdc4893fc16f3dfb7a84711f03a799b`
  - To restore, check out that commit's tree into the worktree.
- `node_modules` was reinstalled (`pnpm install --frozen-lockfile`) and `src-tauri/target` was rebuilt.
  Free disk space is low (35 GB, 94% used), and some process is clearing `target/` folders under
  `/tmp/pd-*`.

## 1. Files (this unit)

| File | Change |
|---|---|
| `src-tauri/src/git.rs` | `git_status(root)`, plus `parse_status`, `status_mark`, `status_branch` and 3 tests. The file was rustfmt'd: it was formatted at HEAD, so only the new code moved. |
| `src-tauri/src/rpc.rs` | Allowlist: `git_status`, `stat`, `limits` are Read; `agent_login` is Write. `looked_at` covers `stat` (`path`) and `git_status` (`root`). Adds `stat()`, `Watches<W>` (the per-device watch rules), `watch_key`, `WATCH_PER_DEVICE` = 8 and `WATCH_DEVICES` = 16. `start_watch` puts `root` on `fs_change`. 5 tests. |
| `src-tauri/src/bridge.rs` | The `fs_watch` / `fs_unwatch` handler now uses `rpc::Watches` (`keep`, `path`, reply `{watching}`). Adds the `agent_login` handler, which emits `bridge://open` with `login`. `client_gone` drops all of a device's watches. |
| `src-tauri/src/limits.rs` (new) | The `limits` rpc: status line (pd-meter) + quota-axi + Codex login file; `login_command()`. 6 tests. |
| `src-tauri/src/meter_bridge.rs` | `freshest_plan()`: the newest status-line report of any terminal that holds a limit. |
| `src-tauri/src/lib.rs` | `mod limits;` |
| `src/lib/claude-ui/usage.ts` (new) | `readModelUsage(modelUsage, model)` and `sameModel()`. |
| `src/lib/claude-ui/model.svelte.ts` | `contextWindow`, `contextFor`, `tokensIn`, `tokensOut`, set from each `result` line's `modelUsage`. |
| `src/lib/claude-ui/session.svelte.ts` | `readonly openedAt = Date.now()` |
| `src/lib/claude-ui/remote.ts` | `simpleMeta` adds `t0`, `ctx`, `in`, `out`. |
| `src/lib/stores/terminal.svelte.ts` | The `bridge://open` listener runs `login` (from `agent_login`) as a local terminal. |
| `tests/usage.test.mjs` (new) | `modelUsage` reading. |
| `BRIDGE_PROTOCOL.md` | All of the wire formats below. |

- S-D6 `list_dir` was already there from wave 2 (S-D6a); it is unchanged.
- `src/remote/core.ts` `REMOTE` is not extended: the Tauri tablet never invokes these names.

## 2. Wire formats (exact)

All the new rpcs go companion → Playdown as
`{"op":"rpc","rid":..,"cid":..,"cmd":"<name>","args":{..},"ro":bool}`.

The answer is `{"ev":"rpc_result","rid","cid","ok":true,"result":..}`, or
`{"ev":"rpc_result","rid","cid","ok":false,"error":".."}` on failure.

A view-only call (`ro`, or the connection's `view_only`) is held to the open folders. Outside them the
answer is `error:"outside the folders open in Playdown"`.

### S-D6 `git_status` (read)
`args: {root}`, a full path.

Result:
```json
{ "branch": "work", "files": [ {"path": "/abs/root/src/a.ts", "mark": "M"},
                               {"path": "/abs/root/b.ts", "mark": "A", "from": "/abs/root/old-b.ts"} ],
  "upstream": "origin/work", "ahead": 2, "behind": 1, "detached": true, "truncated": true }
```

- **Not a git work tree:** the result is `null`.
- **`mark`:**
  - `M`: changed, a conflict, or a type change.
  - `A`: added, or the new name of a rename or copy. `from` is the old name, given only when it is under
    `root`.
  - `D`: deleted.
  - `U`: untracked. Every file of a new folder is listed one by one.
  - Ignored files are left out.
- **`path`:** the root as asked + `/` + the file's place under the root. Only files under `root` are
  listed, also when `root` is inside a bigger repository.
- **`branch`:**
  - the branch name, also before the first commit;
  - for a detached HEAD, the short commit id plus `detached:true`;
  - `null` when neither can be read.
- **Optional fields:** `upstream`, `ahead` and `behind` are each left out when absent or 0. At most 5000
  files, then `truncated:true`.
- **Command:** `git --no-optional-locks status --porcelain=v1 -z --branch --untracked-files=all -- .`,
  10 s timeout. It never takes `index.lock`.
- **Errors:** `the folder must be a full path`, `no such folder`, `git was not found on this computer`,
  or git's own message.

### S-D6 `stat` (read)
`args: {path}`, a full path.

Result: `{"size":20,"mtime":1798156000000,"dir":false,"text":true}`
- `size`: bytes, 0 for a folder.
- `mtime`: ms since the epoch.
- `dir`: whether it is a folder. A link counts as what it leads to.
- `text`: the desktop's own `is_text_file` check: at most 2 MB, and the first 8 KB are UTF-8 with no NUL
  byte.

Errors: `the path must be a full path`, `no such file or folder`.

### S-D7 `fs_watch` / `fs_unwatch` (read)

- **`fs_watch {path, keep?}`**
  - Without `keep`: the original rule. One folder per device, and a new one replaces it.
  - With `keep:true`: adds the folder to the device's set. The cap is 8 per device; beyond that the
    error is `too many watched folders`. Re-watching a folder the device already has restarts that
    watcher and is never refused.
- **`fs_unwatch {path?}`**
  - With `path`: stops only that folder.
  - Without: stops all of the device's folders.
- **Folder key:** the path as asked, without a trailing `/`.
- **Answer to both:** `{"watching":["/abs/a","/abs/b"]}`, oldest first.
- **Old desktop, and how to detect it:** an old desktop answers `null` and ignores `keep` and `path`.
  An app that gets `null` must stay with one folder.
- **Event:** `{"ev":"fs_change","cid":7,"root":"/abs/a","paths":["/abs/a/x.ts"]}`
  - `root` is new and additive. The companion routes by `cid`, unchanged.
  - Folders nested in each other each report the change.
- **Caps and cleanup:** at most 16 devices per companion connection. `client_gone` drops all of a
  device's watches.
- **Errors:** `missing argument: path`, `the folder must be a full path` (new; the old code would have
  watched relative to the app's working folder), `too many watched folders`, `no device`, `outside the
  folders open in Playdown`, and notify's own error for a missing folder.

### S-D10 chat `meta` (in every `ui` event; each field is absent from an older desktop)

- **`t0`:** ms since the epoch when Playdown opened the chat.
  - A resumed chat counts from its opening.
  - The clock starts again when Playdown restarts.
  - "Running" = now − `t0`, on the computer's clock.
- **`ctx`:** the context window of the chat's current model, in tokens.
  - Source: Claude Code's `result.modelUsage[<model>].contextWindow`, documented in the Agent SDK
    `ModelUsage` type.
  - Present after the first finished turn of the Claude process.
  - Left out after a model switch until that model's first finished turn.
  - Matched by model id, ignoring a `[1m]` suffix, or by `canonicalModel`. With a single model entry,
    that entry is used. With several entries and none matching, `ctx` is not sent (no guessing).
  - Context % = `tok / ctx`.
- **`in` / `out`:** tokens across all models, subagents included.
  - `in` = input + cache read + cache creation; `out` = output.
  - These are running totals of the Claude process as its latest result states them. Per the Agent SDK
    cost-tracking docs, `modelUsage` is cumulative, read the latest; a resumed session includes the
    restored totals.
  - Sent once a turn has ended.

### S-D11 `limits` (read, no args)

```json
{ "claude": { "five_hour": {"used_percentage": 72.0, "resets_at": 1800000000},
              "seven_day": {"used_percentage": 41.0, "resets_at": null},
              "src": "status_line", "at": 1799999000 },
  "codex":  { "five_hour": null, "seven_day": null, "src": null,
              "logged_in": false, "installed": true, "metered": false } }
```

- **Windows:** the same shape as `agent_meters` `five_hour` / `seven_day`, or `null`.
- **`claude`:**
  - `src` is `"status_line"` or `"quota"`. When both sources have numbers, the newer `at` wins.
  - With `src:"status_line"`, `at` is when the report was written. With `src:"quota"`, `at` is when it
    was read, and `plan` is sent when quota-axi gives it.
  - `{"five_hour":null,"seven_day":null,"src":null}`: Claude Code is installed, but neither source has
    numbers.
  - `claude:null`: nothing is known.
- **`codex`:**
  - Present only when the `codex` CLI is installed, a login file exists, or quota-axi read Codex.
  - `logged_in` is `true`, `false` or `null`. When quota-axi read Codex, its answer counts:
    `auth_required`, `not_set_up` or an unusable login give `false`. Otherwise it is whether
    `$CODEX_HOME/auth.json` (default `~/.codex/auth.json`) exists. That file is not checked with
    OpenAI.
  - `installed`: the `codex` command is found.
  - `metered`: Codex is connected in Settings ▸ Meters, so its windows can be filled.
- **Sources and caching:**
  - Providers come from the desktop settings store (`<app data>/settings.json` `meterProviders`, or the
    older `codexMeter`), never from the device.
  - quota-axi results are reused for 60 s, and only each provider's default account is read.
  - A call waits at most 8 s. A longer read is answered without quota-axi data, and its result is cached
    for the next call.
- **Older desktop:** `not available remotely: limits`. Fall back to `agent_meters`.

### S-D12 `agent_login` (write)
`args: {provider: "claude"|"codex", ws?}`

- Opens a terminal in window `ws` (default `main`) that runs a command from a fixed table:
  `claude auth login` or `codex login`.
- Result: `{"cmd":"codex login","ws":"main"}`. The next `sessions` event shows the new terminal.
- Errors: `this device is view-only`, `missing argument: provider`, `unknown provider: <x>`,
  `Codex is not installed on this computer` (or `Claude Code is not installed on this computer`).
- Older desktop: `not available remotely: agent_login`.

## 3. Tests and results (`/tmp/pd-mob`)

| Check | Result |
|---|---|
| `cd src-tauri && cargo test` | 251 passed, 0 failed, 8 ignored. That is 13 new tests on top of the 238 rebuilt ones. |
| `cargo clippy --all-targets` | 2 warnings, both already there before this unit (`bridge.rs:454` `.last()`, `:812` `loop`). |
| `node tests/*.test.mjs` | all 5 OK (new: `usage.test.mjs`) |
| `pnpm check` | 0 errors, 0 warnings (500 files) |

What the new tests cover:
- **`git_status`:**
  - `git_status_reads_a_real_repository`: a real `git init` repo, including a subfolder root and a
    non-repo folder, and confirms no `index.lock` is left.
  - The porcelain parse: renames, conflicts, `AM`, deletes, ignored files, files outside the root, the
    branch, upstream, ahead and behind, an unborn branch, a detached HEAD, and the 5000-file cut.
- **`stat`:** text, NUL byte, non-UTF-8, over 2 MB, a folder, a missing path, a relative path.
- **Allowlist:** the allowlist and view-only rules for the new commands.
- **Watches:** the replace and keep rules, the per-device and device caps, and the keys.
- **Real watcher:** an `fs_change` with `root` arrives from a real watcher.
- **`limits`:** source merging, providers taken from settings only, the newer source winning, Codex
  login logic, and the fixed login commands.
- **`modelUsage`:** model match, totals, junk and empty input, `sameModel`.

Not covered: no live run against a running Playdown. Neither the bridge socket handlers for `fs_watch`
and `agent_login` nor the `bridge://open` login were exercised live; they compile and hold the tested
`Watches` / `login_command` logic. quota-axi was not run.

## 4. Integration steps

- **Companion (`/tmp/pdr-mob`, S-C10):**
  - Add `"git_status"`, `"stat"`, `"limits"` to `RPC_READ` and `"agent_login"` to `RPC_WRITE`
    (`src/web.rs`).
  - Nothing else is needed: `fs_watch` `keep` / `path` pass through as args, and `fs_change` routing by
    `cid` ignores `root`.
  - Bump `proto` if the app should detect support that way. The app can also detect support per call
    (the `null` answer to `fs_watch`, `not available remotely` for the others).
- **Fake bridge (FB-8 / FB-9, `tests/fake_bridge.py`):**
  - `git_status`: a fixture with `M`, `U`, `A` and the branch.
  - `stat`.
  - `fs_watch` `keep` + `fs_unwatch {path}` answering `{watching}` and `fs_change.root`.
  - `meta.t0`, `meta.ctx`, `meta.in`, `meta.out` on c1.
  - `limits` (claude `status_line` + codex `logged_in:false` `installed:true`).
  - `agent_login` → logs `AGENT_LOGIN <provider>` and opens a terminal row.
- **Flutter app (wave 4 W4-A `FilesRepo`, wave 5 W5-A meters):**
  - Use `git_status.files[].mark` for the M/U marks and `branch` for the P7c header.
  - Call `stat` before opening an unlisted file; treat `text:false` as "not opened here".
  - Tablet folder tabs: `fs_watch {path, keep:true}` per tab, `fs_unwatch {path}` on tab close, and
    re-send every tab's watch on reconnect. A `null` answer means an older desktop: watch only the
    active tab.
  - Route `fs_change` by `root` when it is there.
  - P5b: Context % = `tok/ctx` (hide it when `ctx` is absent); "running" = now − `t0`.
  - Limits: `limits`, falling back to `agent_meters`. The Codex row comes from `codex`.
  - "Log in" → `agent_login {provider}` when full access and `installed` is true; otherwise keep the
    "log in on the computer" text.
- **No new packages and no platform or Kotlin changes.** This unit touches desktop files only.

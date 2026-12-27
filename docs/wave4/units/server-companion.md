# Server track, companion and fake bridge (waves 4 and 5): S-C10, FB-8, FB-9

Worktree `/tmp/pdr-mob` (repo playdown-remote, branch `feat/mobile-app-features`). Nothing is committed or pushed. The branch and index are unchanged.

## 0. Read first: `/tmp/pdr-mob` was deleted and has been rebuilt

- **What happened.** Another Claude session (a disk cleanup, session `229df043…`) ran `rm -rf` on `/private/tmp/pd-mob`, `/private/tmp/pdr-mob`, `/private/tmp/pd-sync`, `/private/tmp/pdr-sync` and others at 06:19 WIB. Its check for "in use" missed the running fakes, because they were started with relative paths. All of the companion work from waves 1 to 3 was uncommitted.
- **Step 1, the rebuild.**
  - Ran `git worktree add -f /private/tmp/pdr-mob feat/mobile-app-features`.
  - Applied the dangling stash `62a9ec1`. That is the wave 2 agent's own `git stash` from 03:22.
  - Replayed, in time order, every later edit to a `/tmp/pdr-mob` file found in this workflow's agent transcripts. Those edits were python and sed scripts from the wave 2 companion, the wave 2 verifier and the wave 3 companion. A mutation test that put the file back was skipped.
- **Step 2, the checks.**
  - At the wave 2 companion's last recorded point, every file's diffstat matches exactly: README 109, bridge.rs 50, control.rs 76, devices.rs 61, main.rs 47, web.rs 391, README-fake-bridge 198, fake_bridge.py 453, fake_up.sh 16, ws_check.py 293.
  - At the wave 3 companion's last recorded `git diff --stat` (05:52), the whole tree matches: 11 files, +3269 / −130, each file the same.
  - `cargo test`: 148 passed, the wave 3 count.
- **Step 3, a file that could not be recovered.**
  - `tests/pair_auto.sh` was untracked. Its first version is in no transcript or git object.
  - It was rewritten (116 lines) to `README-fake-bridge.md` and the wave 1 edit fragments. Its output is identical, line for line, to the wave 3 integrator's logs (`code:`, `link:`, `addrs:`, `name:`, `pid:`, `device:`, `via:`, `confirm:`, `end:`, `deviceId:`, `access:`).
  - It was checked live with a real `/pair` request: `end: approved`, `access: full`, exit 0.
- **Snapshot (protection against another cleanup).**
  - The full tree, including `pair_auto.sh` and this unit's work, is in the dangling commit `591c02dcc74304653c377de31fb2dcbd1b262d7c` in the playdown-remote repo. No ref points to it.
  - To restore it: `git -C /Volumes/Projects/PLAYDOWN/playdown-remote worktree add -f /private/tmp/pdr-mob feat/mobile-app-features && cd /private/tmp/pdr-mob && git checkout 591c02dc -- . && git reset -q`.
- **For the wave 3 integrator.**
  - Its two running fakes (`/tmp/pdr-fake.w3i-A` on port 7499, `w3i-B` on port 7500) still run the deleted binary and script from memory. They keep working until they stop.
  - Restarting them from `/tmp/pdr-mob` now gives the rebuilt tree, plus the additions below.
  - I did not touch those processes.

## 1. Files

| File | Change |
|---|---|
| `src/web.rs` | S-C10. `RPC_READ` gains `git_status`, `stat` and `limits`. `RPC_WRITE` gains `agent_login`. The test `only_listed_commands_pass_and_writing_needs_a_device_that_may` covers the classes, the view-only refusal of `agent_login`, and that `quota_read`, `quota_auth`, `open_in_browser`, `is_text_file` and `path_info` stay refused. |
| `README.md` | The "Files and meters" bullet names the new reads and the write, and the fallback texts. |
| `tests/fake_bridge.py` | FB-8 and FB-9. The rpc section is rewritten to match the desktop's formats and texts. It adds the fixture git project, S-D7 watches, the meters, `limits`, `agent_login`, `meta.ctx/t0/in/out`, the new commands and the env switches. |
| `tests/ws_check.py` | Adds the `--files` (wave 4) and `--meters` (wave 5) sections. The wave 2 `list_dir` assertion now expects the desktop's text, `the folder must be a full path`. |
| `tests/README-fake-bridge.md` | Adds "Files and meters (waves 4 and 5)", "Waves 4 and 5 checks" and the new `cmd` lines. Corrects the `list_dir` errors. |
| `tests/pair_auto.sh` | Rewritten (see §0). |

## 2. S-C10 (companion)

```rust
RPC_READ  += "git_status", "stat", "limits"     // fs_watch, fs_unwatch, list_dir were already there
RPC_WRITE += "agent_login"
```

- **Classes.** These match the desktop allowlist in `/tmp/pd-mob/src-tauri/src/rpc.rs`, where `git_status`, `stat` and `limits` are Read and `agent_login` is Write.
- **Pass-through.** `fs_watch` `keep` and `fs_unwatch` `path` go through as args. `fs_change` is still routed by `cid`, and the new `root` field passes through as it is (checked live).
- **No `proto` bump** (it stays 6). An app detects support per call:
  - an older companion answers `not available remotely`;
  - an older Playdown answers `not available remotely: <cmd>`;
  - an older Playdown answers `fs_watch` with `null`.

## 3. FB-8: files (exact desktop texts and formats)

**Fixture.** The first start in a fake folder makes `proj` (window `main`, branch `main`) a git project:
- `src/list.ts`, with symbols listChats 4, canRead 22, exportCompany 41, filterPrivate 58 and searchMessages 77;
- `src/api.ts` and `src/export.ts`;
- `src/components/` (6 files) and `src/__tests__/` (3 files);
- `package.json`, `tsconfig.json`, and `bad.json` (invalid at line 3);
- `docs/guide.md`, `assets/logo.png` and `assets/blob.bin` (binary);
- `data/big.log` (3 MB);
- `node_modules/` and `dist/`, which the tree and search skip.

After the commit:
- `src/list.ts` and `src/api.ts` are changed (`M`);
- `src/search.ts` is staged (`A`);
- `src/privacy.ts` is new (`U`).

git runs with `GIT_CONFIG_GLOBAL=/dev/null` and `GIT_CONFIG_NOSYSTEM=1`, so the user's git config is never read or written.

**Commands:**

- **`list_dir_tree`**
  - Uses the full skip list: `node_modules .git target dist build .svelte-kit .next .cache`.
  - Above 60 000 entries (`FAKE_TREE_MOST`), it keeps the deepest levels that fit, folders at the cut get `children: []`, and the answer has `truncated: true`.
  - Files have no `children` key.
  - Error: `Not a directory: <path>`.
- **`list_dir`** errors: `the folder must be a full path`, `no such folder`, `not a folder`. At most 5000 entries.
- **`read_file` and `fs_read_stamped`** errors: `No such file or directory (os error 2)` and `stream did not contain valid UTF-8`.
- **`fs_write_stamped`** returns `{stamp}` or `{conflict}`. `expect:null` forces the save.
- **`create_file`** makes missing parent folders. Error: `A file with that name already exists`.
- **`create_dir`** error: `A folder with that name already exists`.
- **`rename_path`** error: `A file or folder with that name already exists`.
- **`delete_path`** moves the item to `<fake dir>/.trash` and logs `TRASH`.
- **`import_file`** adds ` (n)` to a taken name. Errors: `not a file name: "../x.png"` (rules: at most 255 bytes, no `/`, `\` or control characters) and `Not a directory: <dir>`.
- **`read_image_data_url`** returns a data URL with a MIME type from the file extension. Error: `Image too large to preview (>25 MB)`.
- **`search_in_files`**
  - Results are `{path, line (0-based), text (at most 200 characters)}`.
  - At most 500 results; files over 1.5 MB and binary files are skipped; same skip list as the tree.
  - An empty query returns `[]`.
- **`git_head_content`**
  - Error for a file outside the root: `File is outside the workspace`.
  - For a file that is not in HEAD, git's own message, for example `fatal: path 'src/privacy.ts' exists on disk, but not in 'HEAD'`.
- **S-D6 `git_status {root}`**
  - Result: `{branch, files:[{path, mark M|A|D|U, from?}], upstream?, ahead?, behind?, truncated?, detached?}`, or `null` outside a git work tree.
  - It runs the real `git status --porcelain=v1 -z --branch --untracked-files=all`.
  - Errors: `the folder must be a full path`, `no such folder`.
- **S-D6 `stat {path}`**
  - Result: `{size, mtime (ms), dir, text}`.
  - `text` follows the desktop's `is_text_file`: at most 2 MB, and the first 8 KB are UTF-8 with no NUL byte. So `big.log` is not text.
  - Errors: `the path must be a full path`, `no such file or folder`.
- **S-D7 `fs_watch {path, keep?}` and `fs_unwatch {path?}`**
  - Both answer `{"watching":[...]}`, oldest first.
  - Without `keep`, the new folder replaces the device's folders. This is FB-8's "one watch per cid".
  - With `keep:true`, the folder is added, up to 8 per device; beyond that the error is `too many watched folders`. Watching the same folder again restarts its watcher and is never refused.
  - The folder key is the path without a trailing `/`.
  - Events look like `{"ev":"fs_change","cid","root","paths"}` and arrive in about 0.2–0.5 s. `node_modules` and `target` are left out, and inside `.git` only `HEAD`, `refs/` and `index` count.
  - A device leaving (`client_gone`) stops all of its watches. At most 16 devices.
  - Errors: `missing argument: path`, `the folder must be a full path`, `No path was found.`, `no device`.
- **View-only devices**
  - Every write is refused with `this device is view-only`.
  - Reads, including `git_status`, `stat` and `fs_watch`, work only inside the open folders. Outside them: `outside the folders open in Playdown`.
- **Commands not on the allowlist:** `not available remotely: <cmd>`.
- **New command:** `edit <path> <text>` (path relative to the fake dir) adds a line to the file and logs `EDIT … stamp …`. The app's next stamped save is then a conflict.
- **Fallback switch:** `FAKE_BEFORE_W4=1` acts like an older Playdown.
  - `git_status` and `stat` answer `not available remotely: <cmd>`.
  - `fs_watch` keeps one folder per device, ignores `keep` and `path`, answers `null`, and sends no `root`.
  - `FAKE_NO_EXTRAS=1` and `FAKE_OLD_DESKTOP=1` imply it.

## 4. FB-9: meters

- **`sys_sample`**
  - Result: `{cpu_busy, cores:10, mem_total:32 GiB, mem_used, pressure}`.
  - A device's first reading has `cpu_busy:null`. The desktop keeps one previous reading for the whole app; the fake keeps one per device, so every device sees its own warm-up.
  - After that, the CPU drifts between 0.33 and 0.41 (around the design's 37 %), and memory stays at 21.0 GiB to one decimal.
  - Commands: `meter <cpu%> <mem GiB>` (for example `meter 70 25`), `meter auto`, `pressure normal|warn|critical|null`. `FAKE_PRESSURE=null` starts with null.
- **`top_processes {by: cpu|mem, limit}`**
  - `limit` is 1 to 50 (default 10).
  - Result: `{supported, rows:[{pid, started, name, app, cpu, mem, own}]}`, from 15 processes. A device's first reading has `cpu:null`, and the order follows the desktop's sort.
  - `FAKE_PROCS=unsupported` or the command `procs unsupported` gives `{supported:false, rows:[]}`, and `kill_process` then answers `macOS only for now`.
- **`kill_process`**
  - Errors: `that process cannot be ended from here` (for Playdown and pid ≤ 1), `the process has already ended` (a different `started`), `the process has already ended, or is not yours`.
  - A successful kill logs `KILL {...}` and the row disappears.
  - `stuck-worker` ignores a plain stop and logs `KILL ignored`; only `force:true` ends it. Use it for the Force step.
- **`agent_providers`** returns Claude Code: installed, logged in, `connected:true`, `login_cmd:"claude auth login"`. The call takes 0.8 s.
- **`agent_meters {ids}`**
  - Returns rows only for agent terminals: `t4`, and any terminal opened with `open {agent:true}`.
  - Row: `{id, session_id, model, context_size:200000, context_used:136000, five_hour, seven_day, cost_usd:0.42, updated_at}`.
  - Each window is `{used_percentage, resets_at}`: 72 % resetting in 2h 10m, and 41 % weekly.
  - Commands: `limits <5h%> <7d%>`, `limits on|off`.
- **S-D11 `limits`**, in the desktop's exact shape:

  ```json
  { "claude": {"five_hour": {...}, "seven_day": {...}, "src": "status_line", "at": 0},
    "codex":  {"five_hour": null, "seven_day": null, "src": null, "logged_in": false, "installed": true, "metered": false} }
  ```

  - `limits off` gives claude `{five_hour:null, seven_day:null, src:null}`.
  - `codex on` gives a logged-in, metered Codex with windows and `src:"quota"`.
- **S-D12 `agent_login {provider: claude|codex, ws?}`** (a write)
  - Result: `{cmd, ws}`.
  - Opens a terminal titled `claude auth login` or `codex login` in that window, and logs `AGENT_LOGIN`.
  - Errors: `unknown provider: <x>`, `missing argument: provider`.
  - After a `codex` login, `limits` shows Codex as logged in.
- **S-D10 chat `meta`:** `ctx` 200000, `t0` (62 minutes before the fake started, the design's "1h 2m"), and the totals `in` 1 254 300 and `out` 98 120. `tok` stays 41 200.
- **Fallback switch:** `FAKE_BEFORE_W5=1` gives no `limits`, no `agent_login`, and no `meta.ctx/t0/in/out`. `FAKE_NO_EXTRAS=1` and `FAKE_OLD_DESKTOP=1` imply it.

## 5. Tests and results

| Check | Result |
|---|---|
| `cargo test` | 149 passed, 0 failed |
| `cargo clippy --all-targets` | 0 warnings |
| `python3 -m py_compile` (fake, ws_check); `sh -n` (pair_auto, fake_up) | OK |
| End-to-end, real companion + fake, temp folder `/tmp/pdr-w45e2e.*`, port 7631: `ws_check.py --pair --sessions --chat --terminal --files --meters` | **ALL PASS** (61 PASS lines; the wave 1–3 checks still pass) |
| Fallback modes, fake alone: `FAKE_BEFORE_W4`, `FAKE_BEFORE_W5`, `FAKE_OLD_DESKTOP` | the expected `not available remotely: <cmd>` for each |
| `pair_auto.sh` live with a real `/pair` | approved, `access: full`, exit 0 |

- **Stopped afterwards:** every process I started. My temp folders were removed. Still running and not mine: the wave 3 integrator's fakes on ports 7499 and 7500, and the user's own `~/.local/bin/playdown-remote` (not touched).
- **No Flutter tests:** this unit wrote no Flutter code, so there is no `test_wip/` folder.

## 6. Commands for the wave 4 and wave 5 live checks

```sh
cd /tmp/pdr-mob && cargo build
# Two computers. Stop the wave 3 fakes on 7499/7500 first (their stop lines), or pick other ports.
NAME="Office Mac" tests/fake_up.sh /tmp/pdr-fake.w4A 7499
NAME="Studio"     tests/fake_up.sh /tmp/pdr-fake.w4B 7500
# Pairing from the emulator (10.0.2.2:<port>): run this, then open the printed link / type the code in the app
tests/pair_auto.sh /tmp/pdr-fake.w4A full      # or: view
D=/tmp/pdr-fake.w4A
# Scripted proof that the fake + companion side is right (fresh folder; --files changes proj):
python3 tests/ws_check.py "$(cat $D/port)" "$(cat $D/token)" "$D" --files --meters
```

The app reads `proj` as `~/proj`, because `fake_up.sh` sets `HOME` to the folder.

**Wave 4 (FILE-1…6).**
- **FILE-1:** P7c on `~/proj/src`: M on `list.ts` and `api.ts`, U on `search.ts` (git says `A`; the design draws only M and U, so a staged new file shows U, W4-DEV-6) and on `privacy.ts`; no `.git`, `node_modules` or `dist` rows (W4-DEV-9); branch `main`, "6 items" / "3 items".
- **Refresh:** `touch $D/proj/src/new.ts` should refresh the list within 1 s. `fake.log` shows `WATCH`; with tabs it shows `WATCH … keep`.
- **View-only:** pair with `view`, then open `~/code/notes` → `outside the folders open in Playdown`.
- **FILE-2:**
  - New file `a/b.ts` makes its parents.
  - Rename, Move to `docs`.
  - Delete → the file goes to `$D/.trash`, and `fake.log` shows `TRASH`.
  - Upload twice → `name (1).ext`, and `fake.log` shows `UPLOAD`.
- **FILE-3:**
  - Open `src/list.ts`, edit and Save → `SAVE` in `fake.log`.
  - Conflict: `echo 'edit proj/src/list.ts // from the host' > $D/cmd`, then Save on the phone → `CONFLICT` in `fake.log` and the conflict dialog.
  - Changes uses `git_head_content`.
  - `bad.json` → Invalid JSON (line 3).
  - `assets/logo.png` opens in the viewer.
  - `stat` gives `text:false` for `assets/blob.bin` and `data/big.log` (not opened as text).
- **FILE-4:** search "listChats" → hits in `src/list.ts` and `src/export.ts`, none in `node_modules` or `dist`. Quick open "lis" finds `list.ts`.
- **FILE-5:** the `list.ts` outline: listChats 4, canRead 22, exportCompany 41, filterPrivate 58, searchMessages 77.
- **FILE-6:** `ui_send` as before (`UI ui_send` in `fake.log`). `echo 'busy on' > $D/cmd` keeps the notes.
- **Older desktop:** start a third fake with `FAKE_BEFORE_W4=1 NAME="Old Mac" tests/fake_up.sh /tmp/pdr-fake.w4C 7501`. Expect no marks, no `stat`, and only one watched folder (the `null` answer).

**Wave 5 (MET-1…3).**
- **MET-1:**
  - P7b shows about 37 % and 21.0 / 32 GiB. The first reading per device is null, then the value drifts.
  - `echo 'meter 70 25' > $D/cmd` changes the ring colour; `meter auto` goes back.
  - `echo 'pressure null' > $D/cmd`.
  - Top processes are sorted by CPU or memory.
  - Long-press `node` → Stop → `KILL {'pid': 4242, …}` in `fake.log`.
  - Long-press `stuck-worker` → Stop is ignored, Force ends it.
  - `echo 'procs unsupported' > $D/cmd` → "macOS only for now".
  - View-only: no long-press. The companion refuses `kill_process` anyway.
  - Polling stops when the screen is left: no more `RPC sys_sample` lines in `fake.log`.
- **MET-2:**
  - P5b for c1 shows 41.2k tokens and $0.37.
  - Context % = 41200/200000 = 20.6 %.
  - Running time ≈ 1h 2m from `meta.t0`.
  - `in` and `out` are present.
- **MET-3:**
  - The limits show 72 % (yellow) resetting in 2h 10m, and 41 % weekly.
  - `echo 'limits 90 50' > $D/cmd` turns them red.
  - `limits off` hides them.
  - Codex reads "not logged in" (`logged_in:false`, `installed:true`).
  - "Log in" → `agent_login {provider:"codex"}` → `AGENT_LOGIN codex main tN` in `fake.log`, a terminal titled `codex login`, and then `limits` shows Codex logged in. `echo 'codex on' > $D/cmd` does the same without the app.
- **Older desktop:** `FAKE_BEFORE_W5=1` → no `limits` (fall back to `agent_meters`), no `agent_login` (show "log in on the computer"), and no Context %.

## 7. Integration steps

- **Flutter app:** no file to switch. This unit changes only the server side, `/tmp/pdr-mob`.
- **Companion binary for live checks:** `cargo build` in `/tmp/pdr-mob`; `fake_up.sh` uses `target/debug/playdown-remote`.
- **Restart the fakes:** restart any running fakes from `/tmp/pdr-mob`. The wave 3 ones still run the deleted binary, which lacks S-C10, so `git_status`, `stat`, `limits` and `agent_login` would be refused there with `not available remotely`.
- **No other requirements:** no new packages, no Kotlin or Swift changes, no routes.
- **A gap from FEATURE_MAP to note:**
  - FB-8 says "one watch per cid (replace)". The desktop built S-D7 this wave (`keep`, `{watching}`, `root`), and the fake follows the desktop.
  - A plain `fs_watch` still replaces, as FB-8 says.
  - The old behaviour is `FAKE_BEFORE_W4=1`.
- **For STATUS.md (verify agent):** the companion track rebuilt `/tmp/pdr-mob` after the cleanup deleted it (§0). The snapshot commit is `591c02dc`.

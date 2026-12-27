# W4-B: File browser (FILE-1, FILE-2)

Status: complete. 76/76 tests pass (`flutter test --no-pub test_wip/W4-B`). `flutter analyze --no-pub lib/features/files/ui/ test_wip/W4-B/` reports no issues. No existing file was edited. No new packages are needed. No platform or Kotlin/Swift changes are needed.

Delivered:
- P7c live. The phone file browser has the breadcrumb, meta lines, M/U marks and branch header. Long-pressing a row opens a sheet: Rename, Move, Copy path, Select, Delete. The FAB menu has Upload from phone, New folder and New file. It also has upload with the 10 MB guard, a move folder picker, delete confirm (to Trash), multi-select (Copy paths / Move / Delete), pull-to-refresh, live refresh on `fs_change`, offline and view-only states, and empty, error and loading states.
- Tablet Files panel (live). A lazy tree. Long press opens the context menu. Creating and renaming use an inline name row (`.tree .inp`). It also has multi-select, a flash pill, header actions (new file, new folder, search) and an active-file highlight.
- Golden fidelity. `P7cLiveScreen` matches the existing `test/goldens/P7c.png` pixel for pixel. This holds with the test fixture and with `filesDesignOverrides()`. The golden file is untouched.

## Files (all new)

### `lib/features/files/ui/` (10 files)

| File | What |
|---|---|
| `files_port.dart` | The contract every backend implements. It defines `BrowserEntry{name,path,isDir,size,modified,items}`, `BrowserListing(entries,{truncated})`, `GitSnapshot{branch, marks: Map<absPath,GitMark>}`, `BrowserError(code,text)` (codes `offline` / `readonly` / `unsupported` / `failed`), `FilesWatch{changes, close()}` and `abstract class FilesPort`. |
| `files_format.dart` | Path helpers that handle `/` and `\`: `sepOf`, `trimSep`, `parentDir`, `baseName`, `joinPath`, `samePath`, `isUnder`, `relativeTo`, `relParts`, `topLevel` (deduped). It also has `nameProblem` and `sortEntries` (folders first, then name ignoring case). Meta text: `formatSize`, `formatWhen`, `formatItems`, `entryMeta`, `markOf`. |
| `link_files_port.dart` | `LinkFilesPort`: a `FilesPort` straight over `PdLink` through `BrowserLink` / `PdBrowserLink`. It parses `list_dir` (falling back to `list_dir_tree`) and `git_status` (falling back to no marks). It ref-counts `fs_watch` per path and re-sends watches after a reconnect. It also has `filesErrorOf` and `isUnsupported`. |
| `repo_files_port.dart` | `RepoFilesPort`: an adapter over W4-A's `FilesRepo` (`lib/features/files/data/files_repo.dart`), imported `as data`. `browserErrorOfRepo` maps W4-A error kinds. This is the recommended default at integration. |
| `memory_files_port.dart` | `MemoryFilesPort` and `MemoryNode`: an in-memory, writable port with a call log and injectable errors. It also defines the design data: `designComputerId`, `designRoot`, `designNow`, `designFilesPort()` (from `Mock.treeT3` + `Mock.filesInChats`, branch `Mock.webApp.branch`) and `filesDesignOverrides({port})`. |
| `files_texts.dart` | `BrowserTexts`: every user-facing string. Design strings are verbatim; D-3 strings are ported from Tauri `fileActions.ts`. |
| `files_providers.dart` | Riverpod providers and `FilesOps` (see Public API). It also has `FilesRoutes` and `FilesNav`. |
| `files_widgets.dart` | `FilesFlash` / `FilesFlashView` (a 3.5 s pill), `showFilesNamePrompt`, `confirmFilesDelete`, `showFilesMovePicker` / `FilesMovePicker`, `PcSheetSurface`, `FilesFlows` (newEntry, create, rename, renameTo, move, delete, copyPaths, upload) and `filesEntrySheetRows`. |
| `p7c_live.dart` | `P7cLiveScreen({computerId, root, path = ''})`: the live P7c. |
| `files_panel_live.dart` | `LiveFilesPanel({computerId, root, header, activePath, onOpenFile, onSearch, onPathChanged})`: the live tablet Files panel. |

### `test_wip/W4-B/` (8 files)

`flutter_test_config.dart`, `support.dart`, `p7c_live_test.dart` (28), `link_files_port_test.dart` (14), `format_ops_test.dart` (13), `files_panel_live_test.dart` (13), `repo_files_port_test.dart` (5), `design_test.dart` (3).

## Public API / providers

All providers are in `files_providers.dart`.

**Keys**
- `FilesRoot(computer, root)` identifies a project.
- `FilesDir(computer, root, dir)` identifies a folder inside it.
- All paths are absolute, in the computer's own form.

**Providers**

| Provider | Type | Notes |
|---|---|---|
| `filesPortProvider` | `Provider.family<FilesPort, String computerId>` | Default: `LinkFilesPort(PdBrowserLink(ref.watch(linkProvider(cid))))`. Disposed on teardown. Override it to swap the backend. |
| `filesLinkStateProvider` | per computer | `{online, viewOnly}`. Follows `statusChanges`. |
| `filesTickProvider` | `NotifierProvider.autoDispose.family<…, FilesTick, FilesRoot>` | Holds `port.watch(root)`. Debounces `fs_change` by 150 ms, like Tauri `Workspace.svelte`. `touches(dir)` reports whether a tick hit a folder. |
| `filesGitProvider` | `autoDispose.family<…, GitView, FilesRoot>` | Branch and marks. `refresh()`. |
| `filesFolderProvider` | `autoDispose.family<…, BrowserFolder, FilesDir>` | `{entries, loading, error text, truncated}`. Refreshes on ticks that touch the folder and when the link comes back online. `refresh()`. |
| `filesOpsProvider` | `Provider.family<FilesOps, FilesRoot>`, **not autoDispose** | Kept alive on purpose: an async op must still refresh after its widget is gone. |
| `filesPickerProvider` | `Future<List<PickedFile>> Function()` | Default uses file_picker 13 `FilePicker.pickFiles()` (several files; size via `lengthSync()`/`length()`, bytes via `readAsBytes()`). |
| `filesClipboardProvider` | `Future<void> Function(String)` | Default `Clipboard.setData`. |
| `browserNowProvider` | `DateTime Function()` | For relative times. |
| `filesComputerNameProvider` | family | `savedComputerProvider` display name, for the app bar and breadcrumb. |
| `filesNavProvider` | `Provider<FilesNav>` | Where taps go (see below). |

**`FilesOps`**
- Methods: `create(dir, name, {folder})`, `rename(path, name)`, `canMoveInto(paths, dir)`, `move(paths, dir)`, `delete(paths)`, `upload(dir, files)`.
- Each returns an `OpResult{ok, flash, path?}` with the Tauri guards and texts.
- After each op, the touched folders and git status refresh.
- `uploadMax` = 10 MB.

**Routes and navigation**
- `FilesRoutes.browse(cid, root, {path})` → `/files/<cid>?root=<abs root>&path=<rel>`
- `FilesRoutes.edit(cid, root, rel)` → `/files/<cid>/edit?root=<abs root>&path=<rel>`
- `FilesNav({search})`:
  - `openFolder` pushes `browse`. Without a router it returns false and P7c changes folder in place.
  - `openFile` pushes `edit`.
  - `search` is `void Function(BuildContext, FilesDir)?`. When it is null, the search button does nothing.

**Stable widget keys (for tests)**
- P7c: `p7c-entry-<path>`, `p7c-fab`
- Name prompt: `files-name-field`
- Move picker: `move-<path>`, `files-move-here`
- Tablet panel: `files-inline-field`, `files-inline-new-<dir>`, `files-inline-rename-<path>`

## Contracts used (section 3 wire formats)

**Reads**
- `list_dir {path}` → `[{name,path,is_dir,size,mtime,items?}]`.
  - If the server answers unsupported, the port falls back to `list_dir_tree {path}` → `{nodes,truncated}` and remembers that choice for this link.
- `git_status {root}` → `{branch, files:[{path,mark}]}`.
  - Mark mapping: M/R/C/T → M; U/A/? → U; D is skipped. Folders carry no mark.
  - Unsupported or failed → no marks, and the branch comes from `status.workspaces[].branch` (S-D2).
- `is_dir {path}`.

**Writes** (refused locally when `viewOnly`)
- `create_file {path}`, `create_dir {path}`, `rename_path {from,to}`, `delete_path {path}` (to Trash).
- `import_file {dir,name,dataBase64}`, which returns the final path.

**Watching**
- `fs_watch {path}` and `fs_unwatch {path}`, then the event `{ev:"fs_change", cid, paths}`.
- One server watch per root, ref-counted on the phone.
- After the last holder closes, the port sends `fs_unwatch` and re-sends the watches that are still held. Before S-D7 a single unwatch drops the device's only watch, so the re-send is needed.
- On reconnect, every watch is re-sent and all folders refresh.
- A burst of 200 or more paths means "refresh everything".
- The S-D7 `keep` flag is not sent. The re-send covers both server versions.

**Errors shown verbatim**
- "view-only", "outside the folders open in Playdown", "not available remotely", "Playdown is not running", "not available on this connection".
- Local texts: offline "Not connected to the computer.", view-only "This device can only look at files on this computer."

**Tauri reference ported (D-3)**
- `src/lib/fileActions.ts`: topLevel, the move guards, `Move "x" to Trash?`, `<name> is over 10 MB: not uploaded.`, `Uploaded x` / `Uploaded N files`.
- `remote/core.ts`: re-watch on reconnect.
- `tablet/Workspace.svelte`: 150 ms refresh.

## D-3 decisions (undrawn parts)

- **Long-press sheet:** the design order is Rename, Move, Copy path, Delete. The added Select item comes before Delete. View-only shows only Copy path and Select.
- **P7c ⋮ menu:** Refresh, Select, Copy path.
- **Selection mode:** the app bar shows "N selected" with Copy paths / Move / Delete. Back exits selection.
- **Move:** a folder picker sheet (breadcrumb, folder rows, "Move here") replaces Tauri's typed path. "Move here" is disabled when the target is the items' current folder, or is a moved folder itself or below it (`canMoveInto`). `FilesOps.move` keeps the Tauri guards as a second check: "Use a folder inside the project." and "There is no folder X in this project."
- **Meta formats:**
  - Size: `N B` under 100, otherwise KB / MB / GB with 1 decimal.
  - Time: HH:mm today, weekday within 6 days, `Dec 19` this year, `Mar 2, 2025` otherwise.
  - Folders: `1 item` / `N items`.
- **Marks:** A (added) shows as U. D is not shown.
- **New file:** after it is created, the editor opens.
- **Sort:** the live port sorts like the desktop: folders first, then name ignoring case. Live P7c therefore lists `__tests__` before `components`. The memory/design port keeps the design order.

## Tests and results

`flutter test --no-pub test_wip/W4-B` → **76 tests, all passed**.

| File | Covers |
|---|---|
| `p7c_live_test.dart` (28) | Pixel-equal to `test/goldens/P7c.png`; breadcrumb navigation; the branch header and its absence; M/U marks; open folder and open file routes; the long-press sheet and each action; FAB menu (new file / new folder / upload); the 10 MB refusal; the move picker and its disabled states; delete confirm; multi-select Copy paths / Move / Delete; view-only (no FAB, reduced sheet); offline, error + Try again, empty, truncated; refresh after `fs_change`; leaving the screen closes the watch. |
| `link_files_port_test.dart` (14) | `list_dir` parsing and the `list_dir_tree` fallback (remembered); `git_status` mapping and fallback; branch from workspaces; writes refused when view-only; error mapping; watch ref-counting, unwatch + re-send, re-send on reconnect, per-watch filtering, the 200-path flood. |
| `format_ops_test.dart` (13) | Path helpers (POSIX + Windows), `nameProblem`, sizes and times, `FilesOps` guards and flash texts, upload refusal and counts. |
| `files_panel_live_test.dart` (13) | Lazy expand, active highlight, inline new file/folder (Enter / blur commit, Escape / empty cancel, name problem), inline rename + `onPathChanged`, context-menu actions, header actions hidden when view-only or offline, selection, search callback. |
| `repo_files_port_test.dart` (5) | `RepoFilesPort` against the real W4-A `FilesRepo` with a fake W4-A link: listing, git (deleted excluded, notRepo → empty), writes, error mapping, watch + reconnect. |
| `design_test.dart` (3) | `filesDesignOverrides()` renders P7c golden-equal, plus design meta texts. |

Goldens are read-only. `ReadOnlyGoldenComparator` writes `--update-goldens` output to `test_wip/W4-B/out/`, never to `test/goldens/`.

## Integration steps (exact)

1. **Phone route** (`lib/app/router.dart`, the `GoRoute(path: '/files/:fid')` builder, around line 330). Make it pick the live screen when `root` is present:
   ```dart
   builder: (_, s) {
     final root = s.uri.queryParameters['root'];
     final path = s.uri.queryParameters['path'] ?? '';
     return root != null
         ? P7cLiveScreen(computerId: s.pathParameters['fid']!, root: root, path: path)
         : P7cScreen(folderId: s.pathParameters['fid']!, path: path);
   },
   ```
   - The `edit` child route with `root` belongs to W4-C (`FilesRoutes.edit` sends `root` + `path` relative to root).
   - W4-D's `/files/:cid/search` route must come before this route.
2. **Phone → tablet redirect** (`phoneToTablet`, `case 'files':`, around line 222). When `root` is present, go to the live folder:
   ```dart
   case 'files':
     final root = uri.queryParameters['root'];
     if (seg.length > 1 && root != null) return Routes.tFolderOf(seg[1], root);
     return seg.length > 1 ? _tFolderOfMock(seg[1]) : Routes.tHome;
   ```
   - `tabletToPhone` `case 'folder'` (live branch, around line 243): when `mock == null`, return `FilesRoutes.browse(cid, root)` instead of `Routes.computer(cid)` if the tablet folder should map to the phone browser.
3. **Entry points to P7c.** Wherever a live project card or folder offers "Files" (P7 computer screen / project card, P4 folder row), push `FilesRoutes.browse(computerId, root)`.
4. **Tablet live Files panel** (`lib/screens/tablet_b/workspace.dart`, `_sidePanel`, around line 524). In the `widget.live` branch, return the live panel for `SidePanel.files` instead of `TabletPanelSoon`:
   ```dart
   if (widget.live && p == SidePanel.files) {
     return LiveFilesPanel(
       computerId: widget.computerId!,
       root: widget.root!,
       header: _folderName,
       activePath: /* absolute path of the active editor tab, or null */,
       onOpenFile: (path) => /* open a W4-C editor tab for absolute path */,
       onSearch: () => _act(() => _panel = SidePanel.search),
       onPathChanged: (from, to) => /* retarget (to != null) or close (to == null) open tabs at/under `from` */,
     );
   }
   ```
   Keep `TabletPanelSoon` for the other live panels until W4-D/W5 replace them.
5. **Search hook.** Override `filesNavProvider` in the root `ProviderScope` (`lib/main.dart` / app scope), as W4-D describes:
   ```dart
   filesNavProvider.overrideWithValue(FilesNav(
     search: (context, at) => GoRouter.of(context)
         .push(SearchRoutes.page(at.computer, at.root, mode: SearchMode.all)),
   )),
   ```
   Subclass `FilesNav` and override `openFile` only if W4-C's editor route differs from `FilesRoutes.edit`.
6. **Recommended backend.** Use W4-A's repo so there is one shared watcher and parser per computer:
   ```dart
   filesPortProvider.overrideWith((ref, cid) => RepoFilesPort(ref.watch(filesRepoProvider(cid)))),
   ```
   `filesRepoProvider` is in `lib/features/files/data/providers.dart`. Without this override, `LinkFilesPort` works directly on `PdLink`.
7. **Mock P7c (optional).** The mock `P7cScreen` can stay as it is. Alternatively its body can become `ProviderScope(overrides: filesDesignOverrides(), child: P7cLiveScreen(computerId: designComputerId, root: designRoot, path: path))`, which is proven golden-equal (`design_test.dart`). FEATURE_MAP lists `lib/screens/phone_c/p7c.dart` under W4-B, but it was not edited because of the parallel-mode rules.
8. **Analyzer.** Remove `- lib/features/files/**` from the `analyzer.exclude` block in `analysis_options.yaml`. W4-B's part is already clean.
9. **Tests.** Move `test_wip/W4-B/*_test.dart` and `support.dart` to `test/features/files/ui/`. Then:
   - Delete `test_wip/W4-B/flutter_test_config.dart`. The root `test/flutter_test_config.dart` loads the fonts.
   - In `support.dart`, change the frames import to `../../../support/frames.dart`.
   - Optionally replace `ReadOnlyGoldenComparator` with the project default, pointing `expectPhoneGolden` at `test/goldens/P7c.png`.
10. **Companion and server.**
    - The Companion allowlist (S-C10) must pass `list_dir`, `list_dir_tree`, `git_status`, `is_dir`, `create_file`, `create_dir`, `rename_path`, `delete_path`, `import_file`, `fs_watch` and `fs_unwatch`. The server-desktop report already adds `git_status` / `stat` to `RPC_READ`.
    - Older servers keep working: `list_dir_tree` covers listing, there are no marks without `git_status`, and the watch re-send covers watching.
11. **Platform and packages.**
    - No new packages: this unit uses `file_picker`, `path`, `go_router`, `flutter_riverpod` and the existing `PdLink`.
    - No Kotlin/Swift changes: file_picker uses SAF on Android, and the iOS photo-library key is already present.
12. **Name overlap with W4-A.** `files_format.dart` has helper names that also exist in W4-A's `lib/features/files/data/paths.dart`: `trimSep`, `joinPath`, `baseName`, `topLevel`, `relativeTo`, `formatSize`, `entryMeta`. Never import both unprefixed (`repo_files_port.dart` uses `as data`). Class names do not overlap: W4-B uses `BrowserTexts`, `BrowserError`, `BrowserEntry`, `BrowserListing`, `BrowserLink`, `BrowserFolder` and `browserNowProvider`.

## Not done / notes

- No live run against a real Playdown. Everything is covered by widget and unit tests with fakes, plus the real W4-A `FilesRepo`.
- Performance is out of scope. Folders load lazily, one `list_dir` per expanded folder.
- No commits or pushes.

# W4-A Files data: unit report

Wave 4, unit W4-A ("Files data", FEATURE_MAP section 5). Covers FILE-1, FILE-2 and FILE-3 (data) and FILE-6 (data).
Status: **done, nothing stubbed.** `flutter test test_wip/W4-A`: **77 tests pass**.
Lints: 0 issues. I checked this by running `dart analyze` with a temporary `analysis_options.yaml` (flutter_lints, without the WIP exclude) in each of my two folders, then deleted both files.
No existing file was edited. No package added. No platform or Kotlin work is needed.

## Files (all new)

`lib/features/files/data/`

| File | What |
|---|---|
| `files_link.dart` | `FilesLink` port (status, statusChanges, `on(ev)`, `rpc`) + `PdFilesLink` over `PdLink` (equal when it wraps the same link). |
| `errors.dart` | `FilesError {kind, text, raw}`, `FilesErrorKind` (viewOnly, outside, unsupported, playdownClosed, wrongConnection, offline, timeout, tooLarge, exists, notFound, denied, notADirectory, notText, invalidName, other), `filesError(e)`, `filesErrorText(e)`, `couldNot(verb, name, e)`, `FilesErrorTexts`. |
| `paths.dart` | `trimSep`, `baseName`, `parentOf`, `joinPath`, `isInside`, `relativeTo`, `topLevel`, `badFileName` (the desktop's `upload_name` rules), `badRelativePath`, `isImagePath`, `imageMime`. |
| `models.dart` | `FsEntry`, `compareEntries`, `DirListing`, `FsNode`, `FileTree` (`files`, `find`, `topEntries`), `FileMark` (+`.gitMark` → existing `GitMark`), `GitStatus` (`markOf`, `hasChangesUnder`, `notRepo`), `FileStat`, `StampedText`, `WriteResult` = `WriteSaved(stamp)` / `WriteConflict(theirs)`, `SearchHit` (`line` is 0-based, `lineNumber` is 1-based), `ImageData`, `FsChange` (`touches`, `hits`), `OpenCheck`, limits `maxOpenTextBytes` (2 MiB), `maxImageBytes` (25 MB), `maxUploadBytes` (10 MB), formatting `formatSize`, `formatModified`, `entryMeta` (gives "4.1 KB · 14:01", "Mon", "Dec 19", "6 items"). |
| `files_repo.dart` | `FilesRepo` (one per computer; see the API below), `FsWatch`, `MoveResult`, `TrashResult`, `FilesTexts` (desktop texts: delete question, move prompt, upload too big, the save-conflict dialog texts). |
| `doc_store.dart` | `Doc` (path, content, saved, stamp, loaded, saving, missing, error, `dirty`), `DocStore`, `SaveOutcome` = `SaveNothing` / `SaveDone` / `SaveConflict` / `SaveFailed(text)`, `ReloadOutcome`. |
| `notes.dart` | `Note`, `NotesSnapshot` (`listFor`, `files(under:)`, `count`, `summary` → "2 notes in 1 file"), `NotesStore`, `formatNotesPrompt` (the desktop's `formatPrompt` word for word), `NoteSendTarget` + `ChatSyncNoteTarget(ChatSync)`, `sendNotes(...)` → `NoteSendResult`, `noteSendWhyText`. |
| `folder_view.dart` | `FolderQuery(computer, root, [path])`, `FolderView` (entries, git, branch, loading, loaded, detailed, truncated, error, watchError, `markOf`, `crumbs`), `Crumb`, `FolderController`. |
| `providers.dart` | The Riverpod providers listed below. |
| `mock.dart` | `FilesFixture` (+ `FilesFixture.design()`), `designFolderView(now)`, `designRoot`. Everything is built from `Mock.*`, so no mockup string is typed twice. |

`test_wip/W4-A/`: `fakes.dart` (a fake computer: an in-memory folder plus every file rpc, with switches for missing ops, one or several watches, view-only and gates), `paths_models_test.dart`, `files_repo_test.dart`, `doc_store_test.dart`, `notes_test.dart`, `folder_providers_test.dart`.

## Public API

### `FilesRepo` (per computer, from `filesRepoProvider(cid)`)

| Call | Wire | Fallback when the computer lacks it |
|---|---|---|
| `list(path)` → `DirListing` | `list_dir {path}` (S-D6a) | `list_dir_tree {path}`, top level. Item count = number of children when complete; no size or time; `detailed:false`. |
| `tree(root)` → `FileTree` | `list_dir_tree {path}` | none |
| `gitStatus(root)` → `GitStatus?` | `git_status {root}` (S-D6) | `null`. Not a repository → `GitStatus.notRepo`. |
| `branchOf(root)` | none | branch from the link's `workspaces` row (S-D2) |
| `stat(path)` → `FileStat?` | `stat {path}` (S-D6) | `null` |
| `checkOpen(path)` → `OpenCheck` | `stat` | `image` (by extension) or `unknown` |
| `read(path)` → `StampedText` | `fs_read_stamped` | `read_file` (no stamp) |
| `readImage(path)` → `ImageData` | `read_image_data_url` | none |
| `write(path, text, {expect, force})` → `WriteSaved` / `WriteConflict` | `fs_write_stamped` (`expect:null` when `force`) | `write_file` |
| `createFile`, `createDir`, `createIn(dir, name, folder:)` | `create_file` / `create_dir` | none |
| `renamePath(from, to)`, `renameTo(path, newName)` | `rename_path` | none |
| `moveInto(srcs, destDir)` → `MoveResult` | `rename_path` | none |
| `resolveMoveFolder(root, typed)` | `is_dir` | none |
| `trash(path)`, `trashMany(paths)` → `TrashResult` | `delete_path` | none |
| `importBytes(dir, name, bytes)`, `importLocalFile(dir, localPath)` | `import_file` | none |
| `search(root, query)` → `List<SearchHit>` | `search_in_files` | none |
| `head(root, path)` → `String?` | `git_head_content` | `null` when the file is not in HEAD |
| `isDir`, `isGitRepo` | `is_dir`, `is_git_repo` | none |
| `watch(path)` → `FsWatch` (`ready` → `FilesError?`, `error`, `cancel()`) | `fs_watch` / `fs_unwatch {path}` | see the watch strategy below |
| `changes`, `changesUnder(dir)` (`Stream<FsChange>`), `reconnects` (`Stream<void>`), `supports(cmd)`, `watched` | `fs_change` events | none |

Behaviour that applies to every call:
- **Errors.** Every failure is a `FilesError` with screen text. Writes from a view-only device are refused locally (`viewOnly`) without asking the computer.
- **Fallbacks.** An op the computer answered "not available remotely" is remembered and not asked again. The memory is cleared on reconnect (`open`) and on `playdown up` (S-C4), because the desktop may have been updated meanwhile.
- **Size checks before sending.**
  - Upload over 10 MB → "`<name>` is over 10 MB: not uploaded.".
  - Save over 10 MB → "`<name>` is over 10 MB: not saved.".
  - A name that breaks `upload_name` → "Not a file name: …".
- **Watch strategy.** It works on both desktops (one watch per device before S-D7, keyed by path with S-D7):
  - Folders are kept newest last, with a count per folder.
  - A new watch is sent at once; on an old desktop the newest one wins.
  - A release sends `fs_unwatch {path}`, then sends the newest remaining folder again (an old desktop drops everything on `fs_unwatch`).
  - Everything is sent again on reconnect and on `playdown up`.
  - A replaced link (a computer forgotten and paired again) is picked up on the next call, and handlers and watches move over.

### `DocStore` (per computer, from `docStoreProvider(cid)`)

Port of groups.svelte.ts and fs.ts.

| Call | What it does |
|---|---|
| `open(path)` | One shared read. |
| `adoptNew(path)` | A file created here; no read needed. |
| `edit`, `revert` | Change or drop the text held here. |
| `save(path, {force})` | Saves run in order per path. The text that is sent is what counts as saved, so typing during a save stays unsaved. |
| `saveAll()` | Saves every doc with edits. |
| `reload(path, {force})` | Skipped when the doc has edits or a save landed meanwhile, unless `force`. |
| `readServer(path)` | For "Compare first". The stamp is not taken. |
| `close`, `renamed(from, to)`, `dropUnder(prefix)` | Keep the docs in step with tabs, renames and deletes. |
| `doc(path)`, `docs`, `anyDirty`, `dirtyDocs`, `changes`, `watch(path)` | Read the docs and their changes. |

Automatic reloads:
- When a clean file changes on the computer (`fs_change`), it is reloaded.
- After a reconnect, every clean file is reloaded.
- A file that has disappeared is marked `missing` and keeps its text.

The conflict dialog maps to these calls:
- **Replace** → `save(force: true)`.
- **Use the server's** → `reload(force: true)`.
- **Compare first** → `readServer`.

The texts are in `FilesTexts.conflict*`.

### Notes (FILE-6)

**`NotesStore`** comes from `notesStoreProvider(cid)`. Notes are kept per computer and path, in prefs key `files.notes.<cid>` (sqflite).
- Calls: `add(path, line0, quote, text)`, `update`, `remove`, `removeIds`, `clear`, `clearAll({under})`, `renamed`, `formatPrompt({under, relativeOf})`, `snapshot`, `changes`.

**`sendNotes(store, ChatSyncNoteTarget(sync), under: root)`**:
- It sends the prompt through the chat's own `send` (`ui_send` with a `cid`, at most 64 KB).
- The notes that went out are cleared only when the turn with that `cid` shows. On an old desktop, they are cleared when the engine drops the matched send.
- busy, gone, readonly, too big or offline → `failed` with text, and the notes are kept. A later Retry in the chat that goes through still clears them (it keeps watching for 30 minutes).

### Providers (`providers.dart`)

| Provider | Kind | Notes |
|---|---|---|
| `filesFixtureProvider` | `Provider<FilesFixture?>`, null = live | Goldens override it. |
| `filesNowProvider` | `DateTime Function()` | Fixed under a fixture, for P7c times. |
| `filesLinkOfProvider` | `FilesLink Function(String)` | Over `linkHubProvider`; tests override it. |
| `filesRepoProvider(cid)`, `docStoreProvider(cid)`, `notesStoreProvider(cid)` | `Provider.family` | Live for the app's life. |
| `folderViewProvider(FolderQuery)` | `NotifierProvider.autoDispose.family<FolderViewNotifier, FolderView, FolderQuery>` | `.notifier.refresh()` after an action. While watched, it watches `query.root`, re-lists 150 ms after `fs_change` (the tablet's delay) and after a reconnect. A listing error is `view.error.text`, never an empty list. |
| `fileTreeProvider(FolderQuery)` | `FutureProvider` | For quick open and the T3 tree. |
| `gitStatusProvider(FolderQuery)` | `FutureProvider` | |
| `fsChangesProvider(cid)` | `StreamProvider` | |
| `docProvider(DocRef(cid, path))` | `Doc?` | Opens the file when first watched. |
| `anyDirtyProvider(cid)` | `bool` | |
| `notesProvider(cid)` | `NotesSnapshot` | |

## Wire contracts used (FEATURE_MAP section 3; read leniently)

| Op or event | What the app reads |
|---|---|
| `list_dir` | `[{name, path, is_dir, size, mtime, items?}]`, or `{entries:[…]}`. `mtime` may be seconds or milliseconds (above 1e11 = ms). |
| `git_status {root}` | `{branch, files:[{path, mark}]}`. `mark` is M, U, A, D (also accepts `?`, R, C, T). A path may be absolute or relative to `top` (optional) or else to `root`. |
| `stat` | `{size, mtime, dir, text}` |
| `fs_change` | `{paths:[…]}`, with optional `root` or `path` (S-D7) |
| `fs_unwatch` | `{path}` |
| Errors | "not available remotely[: cmd]" from the desktop or the companion = op missing |

Request to the server track (S-D6): when `root` is a sub-folder of the repository, send absolute paths in `git_status.files`, or add `top`. Relative paths are otherwise joined to `root`.

## Integration steps (integrator)

1. **`analysis_options.yaml`:** remove `lib/features/files/**` from `analyzer.exclude`, and `test_wip/**` once the tests have moved.
2. **Tests:** move `test_wip/W4-A/*.dart` to `test/features/files/data/`. Keep them together; `fakes.dart` is imported relatively and the rest uses `package:` imports.
3. **No changes needed** to `router.dart`, `lib/data/providers.dart`, `main.dart` or `live.dart`. The providers stand alone: links come from `linkHubProvider`, and notes from `prefsStoreProvider`, which main.dart already overrides.
4. **Goldens and gallery:** any screen that reads these providers (W4-B P7c and the Files panel, W4-C P8/T3b/T3c, W4-D search) needs `filesFixtureProvider.overrideWithValue(FilesFixture.design())` in its golden test's `ProviderScope`.
   - Simplest: add it once to the default overrides in `test/support/golden.dart` and to the gallery/registry scope (both owned by Foundation/integrator).
   - `FilesFixture.design()` gives the P7c folder (`$designRoot/src/chats`, branch `feat/chats`, M/U marks, every meta text) and the P8 `list.ts` doc.
   - Other states can pass their own `FilesFixture(folders:, docs:, notes:, trees:)`.
5. **Forgetting a computer (optional, `lib/app/live.dart`):** clean up the phone's copies:
   - `ref.read(docStoreProvider(id)).dropUnder('/')`;
   - `ref.read(notesStoreProvider(id)).clearAll()`.
6. **For W4-C (send notes):** `chatSyncProvider` is autoDispose, so keep it alive while the send runs (a `ref.listen` until the result, or `chatSyncHubProvider.acquire/release`). Then call `sendNotes(ref.read(notesStoreProvider(cid)), ChatSyncNoteTarget(sync), under: root)`.
7. **For W4-B (upload):** pick with `file_picker`, then `repo.importLocalFile(dir, file.path!)`, or `importBytes` for `withData`. Show `FilesTexts.uploadTooBig` / `uploaded`. Call `folderViewProvider(q).notifier.refresh()` after each action.
8. **Routes:** none from this unit (`/files/:cid?root&path` and `/files/:cid/edit` belong to the integrator and W4-B/W4-C).
9. **Packages and platform:** none. Uses `dart:io` `File` only in `importLocalFile`.

## Decisions taken (non-blocking; change them if wanted)

- **Biggest text the phone opens by itself:** 2 MiB (the desktop's `MAX_OPEN_TEXT`). `OpenCheck.tooBig` above that; the UI may offer "Open anyway". Pictures: 25 MB.
- **Error texts are mine** (D-3: the Tauri app shows the computer's raw message). Examples: "Outside the folders open in Playdown.", "This device is view-only.", "Not available on this connection: pair this device to use files.". The desktop's own messages are kept as sentences ("A file with that name already exists.").
- **Sort order is the desktop's:** folders first, then name ignoring case. Live P7c will therefore show `__tests__` before `components`; the design draws the opposite. The fixture keeps the design order.
- **Git marks:** a folder carries no mark (`markOf` returns null for folders, as in P7c/T3); `GitStatus.hasChangesUnder` is there if a screen wants a dot. An added file shows U and a deleted one shows M (the design has only M and U).
- **Old desktop with one watch:** if two screens watch different project folders, only the newer one gets live changes. The older one updates on its next refresh.

## Tests (77, all green)

| File | What it covers |
|---|---|
| `paths_models_test.dart` | Paths, error mapping for every server text, list_dir/tree/git/stat parsing, size/time formats, data URLs, `FsChange`, the design fixture giving back every P7c meta text and mark, ported texts. |
| `files_repo_test.dart` | `list_dir` and the tree fallback (asked again only after a reconnect), outside/offline/timeout texts, git marks and branch fallback, not a repo, `stat`-based open check (big, binary, folder, image, unknown), stamped read/write, conflict and force, old desktop read/write, view-only refused locally, notText, pictures, 10 MB save cap, create with parents, taken name, invalid name, rename, move (nested, failure text), typed move folder, trash, upload (" (1)", 10 MB text, bad name, local file), search, HEAD; watches with S-D7 and old single-watch desktops, a shared watch, re-send on reconnect and `playdown up`, offline then connect, refused watch, replaced link, dispose. |
| `doc_store_test.dart` | Shared open, failed open, edit/save, ordered saves with no self-conflict, the three conflict choices, failed save text, reload on `fs_change` only when clean, skip when a save lands meanwhile, missing file, reload after reconnect, rename/drop, watch stream, `saveAll`, `adoptNew`. |
| `notes_test.dart` | Persistence per computer, summary, the exact prompt text, edits/rename/clear, send cleared on the `cid` turn, busy kept then cleared by Retry, discard keeps the notes, old desktop, view-only/too big/empty. |
| `folder_providers_test.dart` | Controller list/marks/branch/watch, 150 ms burst refresh, error as text, watch error; providers under a fixture and live over a fake link (folder, doc, edits, dirty, notes, tree, refresh). |

Command: `flutter test test_wip/W4-A` → `+77: All tests passed!`

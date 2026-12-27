# W4-D Search (FILE-4): unit report

Status: done. Everything is in new files. No existing file was edited and no package was added.
`flutter test test_wip/W4-D`: **37 pass**. A copy analysed without the wave-4 exclude block
(`dart analyze lib/features/search test_wip/W4-D`): **no issues**.

## What it delivers

- **Quick open.** Fuzzy search over the folder's file list (`list_dir_tree`).
  - Port of Tauri `fuzzyScore` (`PD/src/lib/fuzzy.ts`). At most 100 rows. An empty query lists
    the first 100 files in tree order.
  - One addition (INFERRED): files whose name starts with or contains the query rank first, so
    "lis" puts `src/list.ts` first.
  - The list is read again 150 ms after an `fs_change` under the folder.
- **Search in files.** Uses `search_in_files {root, query}`. Port of `GlobalSearch.svelte`:
  - 200 ms debounce;
  - a sequence number drops late answers for older queries (the desktop has no cancel);
  - the previous results stay on screen while the next search runs;
  - hits are grouped per file in result order, with the matched text marked (`.code .fm`
    colour);
  - 1-based line numbers (the wire sends 0-based);
  - the 500-match note.
- **Entry widgets** (the design draws none, so D-3 applies: v5 components with the Tauri texts):
  - **P7 project card "Search"**: `PhoneSearchPage(mode: SearchMode.contents)`.
  - **P7c 🔍**: `PhoneSearchPage(mode: SearchMode.all)`. Two sections: "Files N" (5 rows, then
    "Show all" / "Show less") and "In files N".
  - **Tablet rail Search panel**: `LiveSearchPanel`. Header "SEARCH", a small segmented control
    "Find file" / "Search in files", the 36px panel field, results at tree-row size. The text is
    kept when switching mode.
  - **Tablet "+" → Open file**: `showQuickOpen(context, computerId:, root:)` returns
    `Future<SearchTarget?>`. It is a `.dialog` titled "Open file".
- **Common behaviour:**
  - Enter opens the first result.
  - ✕ clears the field.
  - Every state shows a line of text: "Loading files…", "Searching…", "No results",
    "No files match", "This folder is very large: only part of it is shown.",
    "Can't show this folder: <why>" / "Search failed: <why>" (both with "Try again").
- **Taps** call `onOpen(SearchTarget)`:
  - `path` is absolute and `rel` is relative to the root;
  - `line` is 1-based for a content hit, null for a name or a file header.

## Files

| File | What |
|---|---|
| `lib/features/search/search.dart` | Barrel (everything except `files_repo_source.dart`) |
| `lib/features/search/search_texts.dart` | All texts (`SearchTexts`) |
| `lib/features/search/search_routes.dart` | `SearchRoutes.path` = `/files/:cid/search`, `page(cid, root, {mode, query})`, `modeOf(String?)` |
| `lib/features/search/data/search_models.dart` | `IndexedFile`, `FileIndex`, `parseFileIndex`, `SearchHit` (0-based `line`, `displayLine`), `parseSearchHits`, `SearchGroup`, `groupHits`, `highlightParts`, `SearchTarget`, `typedef SearchOpen`, path helpers, `maxSearchResults` 500, `maxQuickOpenResults` 100 |
| `lib/features/search/data/fuzzy.dart` | `fuzzyScore` (Tauri port), `matchTier`, `rankFiles` |
| `lib/features/search/data/search_source.dart` | `SearchSource` (`files`, `searchInFiles`, `changes`), `LinkSearchSource` (default, over `PdLink.rpc` + `events('fs_change')`), `MemorySearchSource` (desktop-like in-memory folder for tests, goldens and the gallery), `SearchFailure`, `searchErrorText`, **providers** `searchSourceProvider` and `searchIndexProvider` (`FutureProvider.autoDispose.family<FileIndex, SearchScope>`, no automatic retry), `typedef SearchScope = ({String computer, String root})` |
| `lib/features/search/data/content_search.dart` | `ContentSearchController` (ChangeNotifier: `setQuery`, `retry`, `state`), `ContentSearchState`, `SearchTimer` |
| `lib/features/search/data/files_repo_source.dart` | Optional `FilesRepoSearchSource` over W4-A's `FilesRepo` (`tree`, `search`, `changesUnder`, `reconnects`, `FilesError.text`) |
| `lib/features/search/ui/search_view.dart` | `SearchView` (field + results; `SearchMode.names / contents / all`), used by every entry |
| `lib/features/search/ui/search_rows.dart` | `SearchBox`, `SearchHighlight`, `SearchGroupHeader`, `SearchHitRow`, `QuickOpenRow`, `SearchNote` (phone and `compact` panel sizes) |
| `lib/features/search/ui/phone_search_page.dart` | `PhoneSearchPage({computerId, root, onOpen, mode, computerName, folderName, initialQuery, onBack})` |
| `lib/features/search/ui/search_panel.dart` | `LiveSearchPanel({computerId, root, onOpen, initialMode: SearchPanelMode.files/contents, autofocus})` |
| `lib/features/search/ui/quick_open_dialog.dart` | `QuickOpenDialog`, `showQuickOpen(...)` |
| `test_wip/W4-D/*` | Tests (below), fakes (`support.dart`), a `flutter_test_config.dart` that loads the golden fonts, preview goldens in `test_wip/W4-D/goldens/` |

## Contracts used

- Wire (FEATURE_MAP section 3, unchanged by S-D6, S-D7, S-D10, S-D11):
  - `list_dir_tree {path}` → `{nodes:[{name,path,is_dir,children?}], truncated}`. A bare node
    list is accepted too.
  - `search_in_files {root, query}` → `[{path, line (0-based), text}]`. The query is sent
    trimmed. Timeouts: 30 s for the list, 60 s for a search.
  - `fs_change {paths}`, and an S-D7 `root` when the desktop sends it.
  - No new server op is needed. S-D15 (cancel) stays deferred: late answers are dropped on the
    device.
- App: `linkProvider(computer)` (`lib/data/providers.dart`): `PdLink.rpc<T>(cmd, args, timeout)`,
  `PdLink.events(ev)`, `LinkError.message`. Chrome: `PdAppBar`, `PdPanelHeader`, `PdSegmented`,
  `PdSectionHeader`, `PdDialog`, `showPdDialog`, `PdTap`, `PdCloseGlyph`, tokens and icons.
- W4-A (optional): `FilesRepo` as listed above. W4-B: `FilesNav.search` and
  `FilesPanelLive.onSearch` hooks.

## Tests (`flutter test test_wip/W4-D` → 37 pass)

- `search_data_test.dart` (14):
  - tree parsing (nested, bare list, truncated);
  - hit parsing (0/1-based lines);
  - grouping order, highlight, paths;
  - fuzzy values match the Tauri port; "lis" puts `list.ts` first; the 100 cap;
  - `LinkSearchSource`: rpc names and arguments, the 60 s search timeout, error texts
    (`search_in_files: the computer did not answer` → `the computer did not answer`), the
    `fs_change` filter (paths and S-D7 `root`);
  - `SearchRoutes`;
  - `MemorySearchSource` answers like the desktop.
- `content_search_test.dart` (8):
  - debounce; a stale answer is dropped; previous results are kept while searching;
  - an empty query cancels what is in flight; the same text is not searched again;
  - error then retry; empty and capped flags; no notify after dispose.
- `files_repo_source_test.dart` (2): the adapter over a real `FilesRepo` with a fake
  `FilesLink`.
- `search_ui_test.dart` (8):
  - P7 Search: hits grouped per file; a tap opens at the 1-based line; Enter opens the first hit;
  - no results, error + Try again, clear;
  - 500 note;
  - P7c: Files / In files sections and Show all;
  - tablet panel: Find file "lis" → `list.ts`; switching keeps the text; a hit opens at line 7;
  - file list: loading, error + Try again, truncated, re-read 150 ms after a change;
  - "No files match";
  - the quick open dialog returns the file.
- `search_preview_test.dart` (5 goldens in `test_wip/W4-D/goldens/`, not `test/goldens/`):
  `w4d_phone_contents`, `w4d_phone_all`, `w4d_tablet_panel_contents`,
  `w4d_tablet_panel_files`, `w4d_tablet_quick_open`.

FILE-4 acceptance covered with the fake project: a search for a word lists hits grouped per file,
a tap opens at the line, and quick open "lis" finds `list.ts`. The live check on the emulators is
the integrator's.

## Integration steps (integrator)

1. **analysis_options.yaml**: remove `lib/features/search/**` from the exclude block. Move the
   tests to `test/features/search/` and the goldens to `test/goldens/`:
   - in `search_preview_test.dart`, use `useGoldenDir()` from `test/support/golden.dart` instead
     of `_goldenDir()`;
   - fix the relative import paths;
   - drop `test_wip/W4-D/flutter_test_config.dart` (`test/` has its own).
2. **Route** (`lib/app/router.dart`): add `GoRoute(path: SearchRoutes.path)` building:
   ```dart
   PhoneSearchPage(
     computerId: cid,
     root: state.uri.queryParameters['root']!,
     mode: SearchRoutes.modeOf(state.uri.queryParameters['mode']),
     initialQuery: state.uri.queryParameters['q'],
     computerName: <computer display name>,
     onOpen: (t) => context.push(FilesRoutes.edit(cid, root, t.rel) + (t.line == null ? '' : '&line=${t.line}')),
   )
   ```
   - Phone → tablet redirect: map `/files/:cid/search?root=` to `Routes.tFolderOf(cid, root)`
     with the Search panel open (`TabletPanel.search`).
   - Put the route before any `/files/:cid/:x` catch-all.
3. **P7 project card** (`lib/screens/phone_c/widgets/computer_detail.dart:169`): change
   `onSearch` from `pcPush(context, PcRoutes.files(f.id))` to
   `pcPush(context, SearchRoutes.page(c.id, f.root))` (contents mode).
4. **P7c 🔍** (W4-B `p7c_live.dart` reads `filesNavProvider`): override with
   `FilesNav(search: (context, at) => GoRouter.of(context).push(SearchRoutes.page(at.computer, at.root, mode: SearchMode.all)))`.
   For the mock P7c (`lib/screens/phone_c/p7c.dart`, golden), the 🔍 can stay as it is.
5. **Tablet rail Search panel** (`lib/screens/tablet_b/workspace.dart` `_sidePanel`, live
   branch): replace `TabletPanelSoon` for `SidePanel.search` with
   ```dart
   LiveSearchPanel(
     computerId: widget.computerId!,
     root: widget.root!,
     initialMode: _searchMode,
     onOpen: (t) => <open file tab t.path, then jump to t.line when not null>,
   )
   ```
   - The mock / golden branch keeps `const SearchPanel()`.
   - Files panel 🔍 (`FilesPanelLive.onSearch`, and the mock FilesPanel) → open the Search panel
     with `initialMode: SearchPanelMode.files`. The Tauri tree's 🔍 is "Find file". The rail
     button opens `SearchPanelMode.contents`.
6. **Tablet "+" → Open file** (`workspace.dart:514-518`, live): call
   `final t = await showQuickOpen(context, computerId: widget.computerId!, root: widget.root!);`
   and, when `t != null`, open the file tab for `t.path`. Mock mode keeps opening the Files
   panel.
7. **Source (optional)**: the default `searchSourceProvider` uses the link directly and works
   alone. To share W4-A's error texts, capability tracking and its single `fs_change` fan-out:
   ```dart
   searchSourceProvider.overrideWith((ref) => FilesRepoSearchSource((c) => ref.read(filesRepoProvider(c))))
   ```
   Import `lib/features/search/data/files_repo_source.dart`. It is not in the barrel, so
   `search.dart` does not depend on W4-A.
8. **Goldens / gallery**: override `searchSourceProvider` with `MemorySearchSource({...})`. Screens
   that only show the existing mock `SearchPanel` need nothing.

## Requests to other units

- **W4-C (editor):** open at a line from search.
  - Phone route `/files/:cid/edit?root=&path=&line=N` (1-based), scrolled so line N shows and is
    marked.
  - Tablet: the same jump after the file tab opens. Tauri waits 80 ms after `openFile`, then
    calls `scrollToLine`.
  - Until then, the integrator can drop `&line=`: the file still opens.
- **W4-B (browser):** nothing beyond the existing `FilesNav.search` / `onSearch` hooks.

## Platform / packages

None. No Kotlin or Swift, no manifest change, no new package.

## Notes / INFERRED

- These texts are new because neither the design nor Tauri has them: "Search file names and
  contents" (P7c placeholder), "Files" / "In files" section headers, "Show all" / "Show less",
  "Loading files…".
- The other texts come from Tauri ("Search files by name…", "No files match", "No results",
  "Searching…", "Showing first 500 matches — refine the query.", "This folder is very large:
  only part of it is shown.", "Can't show this folder: …", "Search failed: …") or from the
  app's existing strings ("Search", "SEARCH", "Search in files", "Open file").
- Quick open name tiering on top of the Tauri score (see What it delivers).
- A file group header is tappable: it opens the file with no line. In Tauri it is not
  clickable.
- The file list is re-read after an `fs_change` only while a folder watch exists. The watch is
  owned by W4-A / W4-B. With `FilesRepoSearchSource` it is also re-read after a reconnect.
- Performance (ranking 60 000 files on each keystroke, memoised per query) is out of scope.

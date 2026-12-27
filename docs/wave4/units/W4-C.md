# W4-C: Editor (FILE-3, FILE-5, FILE-6)

Status: complete. All 50 tests pass (`flutter test --no-pub test_wip/W4-C`). `flutter analyze --no-pub lib/features/editor test_wip/W4-C` finds no issues. No existing file was edited. No new package is needed. No platform, Kotlin or Swift change is needed.

Reference checkout: the task named `/tmp/pd-mob`, but that folder does not exist. I read the desktop sources from `/tmp/pd-fix`, a Playdown checkout, read-only. I did not touch `/tmp/pd-sync`, `/tmp/pdr-sync` or `~/.playdown`.

Delivered (the whole FEATURE_MAP row):
- **View and edit.** The editor is re_editor (`CodeEditor`) with syntax colours for 28 languages, line numbers, the git edge, wrap, tab size and a long-press Cut / Copy / Paste / Select all menu. The read view keeps the exact P8 and T3b row geometry.
- **Markdown preview.** Markdown files have Edit | Preview. Preview is on by default (pref). HTML preview stays hidden on devices (D-9).
- **Find and replace.** Matches ignore case. The bar shows "N of M" and has ‹ ›, Replace and All. The current match is outlined and the others are filled. Replace is hidden on view-only devices.
- **Go to line.** You type a line number and the editor jumps there and marks the line.
- **JSON.** Format JSON and Minify JSON show "JSON formatted ✓", "Already formatted" or "Invalid JSON (line N): …" (desktop texts).
- **Text size.** Zoom in and Zoom out step `editor.textSize`, clamped to 9–24.
- **Changes.** A unified diff against git HEAD (Myers, 3 lines of context, folded gaps). The gutter marks added, modified and deleted lines and follows typing 300 ms later, as on the desktop.
- **Save.** Saves to the same file are ordered. Each save sends the stamp it last read (`expect`). On a conflict the dialog offers **Replace**, **Use the server's** or **Compare first**. Compare first shows "On the computer → Yours" with ✕ and keeps your edits unsaved. Files over 10 MB are refused.
- **Dirty prompt.** "Save changes to X?" with Save / Don't save / Cancel. It appears on phone back, system back, Close file, and the tablet tab ✕ (integrator hook).
- **Autosave.** When `editor.autosave` is on, the file saves 1 s after the last keystroke. A conflict during autosave opens the same dialog.
- **Live reload.** On `fs_change`, a clean document is read again and a dirty one is kept. A change under `.git` reloads HEAD. On a reconnect (`hello`), clean documents are read again and failed opens are retried.
- **Outline.**
  - P8 sheet (440 px, the drawn look) and the T3b panel widget ("OUTLINE · LIST.TS").
  - Symbols for TS/JS, Dart, Go, Rust, Python, plus Markdown headings with the desktop rules.
  - The selected row follows the scroll position. Tapping a row jumps to that line.
- **Annotate and send.**
  - Tap a line, write a note in the dialog, and it shows under the line (the T3b `.note` look). Tap a note to edit or delete it.
  - Notes are saved in prefs per computer.
  - The send bar shows "N notes in M files · Clear · Send to X ▾". The ▾ button lists the computer's chat sessions, this folder's first.
  - Sending posts one message in the desktop `formatPrompt` format through `ui_send`. Notes are cleared only after the turn arrives. A busy session keeps them and shows a message.
- **EditorPrefs keys**: `editor.textSize` (13), `editor.wrap` (true), `editor.lineNumbers` (true), `editor.tabSize` (2, or 4), `editor.autosave` (false), `editor.markdownPreview` (true). The editor also stores `editor.notes` and `editor.openFiles`.
- **States.** Loading. Too large ("This file is too large to open here (3.0 MB)."). Not text. Gone. Offline. View-only (no ✎, Save or Annotate). Picture files open in a zoomable image view.
- **Open at a line.** W4-D asked for this. `LiveP8Screen(line:)` and `LiveEditorPane(line:)` show and mark line N once the file is open.

Golden fidelity: `LiveP8Screen`, with the mock data fed through providers, scores **97.42 % full / 97.24 % screen / 97.05 % app** against `design/reference/19-P8.png`. The mock `P8Screen` golden scores 97.43 / 97.25 / 97.06. My golden is written to `test_wip/W4-C/goldens/W4C_P8.png`; `test/goldens` was not touched.

## Files (all new)

### `lib/features/editor/` (28 files, about 5,300 lines)

| File | What |
|---|---|
| `editor.dart` | Barrel: import this file only. |
| `data/editor_texts.dart` | `EditorTexts`: every string the design does not draw. These are ported from Tauri (D-3): the conflict dialog, the dirty prompt, JSON messages, menus, states, notes texts and the `formatPrompt` intro. |
| `data/editor_link.dart` | The `EditorLink` port (`online`, `viewOnly`, `rpc`, `on`), `PdEditorLink(PdLink)`, `rpcErrorText`, `editorLinkProvider` (family by computer id, over `linkProvider`). |
| `data/editor_files.dart` | `EditorFiles`: `stat` guard (S-D6, falls back when absent), `open`, `read`, `write` (stamp, 10 MB guard), `head`, `image`. Also `StampedText`, `WriteResult` (`WriteSaved` / `WriteConflict`), `FileStat`, `editorErrorText`. |
| `data/doc_store.dart` | `EditorDocs` (ChangeNotifier per computer): `open`, `seed`, `retain`/`release`, `retry`, `close`, `setContent`, `replaceContent`, `save` (ordered chain per path), `resolveConflict`, `endCompare`, `reload`, autosave, and the `fs_change` / `hello` handling. `messages` is a `Stream<(String? path, String text)>`. Also `EditorDocument`, `DocKey`, `DocState`, `SaveOutcome`, `ConflictChoice`, `editorDocsProvider`, `editorDirtyProvider`. |
| `data/editor_prefs.dart` | `EditorPrefs` keys, `EditorSettings` (with `EditorSettings.mockup` = 12.5 px, no wrap, for goldens), `editorSettingsProvider`, `zoomEditor`. |
| `data/editor_session.dart` | `EditorSession` (per open file): preview, annotate, find (query, replacement, match), go to line, changes, phone editing, highlight line, top line, and the `reveal(line)` stream. Also `editorSessionProvider` and `OutlineCache`. |
| `data/open_files.dart` | `EditorFolder(computer, root)`, `OpenFiles(paths, active)` (at most 12, saved in `editor.openFiles`), `openFilesProvider` with open / select / close / rename. |
| `data/file_kind.dart` | `fileKindOf`, `isImageFile`, `hasPreview`, `languageOf`, `fileBaseName`, `pathInside`, `relativePath`, `absolutePath`, `dirPartsOf`, `formatSize`. |
| `data/highlight.dart`, `data/re_highlight_langs.dart` | re_highlight modes → `CodeToken` lines (plain text above 400 KB), plus the re_editor theme. |
| `data/outline.dart` | `outlineOf(text, language)`, `currentSymbol`, `markdownOutline`, `OutlineEntry`. |
| `data/json_tools.dart` | `formatJson` / `minifyJson`, which keep the trailing newline and report the error line. |
| `data/line_diff.dart` | Myers `diffLines`, `gutterMarks`, `diffRows`. |
| `data/find.dart` | `findMatches`, `replaceMatch`, `replaceAllMatches`, `firstMatchFrom`, `lineStarts`. |
| `data/notes.dart` | `EditorNote`, `NotesStore` + `notesStoreProvider` (`editor.notes`), `formatNotesPrompt` (exact desktop text), the `NotesChat` port, `ChatSyncNotesChat`, `sendNotes`, `NotesSendResult`. |
| `ui/code_view.dart` | `EditorCodeView`: the lazy read view. It has the mock's row look, find marks, git marks, notes and phone row snapping. Also `buildEdLines`, `applyFindMarks`. |
| `ui/edit_field.dart` | `EditorTextField` (re_editor). It syncs with the document, handles go to line, selects the find match, and draws the line numbers, the git edge and the toolbar. |
| `ui/editor_body.dart` | `EditorBody(computer, root, path, layout, bottomInset, initialLine)`: the editor area both screens share. It picks the view (compare / changes / preview / edit / read), shows the find and go-to-line bars, the send bar and the message pill, and asks about autosave conflicts. Also `EditorLayout`. |
| `ui/editor_actions.dart` | `EditorActions` (save with the conflict dialog, json, zoom, copy path, confirmClose), `confirmCloseEditorTab`, `editorFlashProvider`. |
| `ui/dialogs.dart` | `showConflictDialog`, `showDirtyDialog`, `showNoteDialog`. |
| `ui/find_bar.dart` | `EditorFindBar`, `EditorGoToLineBar`. |
| `ui/diff_view.dart` | `EditorDiffView`. |
| `ui/image_view.dart` | `EditorImageView`, `editorImageProvider`, `EditorMessage`. |
| `ui/outline_views.dart` | `editorOutlineProvider` (`NotifierProvider.autoDispose.family<EditorOutline, OutlineData, DocKey>`), `LiveOutlineSheet` (P8), `LiveOutlinePanel` (T3b side panel). |
| `ui/send_bar.dart` | `EditorSendBar`, `SendTarget`, `editorSendTargetsProvider`, `editorSendChoiceProvider`, `editorNotesChatProvider`. |
| `ui/p8_live.dart` | `LiveP8Screen({computerId, root, path, line, filesRoute})`: the **phone P8 drop-in**. |
| `ui/editor_pane.dart` | `LiveEditorPane({computer, root, path, line})`: the **tablet T3b/T3c drop-in** for the mock `EditorPane` (the toolbar with Edit/Preview, Annotate, Find, Go to line, Changes, Save, ⋮). |

### `test_wip/W4-C/` (6 files + goldens)

`flutter_test_config.dart` (loads the fonts from `test/support/fonts.dart`), `fixtures.dart` (`FakeEditorLink`, the `list.ts` fixture), `data_test.dart` (16), `doc_store_test.dart` (12), `ui_test.dart` (21), `golden_test.dart` (1, writes `goldens/W4C_P8.png`).

## Public API and providers (from `features/editor/editor.dart`)

| Provider | Kind | Notes |
|---|---|---|
| `editorLinkProvider` | `Provider.family<EditorLink, String computer>` | Over `linkProvider(computer)`. Tests override it with a fake. |
| `editorDocsProvider` | `Provider.family<EditorDocs, String computer>` | Kept while the app runs. It follows the `editor.autosave` pref. |
| `editorDirtyProvider` | `NotifierProvider.autoDispose.family<_, bool, DocKey>` | For a tab's dirty dot. |
| `editorSessionProvider` | `Provider.family<EditorSession, DocKey>` | Dropped by `confirmClose` (`ref.invalidate`). |
| `editorSettingsProvider` | `Provider.autoDispose<EditorSettings>` | Built from the `EditorPrefs` keys. Goldens: `overrideWith((ref) => EditorSettings.mockup)`. |
| `openFilesProvider` | `NotifierProvider.family<OpenFilesNotifier, OpenFiles, EditorFolder>` | The phone file tabs. |
| `editorOutlineProvider` | `NotifierProvider.autoDispose.family<EditorOutline, OutlineData, DocKey>` | Goldens: `overrideWithBuild((ref, n) => OutlineData(...))`. |
| `notesStoreProvider` | `Provider<NotesStore>` | `editor.notes`. |
| `editorSendTargetsProvider` | `Provider.autoDispose.family<List<SendTarget>, EditorFolder>` | From `folderSessionsProvider` + `sessionsOfComputerProvider`, chat sessions only. |
| `editorNotesChatProvider` | `Provider.autoDispose.family<NotesChat, ChatRef>` | `ChatSyncNotesChat(chatSyncProvider(chat))`. The bar keeps it alive (`listenManual`) until the outcome arrives. |
| `editorFlashProvider` | `NotifierProvider.autoDispose.family<_, String?, DocKey>` | The 3.5 s message pill. |

Functions and widgets: `LiveP8Screen`, `LiveEditorPane`, `LiveOutlinePanel`, `LiveOutlineSheet`, `EditorBody`, `EditorActions`, `confirmCloseEditorTab(context, ref, computer:, root:, path:) → Future<bool>`, `EditorDocs.offline()` + `seed(...)` (mock and golden mode), `EditorPrefs.*` keys.

## Contracts used

- **rpc (paired app, through `PdLink.rpc`):**
  - `fs_read_stamped {path}` → `{text, stamp}`
  - `fs_write_stamped {path, contents, expect}` → `{stamp}` or `{conflict}`. `expect: null` forces the write (Replace).
  - `git_head_content {root, path}` → the text. An error means "not in git".
  - `read_image_data_url {path}` → a `data:` URL.
  - `stat {path}` → `{size, mtime, dir, text}` (**S-D6**). If the server answers "not available remotely", the editor remembers that per link and opens with a plain read: no size or binary guard, and a utf-8 error is shown as "not text".
- **Events (`PdLink.on`):**
  - `fs_change {paths}`: reload clean documents, and reload HEAD on `.git` paths.
  - `hello`: on reconnect, reload clean documents and retry failed ones.
  - The editor does **not** call `fs_watch` itself. It relies on the folder watch that W4-B's `LinkFilesPort` already holds for the same root. Before **S-D7**, a device has only one watch, so if the user browses another folder, edits made on the computer to an open file show up only after a reconnect or a reopen.
- **S-D10 / S-D11:** not read. The limits are constants that match the desktop: open ≤ 2 MiB, save ≤ 10 MB, picture ≤ 25 MB. They can be fed from `meta.limits` later.
- **Chat send:** `ChatSync.send(text)` (`ui_send` with a `cid`). The outcome is the end of the `PendingSend` (turn arrived → sent) or `failed` with a `why` (such as `busy`).
- **Session list:** `folderSessionsProvider(FolderKey)` and `sessionsOfComputerProvider(cid)` (existing).

## Tests and results

`flutter test --no-pub test_wip/W4-C` → **All 50 passed.**
- `data_test.dart` (16): file kinds, paths (including `absolutePath` for POSIX and Windows), highlighting, outlines (TS, Markdown, Dart, Go, Rust, Python), JSON format / minify / errors, gutter marks, diff rows, Myers D=5, find / replace, find marks, the exact notes prompt.
- `doc_store_test.dart` (12): open with HEAD; the stat guard and the no-stat fallback; a missing file; save; the three conflict choices; ordered saves; `fs_change` reload when clean and keep when dirty; reconnect; autosave; view-only; notes persistence; `sendNotes` ok and busy.
- `ui_test.dart` (21):
  - P8 live: opens; ✎ → Save → back to view; conflict Replace, Use the server's and Compare first; the dirty back prompt (Cancel); the outline sheet tap; view-only ⋮ and Copy relative path; the relative-path route with `line=`; tab switching.
  - Tablet pane: find + Replace all; go to line; JSON format and invalid; Changes diff; Markdown preview ↔ Edit; picture view; Annotate → note → send to a session; busy session; Save enabled only when dirty; the dirty tab-close prompt (Don't save); open at a line.
- `golden_test.dart` (1): `LiveP8Screen` with the mock data. Its score against `19-P8.png` is given above.

## Integration steps (exact)

1. **Analyzer:** remove `lib/features/editor/**` from the `exclude:` list in `analysis_options.yaml`. Keep `test_wip/**` excluded, or move the tests to `test/features/editor/` and drop the local `flutter_test_config.dart` (`test/` already has one). `golden_test.dart` imports `../../test/support/frames.dart`; from `test/features/editor/`, that becomes `../../support/frames.dart`.
2. **Phone route** (`lib/app/router.dart`, the `edit` child of `/files/:fid`, around line 337). Keep `P8Screen` for mock ids and build the live screen when the route carries `root` (the `FilesRoutes.edit(cid, root, rel)` form from W4-B):
   ```dart
   builder: (_, s) {
     final q = s.uri.queryParameters;
     final root = q['root'];
     if (root == null) return P8Screen(folderId: s.pathParameters['fid']!, path: q['path'] ?? '');
     return LiveP8Screen(
       computerId: s.pathParameters['fid']!,
       root: root,
       path: q['path'] ?? '',            // relative to root (absolute also accepted)
       line: int.tryParse(q['line'] ?? ''), // W4-D search results
       filesRoute: FilesRoutes.browse(s.pathParameters['fid']!, root),
     );
   },
   ```
   Import `package:playdown_mobile/features/editor/editor.dart` and W4-B's `FilesRoutes` (`features/files/ui/files_providers.dart`).
3. **Opening a file on the phone.** Nothing extra is needed. W4-B's `FilesNav.openFile` pushes `FilesRoutes.edit`, and `LiveP8Screen` adds the file to the open-file tabs itself. W4-D can push the same route with `&line=N`.
4. **Tablet workspace** (`lib/screens/tablet_b/workspace.dart`), live mode only (`widget.live`). Mock tabs keep the mock widgets.
   - `_content`, `case WsContent.editor:` (line ~612):
     ```dart
     if (widget.live) return LiveEditorPane(key: ValueKey('editor-${tab.id}'), computer: widget.computerId!, root: widget.root!, path: tab.id /* absolute */, line: /* from search, else null */);
     ```
   - `_sidePanel`, `case SidePanel.outline:` (line ~556):
     ```dart
     if (widget.live) return LiveOutlinePanel(docKey: active?.content == WsContent.editor ? DocKey(widget.computerId!, active!.id) : null);
     ```
   - `_close` (line ~421), first line for editor tabs:
     ```dart
     if (t.content == WsContent.editor) {
       if (widget.live && !await confirmCloseEditorTab(context, ref, computer: widget.computerId!, root: widget.root!, path: t.id)) return;
       return _removeTab(pane, i);
     }
     ```
   - `_dirty` (line ~348), live:
     ```dart
     widget.live ? ref.watch(editorDirtyProvider(DocKey(widget.computerId!, t.id))) : …existing…
     ```
   - Files panel `onOpenFile: (path) => …open a tab with id = absolute path, WsContent.editor…`, as in W4-B's step 4.
5. **Goldens and gallery** for any screen that shows the live editor. Override these, with `golden_test.dart`'s `editorGoldenOverrides(path:)` as the template:
   - `prefsStoreProvider` → `MemoryPrefsStore()`
   - `editorDocsProvider` → `EditorDocs.offline()..seed(path, text, root:, head:)`
   - `editorSettingsProvider` → `EditorSettings.mockup`
   - `openFilesProvider.overrideWithBuild(...)`
   - `editorOutlineProvider.overrideWithBuild(...)`
   - `editorSendTargetsProvider` → `[SendTarget(ChatRef(cid, id), 'Wave 2 build')]` for T3b
   - `editorLinkProvider` (any `EditorLink`)
6. **Settings (W5-B, P9 / T6b editor rows):** write the `EditorPrefs.*` keys with `prefs.set(EditorPrefs.textSize, n)` and so on. The editor follows the changes live. "Save automatically" = `EditorPrefs.autosave`.
7. **Shared stores (optional, later).** W4-A's `lib/features/files/data/doc_store.dart` and `notes.dart` overlap with my `EditorDocs` and `NotesStore`. The editor does not depend on them. If the integrator wants a single store, back `EditorDocs` with W4-A's store behind the same API. The rpc wire is the same.
8. **Packages:** none new. The editor uses re_editor, re_highlight and the existing `MarkdownView` and chrome.
9. **Platform:** no Kotlin, Swift or manifest change.

## Notes / INFERRED

- **Phone layout.** P8 view mode keeps exactly [☰][✎], as in the golden. In edit mode the bar is [☰][⋮][Save]. On a view-only device it is [☰][⋮]. The ⋮ menu holds Find, Go to line, Changes, Preview/Edit, Annotate, Format/Minify JSON, Zoom, Copy path, Copy relative path and Close file. The design draws no phone menu here, so this layout is INFERRED from the desktop toolbar.
- **Undrawn strings.** Every string not in the design is in `EditorTexts` and ported from Tauri. Two are INFERRED: "Annotate" (the T3b label) and "Close file".
- **Tablet annotate mode** uses the read view, because that is what T3b draws. Edit without Annotate uses re_editor.
- **No `fs_watch` from the editor** (see Contracts). If the integrator wants it independent of the browser, add `link.rpc('fs_watch', {'path': root})` in `EditorDocs.open` once S-D7 (several watches per device) is live.

// P8 live · Editor + Outline (phone). Drop-in for the mock P8Screen
// (lib/screens/phone_c/p8.dart), started from a copy so the golden look
// stays: back app bar with the file name and "folder › dir" line, [☰][✎],
// file tabs, the code, the Outline sheet (440 px) over a scrim.
//
// Live behaviour (FILE-3 / FILE-5 / FILE-6):
// - view mode keeps exactly [☰][✎] (the P8 golden); a view-only device
//   shows [☰][⋮] instead of ✎ (no editing there).
// - ✎ switches to edit mode: [☰][⋮][Save]. Save writes the file (conflict
//   dialog on a stale stamp) and goes back to view mode.
// - ⋮: Find, Go to line, Changes, Preview / Edit (Markdown), Annotate,
//   Format / Minify JSON, Zoom in / out, Copy path, Copy relative path,
//   Close file.
// - back / system back with unsaved edits: Save / Discard / Cancel.
//
// Owner: W4-C (editor).

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/di/di.dart';
import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../screens/phone_c/widgets/common.dart' show PcPage, PcRoutes, pcBack;
import '../../../ui/chrome/chrome.dart';
import '../../browser/data/file_site.dart' show opensInBrowser;
import '../../browser/ui/open_browser.dart' show openFilePage;
import '../../downloads/ui/download_texts.dart';
import '../data/doc_store.dart';
import '../data/editor_link.dart';
import '../data/editor_prefs.dart';
import '../data/editor_session.dart';
import '../data/editor_texts.dart';
import '../data/file_kind.dart';
import '../data/open_files.dart';
import 'editor_actions.dart';
import 'editor_body.dart';
import 'outline_views.dart';

class LiveP8Screen extends StatefulWidget {
  const LiveP8Screen({
    super.key,
    required this.computerId,
    required this.root,
    required this.path,
    this.line,
    this.filesRoute,
  });

  final String computerId;

  /// The folder (absolute path on the computer).
  final String root;

  /// The file to show first: absolute, or relative to [root] (the
  /// `FilesRoutes.edit` route passes it relative).
  final String path;

  /// Line (from 1) to show and mark first (`&line=` from search, W4-D).
  final int? line;

  /// Where back goes when there is nothing to pop (the P7 files list).
  final String? filesRoute;

  @override
  State<LiveP8Screen> createState() => _LiveP8ScreenState();
}

class _LiveP8ScreenState extends State<LiveP8Screen> with Listens {
  late String _path = _first;

  String get _first => absolutePath(widget.root, widget.path);

  /// [LiveP8Screen.line], used once (not again after a tab switch).
  late int? _line = widget.line;
  bool _outline = false;

  EditorFolder get _folder => EditorFolder(widget.computerId, widget.root);
  DocKey get _key => DocKey(widget.computerId, _path);
  EditorActions get _actions => EditorActions(context.deps, _key, root: widget.root);

  @override
  void initState() {
    super.initState();
    listen((OutlineAskCubit c) => c.state, (_, _) {
      if (ModalRoute.of(context)?.isCurrent ?? true) setState(() => _outline = true);
    });
    // Cubits may not change while the tree builds.
    scheduleMicrotask(() {
      if (mounted) context.read<OpenFilesCubit>(_folder).open(_first);
    });
  }

  @override
  void didUpdateWidget(LiveP8Screen old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path || old.root != widget.root || old.line != widget.line) {
      _path = _first;
      _line = widget.line;
      scheduleMicrotask(() {
        if (mounted) context.read<OpenFilesCubit>(_folder).open(_first);
      });
    }
  }

  List<String> _tabs(OpenFiles open) =>
      open.paths.contains(_path) ? open.paths : [...open.paths, _path];

  void _select(String path) {
    if (path == _path) return;
    context.read<OpenFilesCubit>(_folder).select(path);
    setState(() {
      _path = path;
      _line = null;
      _outline = false;
    });
  }

  String get _back => widget.filesRoute ?? PcRoutes.files(widget.computerId);

  /// Back arrow / system back: asks first when the file has unsaved edits.
  Future<void> _leave() async {
    final docs = context.read<EditorDocs>(widget.computerId);
    final dirty = [for (final p in _tabs(context.read<OpenFilesCubit>(_folder).state)) if (docs.isDirty(p)) p];
    for (final p in dirty) {
      if (p != _path) _select(p);
      final ok = await EditorActions(context.deps, DocKey(widget.computerId, p), root: widget.root).confirmClose(context);
      if (!ok || !mounted) return;
    }
    if (mounted) pcBack(context, _back);
  }

  /// ✕ on a tab, or ⋮ Close file.
  Future<void> _closeFile(String path) async {
    // One with unsaved edits is shown first, so it is clear what is asked.
    if (context.read<EditorDocs>(widget.computerId).isDirty(path)) _select(path);
    final ok = await EditorActions(context.deps, DocKey(widget.computerId, path), root: widget.root).confirmClose(context);
    if (!ok || !mounted) return;
    final files = context.read<OpenFilesCubit>(_folder);
    files.closeFile(path);
    final next = context.read<OpenFilesCubit>(_folder).state;
    if (next.paths.isEmpty) {
      pcBack(context, _back);
      return;
    }
    if (path != _path) return;
    setState(() {
      _path = next.active ?? next.paths.last;
      _line = null;
      _outline = false;
    });
  }

  Future<void> _save(EditorSession session) async {
    final docs = context.read<EditorDocs>(widget.computerId);
    if (!docs.isDirty(_path)) {
      session.setEditing(false);
      return;
    }
    final ok = await _actions.save(context);
    if (ok && mounted) session.setEditing(false);
  }

  void _menu(BuildContext context, EditorSession session, {required bool viewOnly}) {
    final a = _actions;
    final settings = this.context.read<EditorSettingsCubit>().state;
    final previewOn = session.preview(byDefault: settings.markdownPreview);
    final ready = this.context.read<EditorDocs>(widget.computerId)[_path]?.ready ?? false;
    final image = isImageFile(_path);
    final top = MediaQuery.paddingOf(context).top + PdSize.appBar;
    showPdMenu(
      context,
      top: top,
      entries: [
        if (ready && !image) ...[
          PdMenuEntry.item(
            icon: PdIcons.search,
            label: EditorTexts.find,
            onTap: () {
              if (previewOn) session.setPreview(false);
              session.toggleFind();
            },
          ),
          PdMenuEntry.item(
            icon: PdIcons.hash,
            label: EditorTexts.goToLine,
            onTap: () {
              if (previewOn) session.setPreview(false);
              session.toggleGoToLine();
            },
          ),
          PdMenuEntry.item(
            icon: PdIcons.diff,
            label: EditorTexts.changes,
            onTap: () {
              if (previewOn) session.setPreview(false);
              session.toggleChanges();
            },
          ),
          if (hasPreview(_path))
            PdMenuEntry.item(
              icon: PdIcons.file,
              label: previewOn ? EditorTexts.editSource : EditorTexts.preview,
              onTap: () => session.setPreview(!previewOn),
            ),
          if (!viewOnly)
            PdMenuEntry.item(
              icon: PdIcons.comment,
              label: EditorTexts.annotate,
              onTap: () {
                if (previewOn) session.setPreview(false);
                session.setEditing(false);
                session.toggleAnnotate();
              },
            ),
          if (a.isJson && !viewOnly) ...[
            PdMenuEntry.item(icon: PdIcons.list, label: EditorTexts.formatJson, onTap: () => a.json(format: true)),
            PdMenuEntry.item(icon: PdIcons.list, label: EditorTexts.minifyJson, onTap: () => a.json(format: false)),
          ],
          PdMenuEntry.item(icon: PdIcons.max, label: EditorTexts.zoomIn, onTap: () => a.zoom(1)),
          PdMenuEntry.item(icon: PdIcons.min, label: EditorTexts.zoomOut, onTap: () => a.zoom(-1)),
        ],
        if (opensInBrowser(_path))
          PdMenuEntry.item(
            icon: PdIcons.globe,
            label: EditorTexts.openInBrowser,
            onTap: () => openFilePage(this.context, widget.computerId, _path, root: widget.root),
          ),
        PdMenuEntry.item(icon: PdIcons.download, label: DownloadTexts.download, onTap: a.download),
        PdMenuEntry.item(icon: PdIcons.link, label: EditorTexts.copyPath, onTap: () => a.copyPath()),
        PdMenuEntry.item(icon: PdIcons.link, label: EditorTexts.copyRelativePath, onTap: () => a.copyPath(relative: true)),
        const PdMenuEntry.divider(),
        PdMenuEntry.item(icon: PdIcons.close, label: EditorTexts.closeFile, onTap: () => _closeFile(_path)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final open = context.watch<OpenFilesCubit>(_folder).state;
    final docs = context.read<EditorDocs>(widget.computerId);
    final session = context.read<EditorSession>(_key);
    final viewOnly = context.watch<EditorReadOnlyCubit>(widget.computerId).state;
    final outline = context.watch<EditorOutlineCubit>(_key).state;
    final pad = MediaQuery.paddingOf(context);
    final tabs = _tabs(open);
    final dirParts = dirPartsOf(widget.root, _path);
    final folderName = fileBaseName(widget.root);
    final pathLine = dirParts.isEmpty ? folderName : [folderName, ...dirParts].join(' › ');
    return ListenableBuilder(
      listenable: Listenable.merge([docs, session]),
      builder: (context, _) {
        final dirty = tabs.any(docs.isDirty);
        final d = docs[_path];
        // A picture, a file that is not text (W4-DEV-8) or one that failed
        // to open, e.g. gone from the computer (W4-DEV-13): nothing to
        // outline or edit, so no ☰ / ✎; ⋮ keeps Copy path and Close file.
        final textual = isTextualDoc(_path, d);
        final outlineOpen = _outline && textual;
        final editing = session.editing && !viewOnly && textual;
        return PopScope(
          // System back closes the Outline sheet first (W4-DEV-4).
          canPop: !dirty && !outlineOpen,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (outlineOpen) {
              setState(() => _outline = false);
              return;
            }
            _leave();
          },
          child: PcPage(
            content: [
              PdAppBar(
                onBack: _leave,
                title: fileBaseName(_path),
                subtitle: [PdIcons.folder, pathLine],
                actions: [
                  if (textual)
                    PdIconButton(
                      PdIcons.list,
                      key: const ValueKey('p8-outline'),
                      tooltip: Mock.outlineTitle,
                      on: _outline,
                      onPressed: () => setState(() => _outline = !_outline),
                    ),
                  // A picture, a video, an app: the ⋮ would hide what is
                  // most wanted here.
                  if (!textual)
                    PdIconButton(PdIcons.download, tooltip: DownloadTexts.download, onPressed: _actions.download),
                  if (editing || viewOnly || !textual)
                    Builder(
                      builder: (context) => PdIconButton(
                        PdIcons.more,
                        key: const ValueKey('p8-more'),
                        tooltip: EditorTexts.more,
                        onPressed: () => _menu(context, session, viewOnly: viewOnly),
                      ),
                    ),
                  if (editing)
                    PdButton.text(
                      Mock.save,
                      key: const ValueKey('editor-save'),
                      onPressed: (d?.saving ?? false) ? null : () => _save(session),
                    )
                  else if (!viewOnly && textual)
                    PdIconButton(
                      PdIcons.edit,
                      key: const ValueKey('p8-edit'),
                      tooltip: EditorTexts.edit,
                      onPressed: (d?.ready ?? false)
                          ? () {
                              if (session.annotate) session.toggleAnnotate();
                              session.setPreview(false);
                              session.setEditing(true);
                            }
                          : null,
                    ),
                ],
              ),
              PdFileTabs(
                labels: [for (final p in tabs) fileBaseName(p)],
                selected: tabs.indexOf(_path),
                onSelect: (i) => _select(tabs[i]),
                onClose: (i) => _closeFile(tabs[i]),
              ),
              Expanded(
                child: Opacity(
                  // The mockup dims the code under the open Outline sheet.
                  opacity: outlineOpen ? .45 : 1,
                  child: EditorBody(
                    key: ValueKey(_path),
                    computer: widget.computerId,
                    root: widget.root,
                    path: _path,
                    layout: EditorLayout.phone,
                    initialLine: _line,
                  ),
                ),
              ),
            ],
            overlays: [
              if (outlineOpen) ...[
                Positioned.fill(
                  top: pad.top,
                  child: PdScrim(onTap: () => setState(() => _outline = false)),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LiveOutlineSheet(
                    data: outline,
                    onSelect: (e) {
                      session.reveal(e.line);
                      setState(() => _outline = false);
                    },
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

// Tablet Files panel, live (FILE-1, FILE-2): a drop-in for `FilesPanel` in
// lib/screens/tablet_b/widgets/side_panels.dart for a live folder.
//
// Design (MK T3): "WEB-APP" header with New file / New folder / Search; the
// tree with M / U letters; new file / folder names typed inline into the
// tree (`.tree .inp`, "privacy.test.ts" being typed under src/chats).
// Folders open and close on tap and load when opened (`list_dir`, one level
// at a time); files open as tabs ([LiveFilesPanel.onOpenFile]). Not drawn
// (D-3, Tauri `nodeMenuItems` on a device): long press = Open in
// Browser (a page), Copy path, Copy
// relative path, Rename (inline), Move (folder picker), New file, New
// folder, Upload from this device, Select, Delete; a selection bar with
// Copy paths / Move / Delete. View-only devices only copy and select.
//
// Owner: W4-B (file browser).

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../../browser/data/file_site.dart' show opensInBrowser;
import '../../browser/ui/open_browser.dart' show openFilePage;
import '../../computers/ui/providers.dart' show arrivingComputerProvider, computerActionsProvider, offlineComputerProvider;
import '../../downloads/ui/download_texts.dart';
import '../../offline_copy/ui/copy_dialog.dart' show copiesOfferedProvider, showCopyDialog;
import '../../offline_copy/ui/copy_strip.dart';
import 'files_format.dart';
import 'files_port.dart';
import 'files_providers.dart';
import 'files_texts.dart';
import 'files_widgets.dart';

/// An inline name row: a new entry in [dir], or renaming [renaming].
class _Inline {
  const _Inline.create(this.dir, {required this.isDir}) : renaming = null;
  const _Inline.rename(String path, {required this.isDir}) : renaming = path, dir = '';

  final String dir;
  final bool isDir;
  final String? renaming;
}

class LiveFilesPanel extends ConsumerStatefulWidget {
  const LiveFilesPanel({
    super.key,
    required this.computerId,
    required this.root,
    this.header,
    this.activePath,
    this.onOpenFile,
    this.onSearch,
    this.onPathChanged,
  });

  final String computerId;

  /// The folder of the workspace (absolute path on the computer).
  final String root;

  /// Header text (upper-cased); defaults to the folder name.
  final String? header;

  /// Absolute path of the active file tab (its row is highlighted).
  final String? activePath;

  /// A file was tapped or created: open it as a tab (absolute path).
  final ValueChanged<String>? onOpenFile;

  /// The header's search icon (the rail Search panel, W4-D).
  final VoidCallback? onSearch;

  /// [from] was renamed / moved to [to], or deleted ([to] null): file tabs
  /// under [from] should follow (Tauri `groups.renamePath` / `closeUnder`).
  final void Function(String from, String? to)? onPathChanged;

  @override
  ConsumerState<LiveFilesPanel> createState() => _LiveFilesPanelState();
}

class _LiveFilesPanelState extends ConsumerState<LiveFilesPanel> {
  final _expanded = <String>{};
  final _flash = FilesFlash();

  /// The row last tapped: new entries go into it (folder) or next to it.
  String? _target;
  bool _targetIsDir = false;
  _Inline? _inline;
  Set<String>? _selected;

  /// The row shown from a chat, until another is tapped.
  String? _revealed;
  final _revealKey = GlobalKey();
  bool _scrolled = true;

  @override
  void initState() {
    super.initState();
    ref.listenManual(filesRevealProvider, fireImmediately: true, (_, r) {
      if (r == null || r.computer != widget.computerId || !samePath(r.root, widget.root)) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(filesRevealProvider.notifier).taken();
        setState(() {
          _revealed = _target = r.path;
          _targetIsDir = r.isDir;
          _scrolled = false;
          _expandTo(r.isDir ? r.path : parentDir(r.path));
        });
      });
    });
  }

  void _expandTo(String dir) {
    var p = dir;
    while (isUnder(p, widget.root) && !samePath(p, widget.root)) {
      _expanded.add(trimSep(p));
      p = parentDir(p);
    }
  }

  FilesRoot get _project => FilesRoot(widget.computerId, widget.root);
  FilesFlows get _flows => FilesFlows(ref, _project, _flash);

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  FilesDir _at(String dir) => FilesDir(widget.computerId, widget.root, dir);

  /// `selectedDir`: the selected folder, the selected file's folder, or the root.
  String get _targetDir {
    final t = _target;
    if (t == null || !isUnder(t, widget.root)) return widget.root;
    return _targetIsDir ? t : parentDir(t);
  }

  void _startNew(bool isDir, [String? dir]) {
    final d = dir ?? _targetDir;
    setState(() {
      // Open the folders on the way so the input shows.
      _expandTo(d);
      _inline = _Inline.create(d, isDir: isDir);
    });
  }

  void _tap(BrowserEntry e) {
    if (_selected != null) return _toggle(e.path);
    setState(() {
      _revealed = null;
      _target = e.path;
      _targetIsDir = e.isDir;
      if (e.isDir) {
        final k = trimSep(e.path);
        _expanded.contains(k) ? _expanded.remove(k) : _expanded.add(k);
      }
    });
    if (!e.isDir) widget.onOpenFile?.call(e.path);
  }

  void _toggle(String path) {
    final s = {...?_selected};
    s.contains(path) ? s.remove(path) : s.add(path);
    setState(() => _selected = s.isEmpty ? null : s);
  }

  Future<void> _commit(_Inline inline, String name) async {
    setState(() => _inline = null);
    if (name.trim().isEmpty) return;
    final renaming = inline.renaming;
    if (renaming != null) {
      final to = await _flows.renameTo(renaming, name);
      if (to != null) {
        widget.onPathChanged?.call(renaming, to);
        if (mounted && _target != null && samePath(_target!, renaming)) setState(() => _target = to);
      }
      return;
    }
    final path = await _flows.create(inline.dir, name, isDir: inline.isDir);
    if (path == null || !mounted) return;
    setState(() {
      _target = path;
      _targetIsDir = inline.isDir;
    });
    if (!inline.isDir) widget.onOpenFile?.call(path);
  }

  Future<void> _move(List<String> paths) async {
    final before = topLevel(paths);
    final dest = await showFilesMovePicker(context, project: _project, paths: paths);
    if (dest == null) return;
    final r = await ref.read(filesOpsProvider(_project)).move(paths, dest);
    _flash.show(r.message);
    for (final from in before) {
      final to = joinPath(dest, baseName(from));
      if (r.paths.any((p) => samePath(p, to))) widget.onPathChanged?.call(from, to);
    }
    if (mounted && r.paths.isNotEmpty) setState(() => _selected = null);
  }

  Future<void> _delete(List<String> paths) async {
    if (!await confirmFilesDelete(context, paths)) return;
    final r = await ref.read(filesOpsProvider(_project)).delete(paths);
    _flash.show(r.message);
    for (final p in r.paths) {
      widget.onPathChanged?.call(p, null);
    }
    if (mounted) setState(() => _selected = null);
  }

  void _menu(BrowserEntry e, Offset at, bool viewOnly) {
    if (_selected != null) return _toggle(e.path);
    setState(() {
      _target = e.path;
      _targetIsDir = e.isDir;
    });
    final dir = e.isDir ? e.path : parentDir(e.path);
    showFilesMenuAt(context, at, [
      if (!e.isDir && opensInBrowser(e.path))
        PdMenuEntry.item(
          icon: PdIcons.globe,
          label: BrowserTexts.openInBrowser,
          onTap: () => openFilePage(context, ref, widget.computerId, e.path, root: widget.root),
        ),
      if (!e.isDir)
        PdMenuEntry.item(icon: PdIcons.download, label: DownloadTexts.downloadOf(e.size), onTap: () => _flows.download([e.path])),
      PdMenuEntry.item(icon: PdIcons.link, label: BrowserTexts.copyPath, onTap: () => unawaited(_flows.copyPaths([e.path]))),
      PdMenuEntry.item(
        icon: PdIcons.link,
        label: BrowserTexts.copyRelativePath,
        onTap: () => unawaited(_flows.copyPaths([e.path], relative: true)),
      ),
      if (!viewOnly) ...[
        const PdMenuEntry.divider(),
        PdMenuEntry.item(
          icon: PdIcons.edit,
          label: BrowserTexts.rename,
          onTap: () => setState(() => _inline = _Inline.rename(e.path, isDir: e.isDir)),
        ),
        PdMenuEntry.item(icon: PdIcons.folder, label: BrowserTexts.move, onTap: () => unawaited(_move([e.path]))),
        PdMenuEntry.item(icon: PdIcons.newfile, label: BrowserTexts.newFile, onTap: () => _startNew(false, dir)),
        PdMenuEntry.item(icon: PdIcons.newfolder, label: BrowserTexts.newFolder, onTap: () => _startNew(true, dir)),
        PdMenuEntry.item(icon: PdIcons.upload, label: BrowserTexts.uploadFromDevice, onTap: () => unawaited(_flows.upload(dir))),
      ],
      const PdMenuEntry.divider(),
      PdMenuEntry.item(icon: PdIcons.check, label: BrowserTexts.select, onTap: () => setState(() => _selected = {e.path})),
      if (!viewOnly)
        PdMenuEntry.item(icon: PdIcons.close, label: BrowserTexts.delete, danger: true, onTap: () => unawaited(_delete([e.path]))),
    ]);
  }

  Future<void> _refreshAll() async {
    final dirs = [widget.root, ..._expanded];
    await Future.wait([
      for (final d in dirs) ref.read(filesFolderProvider(_at(d)).notifier).refresh(),
      ref.read(filesGitProvider(_project).notifier).refresh(),
    ]);
  }

  /// The rows of folder [dir] at [depth], recursing into open folders.
  void _rows(String dir, int depth, GitSnapshot? git, bool viewOnly, List<Widget> out) {
    final view = ref.watch(filesFolderProvider(_at(dir)));
    final inline = _inline;
    if (inline != null && inline.renaming == null && samePath(inline.dir, dir)) {
      out.add(_InlineNameRow(
        key: ValueKey('files-inline-new-$dir'),
        depth: depth,
        isDir: inline.isDir,
        onDone: (name) => _commit(inline, name),
      ));
    }
    if (view.error != null && depth > 0) {
      out.add(_TreeNote(view.error!, depth: depth));
      return;
    }
    for (final e in view.entries) {
      if (inline != null && inline.renaming != null && samePath(inline.renaming!, e.path)) {
        out.add(_InlineNameRow(
          key: ValueKey('files-inline-rename-${e.path}'),
          depth: depth,
          isDir: e.isDir,
          initial: e.name,
          onDone: (name) => _commit(inline, name),
        ));
      } else {
        final picked = _selected?.contains(e.path) ?? false;
        final active = !e.isDir && widget.activePath != null && samePath(e.path, widget.activePath!);
        final revealed = _revealed != null && samePath(e.path, _revealed!);
        if (revealed && !_scrolled) {
          _scrolled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final row = _revealKey.currentContext;
            if (row != null) unawaited(Scrollable.ensureVisible(row, alignment: .3));
          });
        }
        out.add(GestureDetector(
          key: ValueKey('files-row-${e.path}'),
          onLongPressStart: (d) => _menu(e, d.globalPosition, viewOnly),
          child: PdTreeRow(
            key: revealed ? _revealKey : null,
            label: e.name,
            depth: depth,
            isDir: e.isDir,
            git: markOf(git, e),
            selected: picked || active || revealed,
            onTap: () => _tap(e),
          ),
        ));
      }
      if (e.isDir && _expanded.contains(trimSep(e.path))) _rows(e.path, depth + 1, git, viewOnly, out);
    }
    if (view.truncated) out.add(_TreeNote(BrowserTexts.truncated, depth: depth));
  }

  Widget _selectionBar(bool viewOnly) {
    final picked = _selected!.toList();
    // The rows around a picked one say whether it is a file.
    final files = [
      for (final p in picked)
        if (ref.read(filesFolderProvider(_at(parentDir(p)))).entries.any((e) => e.path == p && !e.isDir)) p,
    ];
    return Container(
      height: 48,
      padding: const EdgeInsets.only(left: PdSpace.s14, right: PdSpace.s4),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: PdColors.border))),
      child: Row(
        children: [
          Expanded(child: Text(BrowserTexts.selected(picked.length), style: PdText.where.copyWith(color: PdColors.text))),
          PdIconButton(
            PdIcons.download,
            size: 36,
            iconSize: 19,
            tooltip: DownloadTexts.download,
            onPressed: files.isEmpty
                ? null
                : () {
                    _flows.download(files);
                    setState(() => _selected = null);
                  },
          ),
          PdIconButton(
            PdIcons.link,
            size: 36,
            iconSize: 19,
            tooltip: BrowserTexts.copyPaths,
            onPressed: picked.isEmpty ? null : () => unawaited(_flows.copyPaths(picked)),
          ),
          if (!viewOnly) ...[
            PdIconButton(
              PdIcons.folder,
              size: 36,
              iconSize: 19,
              tooltip: BrowserTexts.move,
              onPressed: picked.isEmpty ? null : () => unawaited(_move(picked)),
            ),
            PdIconButton(
              Icons.delete_outline,
              size: 36,
              iconSize: 19,
              tooltip: BrowserTexts.delete,
              onPressed: picked.isEmpty ? null : () => unawaited(_delete(picked)),
            ),
          ],
          PdIconButton(
            PdIcons.close,
            size: 36,
            iconSize: 19,
            tooltip: BrowserTexts.cancel,
            onPressed: () => setState(() => _selected = null),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final link = ref.watch(filesLinkStateProvider(widget.computerId));
    final git = ref.watch(filesGitProvider(_project)).git;
    final root = ref.watch(filesFolderProvider(_at(widget.root)));
    // Offline: only to look at.
    final viewOnly = link.viewOnly || !link.online;
    final offline = ref.watch(offlineComputerProvider(widget.computerId));

    final arriving = ref.watch(arrivingComputerProvider(widget.computerId));

    final Widget tree;
    if (root.error != null) {
      tree = _PanelMessage(root.error!, onRetry: () => unawaited(_refreshAll()));
    } else if (!root.loaded) {
      tree = link.online
          ? const _PanelMessage(BrowserTexts.loading)
          : _PanelMessage(BrowserError.offline.text, onRetry: () => unawaited(_refreshAll()));
    } else {
      final rows = <Widget>[];
      _rows(widget.root, 0, git, viewOnly, rows);
      tree = RefreshIndicator(
        color: PdColors.primary,
        backgroundColor: PdColors.high,
        onRefresh: _refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: PdSpace.s24),
          children: [
            if (rows.isEmpty)
              const _PanelMessage(BrowserTexts.emptyFolder)
            else
              PdTree(children: rows),
          ],
        ),
      );
    }

    return PcSheetSurface(
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PdPanelHeader(
                widget.header ?? baseName(widget.root),
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
                actions: [
                  if (!viewOnly && link.online) ...[
                    (PdIcons.newfile, () => _startNew(false)),
                    (PdIcons.newfolder, () => _startNew(true)),
                  ],
                  if (ref.watch(copiesOfferedProvider)) (PdIcons.offlineCopy, () => showCopyDialog(context, _project)),
                  (PdIcons.search, widget.onSearch),
                ],
              ),
              CopyStrip(_project),
              if (offline != null)
                PdOfflineBar(
                  offline.line(shown: 'Last updated', at: root.at),
                  onReconnect: () => ref.read(computerActionsProvider).retry(widget.computerId),
                  busy: arriving,
                ),
              Expanded(
                child: PdFetchLine(offline == null && root.loaded && (root.loading || arriving), child: tree),
              ),
              if (_selected != null) _selectionBar(viewOnly),
            ],
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: _selected != null ? 56 : 12,
            child: FilesFlashView(flash: _flash),
          ),
        ],
      ),
    );
  }
}

/// `.tree .inp`: the inline name input (new entry or rename). Enter or
/// leaving the field commits; Escape (or leaving it empty) cancels.
class _InlineNameRow extends StatefulWidget {
  const _InlineNameRow({super.key, required this.depth, required this.isDir, required this.onDone, this.initial = ''});

  final int depth;
  final bool isDir;
  final String initial;

  /// Called once with the typed name ('' = cancelled).
  final ValueChanged<String> onDone;

  @override
  State<_InlineNameRow> createState() => _InlineNameRowState();
}

class _InlineNameRowState extends State<_InlineNameRow> {
  late final _ctl = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.lastIndexOf('.') > 0 ? widget.initial.lastIndexOf('.') : widget.initial.length,
    );
  late final _focus = FocusNode(onKeyEvent: _key);
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish(_ctl.text);
    });
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
      _finish('');
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _finish(String name) {
    if (_done || !mounted) return;
    _done = true;
    // Renaming to the same name changes nothing.
    widget.onDone(name.trim() == widget.initial ? '' : name);
  }

  @override
  void dispose() {
    _done = true;
    _ctl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    height: 34,
    margin: EdgeInsets.fromLTRB(4 + widget.depth * 18.0, 2, 8, 2),
    padding: const EdgeInsets.only(left: PdSpace.s8, right: PdSpace.s8),
    decoration: BoxDecoration(
      color: PdColors.bg,
      border: Border.all(color: PdColors.primary, width: 2),
      borderRadius: BorderRadius.circular(PdRadius.r8),
    ),
    child: Row(
      children: [
        Icon(
          widget.isDir ? PdIcons.folder : PdIcons.file,
          size: 18,
          color: widget.isDir ? PdColors.folderIcon : PdColors.muted,
        ),
        const SizedBox(width: PdSpace.s8),
        Expanded(
          child: TextField(
            key: const ValueKey('files-inline-field'),
            controller: _ctl,
            focusNode: _focus,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            style: PdText.tree,
            cursorColor: PdColors.primary,
            cursorWidth: 1.5,
            onSubmitted: _finish,
            decoration: InputDecoration.collapsed(
              hintText: widget.isDir ? BrowserTexts.newFolderHint : BrowserTexts.newFileHint,
              hintStyle: PdText.tree.copyWith(color: PdColors.faint),
            ),
          ),
        ),
      ],
    ),
  );
}

class _TreeNote extends StatelessWidget {
  const _TreeNote(this.text, {required this.depth});

  final String text;
  final int depth;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(10 + depth * 18.0, 6, 8, 6),
    child: Text(text, style: PdText.small),
  );
}

class _PanelMessage extends StatelessWidget {
  const _PanelMessage(this.text, {this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: PdText.small.copyWith(height: PdLineHeight.preview)),
        if (onRetry != null) ...[
          const SizedBox(height: PdSpace.s8),
          PdButton(BrowserTexts.tryAgain, size: PdButtonSize.small, onPressed: onRetry),
        ],
      ],
    ),
  );
}

/// Opens a [PdMenu] at the global point [at] (a long press), kept on screen.
Future<void> showFilesMenuAt(BuildContext context, Offset at, List<PdMenuEntry> entries) {
  final size = MediaQuery.sizeOf(context);
  final items = entries.where((e) => !e.divider).length;
  final dividers = entries.length - items;
  final height = 12 + items * PdSize.menuItem + dividers * 13;
  final left = math.max(8.0, math.min(at.dx, size.width - PdSize.menuWidth - 8));
  final top = math.max(8.0, math.min(at.dy, size.height - height - 8));
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close menu',
    barrierColor: const Color(0x00000000),
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (ctx, _, _) => Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          child: PdMenu(entries: entries, onItemTap: () => Navigator.of(ctx).pop()),
        ),
      ],
    ),
    transitionBuilder: (ctx, anim, _, child) => FadeTransition(opacity: anim, child: child),
  );
}

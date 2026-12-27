// P7c · Files, live (FILE-1, FILE-2). A drop-in for
// lib/screens/phone_c/p7c.dart: same layout and components (the golden look
// is kept), fed by the files providers instead of the mock.
//
// Design (MK P7c): app bar folder + "computer · branch", breadcrumb (tap a
// part to go up), folder rows "6 items", file rows "4.1 KB · 14:01", git M /
// U letters; tap a folder = open it, a file = editor (P8); long press =
// Rename / Move / Copy path / Delete; + = Upload from phone / New folder /
// New file. Not drawn (D-3, Tauri behaviour): Select (multi-select with
// Copy paths / Move / Delete), the name prompt, the delete confirm, the move
// folder picker, the flash line, loading / error / empty / offline text.
// View-only devices get no write action (no +, Copy path and Select only).
//
// Owner: W4-B (file browser).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../screens/phone_c/widgets/common.dart' show PcPage, PcTap, PcSurface, pcBack, PcRoutes;
import '../../../ui/chrome/chrome.dart';
import '../../browser/data/file_site.dart' show opensInBrowser;
import '../../browser/ui/open_browser.dart' show openFilePage;
import '../../computers/ui/providers.dart' show arrivingComputerProvider, computerActionsProvider, offlineComputerProvider;
import '../../downloads/ui/download_texts.dart';
import '../../offline_copy/data/offline_copies.dart' show offlineCopyProvider;
import '../../offline_copy/ui/copy_dialog.dart' show copiesOfferedProvider, showCopyDialog;
import '../../offline_copy/ui/copy_strip.dart';
import '../../offline_copy/ui/copy_texts.dart';
import 'files_format.dart';
import 'files_port.dart';
import 'files_providers.dart';
import 'files_texts.dart';
import 'files_widgets.dart';

class P7cLiveScreen extends ConsumerStatefulWidget {
  const P7cLiveScreen({super.key, required this.computerId, required this.root, this.path = '', this.show = ''});

  final String computerId;

  /// The project folder (absolute path on the computer).
  final String root;

  /// The folder shown, relative to [root] ('' = the project folder).
  final String path;

  /// A file in that folder to mark and scroll to (a path tapped in a chat).
  final String show;

  @override
  ConsumerState<P7cLiveScreen> createState() => _P7cLiveScreenState();
}

class _P7cLiveScreenState extends ConsumerState<P7cLiveScreen> {
  bool _menuOpen = false;

  /// The folder shown when there is no router to push a page (tests).
  late String _rel = relParts(widget.path).join('/');
  final _flash = FilesFlash();

  /// Multi-select: null = off.
  Set<String>? _selected;

  @override
  void didUpdateWidget(P7cLiveScreen old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path || old.root != widget.root) _rel = relParts(widget.path).join('/');
    if (old.path != widget.path || old.root != widget.root || old.show != widget.show) {
      _shown = _toShow;
      _scrolled = false;
    }
  }

  final _scroll = ScrollController();
  late String _shown = _toShow;
  bool _scrolled = false;

  /// [P7cLiveScreen.show] in full; '' = none.
  String get _toShow => widget.show.isEmpty ? '' : joinPath(_dir, widget.show);

  /// Brings the marked row on screen, once.
  void _scrollTo(List<BrowserEntry> entries) {
    final i = _scrolled || _shown.isEmpty ? -1 : entries.indexWhere((e) => samePath(e.path, _shown));
    if (i < 0) return;
    _scrolled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final p = _scroll.position;
      final top = i * PdSize.fileRow;
      if (top + PdSize.fileRow <= p.viewportDimension - 96) return;
      p.jumpTo((top - p.viewportDimension / 3).clamp(0, p.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _flash.dispose();
    super.dispose();
  }

  FilesRoot get _project => FilesRoot(widget.computerId, widget.root);
  List<String> get _parts => relParts(_rel);
  String get _dir => _rel.isEmpty ? widget.root : joinPath(widget.root, _rel);
  FilesDir get _at => FilesDir(widget.computerId, widget.root, _dir);
  FilesFlows get _flows => FilesFlows(ref, _project, _flash);
  FilesNav get _nav => ref.read(filesNavProvider);

  void _goTo(String rel) {
    final dir = rel.isEmpty ? widget.root : joinPath(widget.root, rel);
    if (_nav.openFolder(context, FilesDir(widget.computerId, widget.root, dir))) return;
    setState(() {
      _rel = rel;
      _selected = null;
    });
  }

  void _openCrumb(int i) {
    if (i == _parts.length) return;
    _goTo(_parts.take(i).join('/'));
  }

  void _openEntry(BrowserEntry e) {
    if (_selected != null) return _toggle(e.path);
    if (e.isDir) {
      _goTo(relativeTo(widget.root, e.path));
    } else {
      _nav.openFile(context, _project, e.path);
    }
  }

  void _toggle(String path) {
    final s = {...?_selected};
    s.contains(path) ? s.remove(path) : s.add(path);
    setState(() => _selected = s.isEmpty ? null : s);
  }

  void _entryActions(BrowserEntry e, bool viewOnly) {
    if (_selected != null) return _toggle(e.path);
    void run(BuildContext ctx, Future<void> Function() action) {
      Navigator.of(ctx).pop();
      unawaited(action());
    }

    showPdSheet<void>(
      context,
      (ctx) => PcSurface(
        child: PdSheet(
          title: e.name,
          children: filesEntrySheetRows(
            viewOnly: viewOnly,
            size: e.size,
            onBrowser: e.isDir || !opensInBrowser(e.path)
                ? null
                : () => run(ctx, () async => openFilePage(context, ref, widget.computerId, e.path, root: widget.root)),
            onDownload: e.isDir ? null : () => run(ctx, () async => _flows.download([e.path])),
            onRename: () => run(ctx, () async => _flows.rename(context, e.path)),
            onMove: () => run(ctx, () async => _flows.move(context, [e.path])),
            onCopyPath: () => run(ctx, () => _flows.copyPaths([e.path])),
            onSelect: () => run(ctx, () async => setState(() => _selected = {e.path})),
            onDelete: () => run(ctx, () async => _flows.delete(context, [e.path])),
          ),
        ),
      ),
    );
  }

  void _more(List<BrowserEntry> entries) {
    final pad = MediaQuery.paddingOf(context);
    showPdMenu(
      context,
      right: 10,
      top: pad.top + 46,
      entries: [
        PdMenuEntry.item(
          icon: PdIcons.history,
          label: BrowserTexts.refresh,
          onTap: () => unawaited(_refresh()),
        ),
        if (entries.isNotEmpty)
          PdMenuEntry.item(icon: PdIcons.check, label: BrowserTexts.select, onTap: () => setState(() => _selected = {})),
        PdMenuEntry.item(icon: PdIcons.link, label: BrowserTexts.copyPath, onTap: () => unawaited(_flows.copyPaths([_dir]))),
        if (ref.read(copiesOfferedProvider))
          PdMenuEntry.item(
            icon: PdIcons.offlineCopy,
            label: ref.read(offlineCopyProvider(_project)) == null ? CopyTexts.title : CopyTexts.titleOn,
            onTap: () => WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) showCopyDialog(context, _project);
            }),
          ),
      ],
    );
  }

  Future<void> _refresh() => Future.wait([
    ref.read(filesFolderProvider(_at).notifier).refresh(),
    ref.read(filesGitProvider(_project).notifier).refresh(),
  ]);

  Future<void> _fab(String id) async {
    setState(() => _menuOpen = false);
    switch (id) {
      case 'upload':
        await _flows.upload(_dir);
      case 'newfolder':
        await _flows.newEntry(context, _dir, isDir: true);
      case 'newfile':
        final path = await _flows.newEntry(context, _dir, isDir: false);
        // A new file is there to be written (Tauri opens it in the editor).
        if (path != null && mounted) _nav.openFile(context, _project, path);
    }
  }

  PdAppBar _selectionBar(bool viewOnly, List<BrowserEntry> entries) {
    final picked = _selected!.toList();
    final files = [
      for (final e in entries)
        if (!e.isDir && picked.contains(e.path)) e.path,
    ];
    return PdAppBar(
      onBack: () => setState(() => _selected = null),
      title: BrowserTexts.selected(picked.length),
      actions: [
        PdIconButton(
          PdIcons.download,
          tooltip: DownloadTexts.download,
          // Folders are left out, so not while only folders are picked.
          onPressed: files.isEmpty
              ? null
              : () {
                  _flows.download(files);
                  setState(() => _selected = null);
                },
        ),
        PdIconButton(
          PdIcons.link,
          tooltip: BrowserTexts.copyPaths,
          onPressed: picked.isEmpty ? null : () => unawaited(_flows.copyPaths(picked)),
        ),
        if (!viewOnly) ...[
          PdIconButton(
            PdIcons.folder,
            tooltip: BrowserTexts.move,
            onPressed: picked.isEmpty
                ? null
                : () async {
                    if (await _flows.move(context, picked) && mounted) setState(() => _selected = null);
                  },
          ),
          PdIconButton(
            Icons.delete_outline,
            tooltip: BrowserTexts.delete,
            onPressed: picked.isEmpty
                ? null
                : () async {
                    if (await _flows.delete(context, picked) && mounted) setState(() => _selected = null);
                  },
          ),
        ],
      ],
    );
  }

  Widget _message(String text, {VoidCallback? retry}) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: PdText.where, textAlign: TextAlign.center),
        if (retry != null) ...[
          const SizedBox(height: PdSpace.s12),
          PdButton(BrowserTexts.tryAgain, size: PdButtonSize.small, onPressed: retry),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(filesFolderProvider(_at));
    final git = ref.watch(filesGitProvider(_project));
    final link = ref.watch(filesLinkStateProvider(widget.computerId));
    final computerName = ref.watch(filesComputerNameProvider(widget.computerId));
    final now = ref.watch(browserNowProvider)();
    final nav = ref.watch(filesNavProvider);
    // Offline: only to look at.
    final viewOnly = link.viewOnly || !link.online;
    final offline = ref.watch(offlineComputerProvider(widget.computerId));
    final pad = MediaQuery.paddingOf(context);
    // .fab.x / .fabmenu bottoms are measured from the screen bottom, which
    // includes the 18px gesture bar in the mockup.
    final bottom = pad.bottom - PdSize.gestureBar;
    final rootName = baseName(widget.root);
    final branch = git.branch;
    final selecting = _selected != null;
    final entries = view.entries;
    void retry() => unawaited(ref.read(filesFolderProvider(_at).notifier).refresh());

    final arriving = ref.watch(arrivingComputerProvider(widget.computerId));

    final Widget body;
    if (view.error != null) {
      body = _message(view.error!, retry: retry);
    } else if (!view.loaded) {
      body = link.online ? _message(BrowserTexts.loading) : _message(BrowserError.offline.text, retry: retry);
    } else if (entries.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.all(24),
        child: Text(BrowserTexts.emptyFolder, style: PdText.where, textAlign: TextAlign.center),
      );
    } else {
      _scrollTo(entries);
      body = RefreshIndicator(
        color: PdColors.primary,
        backgroundColor: PdColors.high,
        onRefresh: _refresh,
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.only(bottom: 96),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            for (final e in entries)
              _Selected(
                selected: _selected?.contains(e.path) ?? (_shown.isNotEmpty && samePath(e.path, _shown)),
                child: PcTap(
                  key: ValueKey('p7c-entry-${e.path}'),
                  onTap: () => _openEntry(e),
                  onLongPress: () => _entryActions(e, viewOnly),
                  child: PdFileRow(name: e.name, isDir: e.isDir, meta: entryMeta(e, now), git: markOf(git.git, e)),
                ),
              ),
            if (view.truncated)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(BrowserTexts.truncated, style: PdText.small),
              ),
          ],
        ),
      );
    }

    final page = PcPage(
      content: [
        if (selecting)
          _selectionBar(viewOnly, entries)
        else
          PdAppBar(
            onBack: () => pcBack(context, PcRoutes.computer(widget.computerId)),
            title: rootName,
            subtitle: [
              PdIcons.pc,
              branch != null ? '$computerName ·' : computerName,
              if (branch != null) ...[PdIcons.branch, branch],
            ],
            actions: [
              PdIconButton(
                PdIcons.search,
                tooltip: BrowserTexts.search,
                onPressed: nav.search == null ? null : () => nav.search!(context, _at),
              ),
              PdIconButton(PdIcons.more, tooltip: BrowserTexts.more, onPressed: () => _more(entries)),
            ],
          ),
        PdBreadcrumb(parts: [rootName, ..._parts], onTap: selecting ? null : _openCrumb),
        CopyStrip(_project),
        if (offline != null)
          PdOfflineBar(
            offline.line(shown: 'Last updated', at: view.at),
            onReconnect: () => ref.read(computerActionsProvider).retry(widget.computerId),
            busy: arriving,
          ),
        Expanded(
          child: PdFetchLine(offline == null && view.loaded && (view.loading || arriving), child: body),
        ),
      ],
      overlays: [
        if (_menuOpen)
          PdScrim(color: PdColors.scrimLight, onTap: () => setState(() => _menuOpen = false)),
        if (_menuOpen)
          Positioned(
            right: 16,
            bottom: 96 + bottom,
            child: PdFabMenu(
              items: [
                for (final (label, icon) in BrowserTexts.fabMenu)
                  PdFabMenuItem(icon: PdIcons.byId[icon]!, label: label, onTap: () => unawaited(_fab(icon))),
              ],
            ),
          ),
        if (!viewOnly && !selecting && link.online)
          Positioned(
            right: 16,
            bottom: 28 + bottom,
            child: _menuOpen
                ? PdFabIcon(icon: PdIcons.close, onPressed: () => setState(() => _menuOpen = false))
                : PdFabIcon(
                    key: const ValueKey('p7c-fab'),
                    icon: PdIcons.plus,
                    background: PdColors.pc,
                    foreground: PdColors.onPc,
                    onPressed: () => setState(() => _menuOpen = true),
                  ),
          ),
        Positioned(left: 16, right: 16, bottom: 100 + bottom, child: FilesFlashView(flash: _flash)),
      ],
    );
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selecting) setState(() => _selected = null);
      },
      child: page,
    );
  }
}

/// A picked row: the tonal `.sel` background behind the normal row.
class _Selected extends StatelessWidget {
  const _Selected({required this.selected, required this.child});

  final bool selected;
  final Widget child;

  @override
  Widget build(BuildContext context) => selected ? ColoredBox(color: PdColors.sc, child: child) : child;
}

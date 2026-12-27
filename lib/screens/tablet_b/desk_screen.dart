// Desk (/t/desk): the tabs are the sessions and files the person put there,
// from any folder of any computer (state: features/sessions/ui/tablet/desk.dart).
//
// - A folder on the bar opens a row with its sessions; a tap on one puts it on
//   the Desk or takes it off. Touching the content closes the row.
// - ✕ only takes the tab off: the session keeps running.
// - Files, Search, Meters and Outline are about the tab in front of the panel
//   used last. Files and Search can be pinned to one folder; Meters lists
//   every computer on the Desk.
// - A tab whose computer is away stays, with what this device kept.
//
// The query says what to open ([Routes.tDesk]); once done it is dropped.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/icons.dart';
import '../../app/router.dart';
import '../../app/shell/tablet_shell.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/providers.dart' show TabletPanel, tabletLayoutProvider;
import '../../data/models.dart';
import '../../data/sync/chat_sync.dart' show ChatRef;
import '../../features/alerts/ui/on_screen_session.dart' show OnScreenSessionsReporter;
import '../../features/browser/ui/open_browser.dart' show openBrowser;
import '../../features/computers/data/computer_color.dart';
import '../../features/computers/ui/providers.dart' show computerViewProvider, computerViewsProvider;
import '../../features/editor/editor.dart';
import '../../features/files/data/files_repo.dart' show FsWatch;
import '../../features/files/data/providers.dart' show filesRepoProvider;
import '../../features/files/ui/files_panel_live.dart';
import '../../features/files/ui/files_format.dart' show samePath;
import '../../features/files/ui/files_providers.dart' show filesRevealProvider;
import '../../features/meters/meters.dart' show LiveMetersPanel, computerGlanceProvider;
import '../../features/search/search.dart' show FoldersSearchPanel, LiveSearchPanel, SearchFolder, SearchPanelMode, showQuickOpen;
import '../../features/sessions/data/sessions.dart';
import '../../features/sessions/ui/tablet/desk.dart';
import '../../features/sessions/ui/tablet/new_session_dialog.dart';
import '../../features/sessions/ui/tablet/tablet_sessions.dart';
import '../../features/sessions/ui/tablet/tablet_texts.dart';
import '../../features/terminal/terminal.dart' show TabletTerminalPane;
import '../../ui/chat/chat.dart' show LiveChatBody, chatMetaProvider;
import '../../ui/chrome/chrome.dart';
import 'mock_extra.dart' show WsMock;
import 'widgets/pane_layout.dart';
import 'widgets/resize_handle.dart';

abstract final class DeskTexts {
  static const empty = 'Your desk is empty';
  static const emptyHint = 'Tap a folder above, then pick sessions and files from any computer.';
  static const emptyHintNoBar = 'Tap Show bar, then pick sessions and files from any computer.';
  static const emptyRight = 'Drag a tab here, or pick one above.';
  static const files = 'Files…';
  static const noSessions = 'No sessions in this folder.';
  static const openFile = 'Open file';
  static const noFolder = 'Tap a folder above first.';
  static const offline = 'Offline';
  static const pin = 'Stay on this folder';
  static const unpin = 'Follow the tab in front';
  static String onDesk(int n, int of) => '$n of $of on desk';
  static String gone(String computer) => 'This session is not open on $computer any more.';
  static const forgotten = 'This computer is not on this device any more.';
  static const openAgain = 'Open it again';
  static const newTerminal = 'Open a new terminal';
  static const searchIn = ['This folder', 'On desk', 'All'];
  static const nothingOnDesk = 'No folder is on your desk yet.';
  static const noFolders = 'No folder is open.';
  static const takeOff = 'Take it off the desk';
}

/// Where the Desk's Search looks, as [DeskTexts.searchIn].
enum _SearchIn { folder, desk, all }

class DeskScreen extends ConsumerStatefulWidget {
  const DeskScreen({super.key, this.folder, this.sessionId, this.file, this.line, this.panel, this.query});

  /// The folder of [sessionId] or [file]; alone, its sessions are shown.
  final FolderKey? folder;
  final String? sessionId;
  final String? file;
  final int? line;

  /// As on [Routes.tFolderOf].
  final String? panel;
  final String? query;

  @override
  ConsumerState<DeskScreen> createState() => _DeskScreenState();
}

class _DeskScreenState extends ConsumerState<DeskScreen> {
  /// The folder whose sessions are shown under the bar.
  FolderKey? _tray;

  /// Files and Search stay on this folder.
  FolderKey? _pin;
  double _fraction = .5;
  final _sideWidth = <TabletPanel, double>{};
  SearchPanelMode _searchMode = SearchPanelMode.contents;
  _SearchIn _searchIn = _SearchIn.folder;
  final _searchText = TextEditingController();
  int _searchGen = 0;

  /// The tab being dragged: its panel and key.
  (int, String)? _dragged;

  final _watches = <FolderKey, FsWatch>{};
  FolderKey? _newest;

  /// As the desktop's WATCH_PER_DEVICE.
  static const _maxWatches = 8;

  DeskNotifier get _desk => ref.read(deskProvider.notifier);

  @override
  void initState() {
    super.initState();
    _applyLater();
    ref.listenManual(deskProvider, (_, _) => _syncWatches(), fireImmediately: true);
    // A path tapped in a chat is shown in Files: of that chat's folder.
    ref.listenManual(filesRevealProvider, (_, r) {
      final pin = _pin;
      if (r == null || !mounted || pin == null) return;
      if (pin.computer != r.computer || !samePath(pin.root, r.root)) {
        setState(() => _pin = FolderKey(r.computer, r.root));
        _syncWatches();
      }
    });
  }

  @override
  void didUpdateWidget(DeskScreen old) {
    super.didUpdateWidget(old);
    if (widget.folder != null &&
        (widget.folder, widget.sessionId, widget.file, widget.line, widget.panel, widget.query) !=
            (old.folder, old.sessionId, old.file, old.line, old.panel, old.query)) {
      _applyLater();
    }
  }

  @override
  void dispose() {
    for (final w in _watches.values) {
      w.cancel();
    }
    _searchText.dispose();
    super.dispose();
  }

  void _applyLater() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _apply();
  });

  /// Opens what the location names.
  void _apply() {
    final f = widget.folder;
    if (f == null) return;
    final session = widget.sessionId, file = widget.file;
    if (session != null) {
      final s = ref.read(liveSessionProvider(SessionKey(f.computer, session)));
      _desk.put(s == null ? DeskTab.session(f, session) : DeskTab.of(s));
    } else if (file != null && file.isNotEmpty) {
      _openFile(f, absolutePath(f.root, file), line: widget.line);
    }
    setState(() {
      _tray = session == null && file == null && widget.panel == null ? f : null;
      if (widget.panel case final panel?) {
        _pin = f;
        _searchMode = panel == Routes.tPanelFindFile ? SearchPanelMode.files : SearchPanelMode.contents;
        _searchIn = _SearchIn.folder;
        _searchText.text = widget.query ?? '';
        _searchGen++;
      }
    });
    if (widget.panel != null) _setPanel(TabletPanel.search);
    GoRouter.maybeOf(context)?.go(Routes.tDesk);
  }

  /// The folders on the Desk are watched, so files open here follow changes on
  /// the computer; the one Files shows last (an old desktop keeps only that).
  void _syncWatches() {
    final scope = _scope(ref.read(deskProvider));
    final want = <FolderKey>[];
    for (final f in {
      ?scope,
      for (final t in ref.read(deskProvider).tabs)
        if (t.folder.root.isNotEmpty) t.folder,
    }) {
      if (want.where((w) => w.computer == f.computer).length < _maxWatches) want.add(f);
    }
    for (final f in want.reversed) {
      if (_watches.containsKey(f) && (f != scope || f == _newest)) continue;
      final old = _watches.remove(f);
      _watches[f] = ref.read(filesRepoProvider(f.computer)).watch(f.root);
      old?.cancel();
      _newest = f;
    }
    for (final f in _watches.keys.toList()) {
      if (!want.contains(f)) _watches.remove(f)!.cancel();
    }
  }

  /// The folder Files and Search are about.
  FolderKey? _scope(DeskState d) {
    final f = _pin ?? d.active?.folder ?? _tray;
    return f == null || f.root.isEmpty ? null : f;
  }

  void _setPin(FolderKey? f) {
    setState(() => _pin = f);
    _syncWatches();
  }

  String _folderName(FolderKey f) => ref.watch(liveFolderProvider(f))?.name ?? folderNameOf(f.root);
  String _computerName(String id) =>
      ref.watch(computerViewProvider(id))?.name ?? ref.watch(sessionsOfComputerProvider(id))?.name ?? '';
  Color _color(String id) => (ref.watch(computerViewProvider(id))?.color ?? ComputerColor.iris).of(context);
  bool _online(String id) => ref.watch(sessionsOfComputerProvider(id))?.online ?? false;

  // --------------------------------------------------------------- actions

  void _setPanel(TabletPanel p) => ref.read(tabletLayoutProvider.notifier).setPanel(p);

  void _togglePanel(RailItem item) {
    final p = panelOfRail(item)!;
    // The rail's Search is "Search in files".
    if (p == TabletPanel.search) setState(() => _searchMode = SearchPanelMode.contents);
    ref.read(tabletLayoutProvider.notifier).togglePanel(p);
  }

  void _openFile(FolderKey f, String path, {int? line}) {
    _desk.put(DeskTab.file(f, path));
    if (line == null || line <= 0) return;
    // After the frame that builds the tab's editor (it listens for it).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(editorSessionProvider(DocKey(f.computer, path))).reveal(line);
    });
  }

  Future<void> _quickOpen(FolderKey f) async {
    final t = await showQuickOpen(context, computerId: f.computer, root: f.root);
    if (t != null && mounted) _openFile(f, t.path);
  }

  Future<void> _close(DeskTab t) async {
    if (t.file) {
      // Open in Space too: its edits stay there.
      final elsewhere = ref.read(openFilesProvider(EditorFolder(t.computer, t.folder.root))).paths.contains(t.id);
      if (!elsewhere &&
          !await confirmCloseEditorTab(context, ref, computer: t.computer, root: t.folder.root, path: t.id)) {
        return;
      }
      if (!mounted) return;
    }
    _desk.remove(t.key);
  }

  void _addMenu(int pane, BuildContext anchor, FolderKey? scope) {
    final origin = (anchor.findRenderObject() as RenderBox?)?.localToGlobal(Offset.zero) ?? Offset.zero;
    final width = MediaQuery.sizeOf(context).width;
    _desk.focus(pane);
    showPdMenu(
      context,
      right: (width - origin.dx - 230).clamp(8.0, width),
      top: origin.dy + 40,
      entries: [
        PdMenuEntry.item(
          icon: PdIcons.chat,
          label: TabletTexts.newSession,
          onTap: () => showNewSessionDialog(context, computerId: scope?.computer, root: scope?.root),
        ),
        if (scope != null)
          PdMenuEntry.item(icon: PdIcons.file, label: DeskTexts.openFile, onTap: () => unawaited(_quickOpen(scope))),
      ],
    );
  }

  /// The folders on the bar, to pin one.
  void _pickScope(BuildContext anchor) {
    final box = anchor.findRenderObject() as RenderBox?;
    if (box == null) return;
    unawaited(
      showPdMenuAt(context, box.localToGlobal(Offset(0, box.size.height)), [
        for (final f in ref.read(tabletFolderBarProvider))
          PdMenuEntry.item(icon: PdIcons.folder, label: '${f.name} · ${f.computerName}', onTap: () => _setPin(f.key)),
      ]),
    );
  }

  // ----------------------------------------------------------------- tray

  Widget _trayRow(FolderKey f, DeskState d) {
    final color = _online(f.computer) ? _color(f.computer) : PdColors.faint;
    final sessions = ref.watch(folderSessionsProvider(f));
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: Color.alphaBlend(color.withValues(alpha: .10), PdColors.low),
        border: const Border(bottom: BorderSide(color: PdColors.border)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s8, vertical: PdSpace.s6),
        children: [
          if (sessions.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: PdSpace.s8),
                child: Text(DeskTexts.noSessions, style: PdText.small),
              ),
            ),
          for (final s in sessions)
            _TrayChip(
              key: ValueKey('desk-pick-${s.computer}-${s.id}'),
              label: s.name,
              icon: s.agentIcon ? PdIcons.chat : PdIcons.term,
              color: color,
              dot: s.cached ? Dot.off : s.dot,
              on: d.has(DeskTab.of(s).key),
              onTap: () => _desk.toggle(DeskTab.of(s)),
            ),
          _TrayChip(
            key: const ValueKey('desk-pick-files'),
            label: DeskTexts.files,
            icon: PdIcons.file,
            color: color,
            onTap: () {
              setState(() => _tray = null);
              _setPin(f);
              _setPanel(TabletPanel.files);
            },
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------- side panel

  Widget _scopeChip(FolderKey f) {
    final color = _color(f.computer), pinned = _pin != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(PdSpace.s10, PdSpace.s10, PdSpace.s6, 0),
      child: Row(
        children: [
          Expanded(
            child: Builder(
              builder: (anchor) => PdTap(
                key: const ValueKey('desk-scope'),
                onTap: () => _pickScope(anchor),
                radius: PdRadius.r10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: PdSpace.s10, vertical: PdSpace.s6),
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(color.withValues(alpha: .16), PdColors.low),
                    borderRadius: BorderRadius.circular(PdRadius.r10),
                  ),
                  child: Row(
                    children: [
                      Icon(PdIcons.folder, size: 16, color: color),
                      const SizedBox(width: PdSpace.s8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_folderName(f), style: PdText.folderTab, maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text(
                              _computerName(f.computer),
                              style: PdText.folderTabSub.copyWith(color: color),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          PdIconButton(
            pinned ? PdIcons.pinned : PdIcons.pin,
            tooltip: pinned ? DeskTexts.unpin : DeskTexts.pin,
            color: pinned ? PdColors.primary : PdColors.muted,
            onPressed: () => _setPin(pinned ? null : f),
          ),
        ],
      ),
    );
  }

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.all(PdSpace.s16),
    child: Text(text, style: PdText.small),
  );

  /// The folders "On desk" and "All" search.
  List<SearchFolder> _searchFolders(DeskState d) => [
    for (final f in {
      if (_searchIn == _SearchIn.all)
        for (final f in ref.watch(tabletFolderBarProvider)) f.key,
      for (final t in d.tabs)
        if (t.folder.root.isNotEmpty) t.folder,
    })
      SearchFolder(
        computer: f.computer,
        root: f.root,
        name: _folderName(f),
        computerName: _computerName(f.computer),
        color: _color(f.computer),
      ),
  ];

  Widget _searchPanel(FolderKey? scope, DeskState d) {
    void mode(SearchPanelMode m) => setState(() => _searchMode = m);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PdSegmented(
          key: const ValueKey('desk-search-in'),
          small: true,
          margin: const EdgeInsets.fromLTRB(PdSpace.s10, PdSpace.s10, PdSpace.s10, 0),
          segments: [for (final s in DeskTexts.searchIn) PdSegment(s)],
          selected: _searchIn.index,
          onChanged: (i) => setState(() => _searchIn = _SearchIn.values[i]),
        ),
        if (_searchIn != _SearchIn.folder)
          Expanded(
            child: FoldersSearchPanel(
              folders: _searchFolders(d),
              text: _searchText,
              mode: _searchMode,
              onMode: mode,
              noFolders: _searchIn == _SearchIn.desk ? DeskTexts.nothingOnDesk : DeskTexts.noFolders,
              onOpen: (f, t) => _openFile(FolderKey(f.computer, f.root), t.path, line: t.line),
            ),
          )
        else if (scope == null)
          _note(DeskTexts.noFolder)
        else ...[
          _scopeChip(scope),
          Expanded(
            // Not keyed by folder: the text stays when it changes.
            child: LiveSearchPanel(
              key: ValueKey('desk-search-$_searchGen'),
              computerId: scope.computer,
              root: scope.root,
              initialMode: _searchMode,
              controller: _searchText,
              onMode: mode,
              onOpen: (t) => _openFile(scope, t.path, line: t.line),
            ),
          ),
        ],
      ],
    );
  }

  Widget _sidePanel(TabletPanel p, DeskState d) {
    final active = d.active, scope = _scope(d);
    switch (p) {
      case TabletPanel.outline:
        return LiveOutlinePanel(docKey: active == null || !active.file ? null : DocKey(active.computer, active.id));
      case TabletPanel.meters:
        return _DeskMeters(
          // Those with a tab first, then the others that are paired.
          computers: {
            for (final t in d.tabs) t.computer,
            for (final c in ref.watch(computerViewsProvider)) c.id,
          }.toList(),
          front: active?.computer ?? _tray?.computer,
          sessionId: active == null || active.file ? null : active.id,
        );
      case TabletPanel.search:
        return _searchPanel(scope, d);
      case TabletPanel.files:
        if (scope == null) return _note(DeskTexts.noFolder);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _scopeChip(scope),
            Expanded(
              child: LiveFilesPanel(
                key: ValueKey('desk-files-${scope.computer}-${scope.root}'),
                computerId: scope.computer,
                root: scope.root,
                header: 'Files',
                activePath: active != null && active.file && active.computer == scope.computer ? active.id : null,
                onOpenFile: (path) => _openFile(scope, path),
                onSearch: () {
                  setState(() => _searchMode = SearchPanelMode.files);
                  _setPanel(TabletPanel.search);
                },
                onPathChanged: (from, to) => _desk.pathChanged(scope, from, to),
              ),
            ),
          ],
        );
      case TabletPanel.none:
        return const SizedBox.shrink();
    }
  }

  // ---------------------------------------------------------------- panes

  WorkspaceTab _look(DeskTab t, DeskState d, int k) {
    final name = t.folder.root.isEmpty ? '' : _folderName(t.folder);
    final online = _online(t.computer);
    final sub = [name, _computerName(t.computer)].where((s) => s.isNotEmpty).join(' · ');
    final color = online ? _color(t.computer) : PdColors.faint;
    final active = d.shown[k] == t.key, quiet = d.split && d.focus != k;
    if (t.file) {
      final file = WsMock.fileTab(t.id).look;
      return WorkspaceTab(
        kind: file.kind,
        label: file.label,
        ext: file.ext,
        sub: sub,
        color: color,
        active: active,
        quiet: quiet,
        dirty: ref.watch(editorDirtyProvider(DocKey(t.computer, t.id))),
      );
    }
    final s = ref.watch(liveSessionProvider(t.session));
    return WorkspaceTab(
      kind: t.chat || t.agent ? WorkspaceTabKind.agent : WorkspaceTabKind.terminal,
      label: s?.name ?? (t.name.isEmpty ? 'Session' : t.name),
      badge: s?.badge,
      dot: s == null || !online ? Dot.off : s.dot,
      sub: sub,
      color: color,
      active: active,
      quiet: quiet,
    );
  }

  Widget _content(int k, DeskTab? t, DeskState d, {required bool panel, required bool barHidden}) {
    if (t == null) {
      if (k == 1) return Center(child: Text(DeskTexts.emptyRight, style: PdText.small));
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(PdIcons.desk, size: 32, color: PdColors.faint),
            const SizedBox(height: PdSpace.s12),
            Text(DeskTexts.empty, style: PdText.body.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: PdSpace.s4),
            Text(barHidden ? DeskTexts.emptyHintNoBar : DeskTexts.emptyHint, style: PdText.small),
          ],
        ),
      );
    }
    if (t.file) {
      return LiveEditorPane(key: ValueKey('desk-${t.key}'), computer: t.computer, root: t.folder.root, path: t.id);
    }
    final c = ref.watch(sessionsOfComputerProvider(t.computer));
    if (c == null) return _Gone(tab: t, text: DeskTexts.forgotten);
    if (c.playdownClosed) return Center(child: Text(TabletTexts.playdownClosed(c.name), style: PdText.body));
    if (c.online && ref.watch(liveSessionProvider(t.session)) == null) {
      return _Gone(key: ValueKey('desk-gone-${t.key}'), tab: t, text: DeskTexts.gone(c.name), again: !c.viewOnly);
    }
    if (!t.chat) return TabletTerminalPane(key: ValueKey('desk-${t.key}'), computerId: t.computer, sessionId: t.id);
    final chat = ChatRef(t.computer, t.id);
    final sid = ref.watch(chatMetaProvider(chat).select((m) => m?['sid']));
    if (sid is String && sid.isNotEmpty && sid != t.sid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _desk.learn(t.key, sid);
      });
    }
    return LiveChatBody(
      key: ValueKey('desk-${t.key}'),
      chat: chat,
      centeredWidth: d.split ? null : (panel ? 740.0 : 800.0),
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: panel ? 10 : 12),
    );
  }

  Widget _pane(int k, DeskState d, {required bool panel, required bool barHidden}) {
    final tabs = d.panes[k], front = d.front(k);
    final terminal = front != null && !front.file && !front.chat;
    final dragged = _dragged;
    final dropHere = dragged != null && (d.split ? dragged.$1 != k : d.panes[0].length > 1);
    return OnScreenSessionsReporter(
      sessions: {if (front != null && !front.file) front.session},
      child: Listener(
        onPointerDown: (_) => _desk.focus(k),
        child: ColoredBox(
          color: terminal ? PdColors.terminalBg : PdColors.bg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Builder(
                builder: (anchor) => PdTabStrip(
                  tabs: [for (final t in tabs) _look(t, d, k), const WorkspaceTab(kind: WorkspaceTabKind.add)],
                  background: terminal ? PdColors.bg : null,
                  onSelect: (i) => i < tabs.length ? _desk.select(k, tabs[i].key) : null,
                  onClose: (i) => i < tabs.length ? unawaited(_close(tabs[i])) : null,
                  onAdd: () => _addMenu(k, anchor, _scope(d)),
                  stripId: 'desk-$k',
                  onDragging: (i) {
                    if (mounted) setState(() => _dragged = i == null ? null : (k, tabs[i].key));
                  },
                  onMoveIn: (_, n) => _dragged == null ? null : _desk.move(_dragged!.$2, k, n),
                  onReorder: (o, n) => o < tabs.length ? _desk.move(tabs[o].key, k, n) : null,
                ),
              ),
              Expanded(
                child: Listener(
                  onPointerDown: (_) {
                    if (_tray != null) setState(() => _tray = null);
                  },
                  child: Stack(
                    children: [
                      Positioned.fill(child: _content(k, front, d, panel: panel, barHidden: barHidden)),
                      if (dropHere)
                        PaneDropZone(
                          pane: k,
                          split: d.split,
                          onDrop: () => _desk.move(dragged.$2, d.split ? k : 1),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(deskProvider);
    final layout = ref.watch(tabletLayoutProvider);
    final tray = _tray, panel = layout.panel;
    final open = panel != TabletPanel.none;
    Widget pane(int k) => _pane(k, d, panel: open, barHidden: layout.hideFolderBar);
    final panes = d.split
        ? PanePair(
            fraction: _fraction,
            onFraction: (f) => setState(() => _fraction = f),
            first: pane(0),
            second: pane(1),
          )
        : pane(0);
    final width = _sideWidth[panel] ?? 250.0;
    return Material(
      type: MaterialType.transparency,
      child: TabletShell(
        desk: true,
        selected: switch (panel) {
          TabletPanel.none => null,
          TabletPanel.files => RailItem.files,
          TabletPanel.search => RailItem.search,
          TabletPanel.meters => RailItem.meters,
          TabletPanel.outline => RailItem.outline,
        },
        activeFolder: tray,
        onFolder: (f) => setState(() => _tray = _tray == f.key ? null : f.key),
        folderSub: (f) {
          final all = ref.watch(folderSessionsProvider(f.key));
          final n = all.where((s) => d.has(DeskTab.of(s).key)).length;
          return n == 0 ? null : DeskTexts.onDesk(n, all.length);
        },
        belowBar: tray == null ? null : _trayRow(tray, d),
        onPanel: _togglePanel,
        onSplit: _desk.toggleSplit,
        onBrowser: () => unawaited(openBrowser(context, ref, near: d.active?.computer ?? tray?.computer)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (open) ...[
              SizedBox(width: width, child: ColoredBox(color: PdColors.low, child: _sidePanel(panel, d))),
              WsResizeHandle(onDrag: (dx) => setState(() => _sideWidth[panel] = (width + dx).clamp(180.0, 420.0))),
            ],
            Expanded(child: panes),
          ],
        ),
      ),
    );
  }
}

/// A session (or Files…) of the folder opened on the bar.
class _TrayChip extends StatelessWidget {
  const _TrayChip({super.key, required this.label, required this.icon, required this.color, this.dot, this.on, this.onTap});

  final String label;
  final IconData icon;
  final Color color;
  final Dot? dot;

  /// On the Desk; null = not something to put there.
  final bool? on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final picked = on ?? false;
    return Padding(
      padding: const EdgeInsets.only(right: PdSpace.s6),
      child: Semantics(
        button: true,
        toggled: on,
        child: PdTap(
          onTap: onTap,
          radius: PdRadius.r10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: PdSpace.s10),
            decoration: BoxDecoration(
              color: picked ? Color.alphaBlend(color.withValues(alpha: .30), PdColors.low) : PdColors.high,
              border: Border.all(color: picked ? color : const Color(0x00000000)),
              borderRadius: BorderRadius.circular(PdRadius.r10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(picked ? PdIcons.check : icon, size: 15, color: picked ? color : PdColors.muted),
                const SizedBox(width: PdSpace.s6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 200),
                  child: Text(
                    label,
                    style: PdText.tabStrip.copyWith(color: picked ? PdColors.text : PdColors.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (dot != null) ...[const SizedBox(width: PdSpace.s8), PdDot(dot!)],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The meters of one computer, and above them every computer as a card to tap:
/// its name, and how busy it is. The one of the tab in front is shown until
/// another card is tapped; a tab of another computer brings its own again.
class _DeskMeters extends ConsumerStatefulWidget {
  const _DeskMeters({required this.computers, required this.front, required this.sessionId});

  final List<String> computers;

  /// The computer of the tab in front.
  final String? front;
  final String? sessionId;

  @override
  ConsumerState<_DeskMeters> createState() => _DeskMetersState();
}

class _DeskMetersState extends ConsumerState<_DeskMeters> {
  String? _picked;

  @override
  void didUpdateWidget(_DeskMeters old) {
    super.didUpdateWidget(old);
    if (old.front != widget.front) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final ids = widget.computers;
    final shown = ids.contains(_picked) ? _picked : widget.front ?? ids.firstOrNull;
    if (shown == null) {
      return Padding(
        padding: const EdgeInsets.all(PdSpace.s16),
        child: Text(DeskTexts.noFolder, style: PdText.small, textAlign: TextAlign.center),
      );
    }
    final cards = [
      for (final id in ids)
        _ComputerCard(
          key: ValueKey('desk-load-$id'),
          id: id,
          selected: id == shown,
          onTap: () => setState(() => _picked = id),
        ),
    ];
    return LayoutBuilder(
      builder: (context, box) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ids.length > 1)
            ConstrainedBox(
              // Many computers scroll in their own part.
              constraints: BoxConstraints(maxHeight: box.maxHeight * .42),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(PdSpace.s10, PdSpace.s10, PdSpace.s10, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: cards),
              ),
            ),
          Expanded(
            child: AnimatedSwitcher(
              duration: PdMeterMotion.duration,
              layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, ?now]),
              child: LiveMetersPanel(
                key: ValueKey('desk-meters-$shown'),
                computerId: shown,
                sessionId: shown == widget.front ? widget.sessionId : null,
                sessionless: shown != widget.front || widget.sessionId == null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One computer to pick: its colour and name, CPU and RAM as bars.
class _ComputerCard extends ConsumerWidget {
  const _ComputerCard({super.key, required this.id, required this.selected, required this.onTap});

  final String id;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(computerViewProvider(id));
    final name = view?.name ?? ref.watch(sessionsOfComputerProvider(id))?.name ?? '';
    final color = (view?.color ?? ComputerColor.iris).of(context);
    // The one shown is read often anyway.
    final sys = ref.watch(computerGlanceProvider(id));
    Widget bar(String label, int? v) => Expanded(
      child: Row(
        children: [
          Text(label, style: PdText.small.copyWith(color: PdColors.faint)),
          const SizedBox(width: PdSpace.s6),
          Expanded(child: PdMeterBar(v ?? 0, margin: EdgeInsets.zero)),
          const SizedBox(width: PdSpace.s4),
          SizedBox(
            width: 30,
            child: Text(v == null ? '–' : '$v%', style: PdText.small, textAlign: TextAlign.right, maxLines: 1),
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: PdSpace.s6),
        child: Material(
          color: Color.alphaBlend(color.withValues(alpha: selected ? .18 : .06), PdColors.elev),
          shape: RoundedRectangleBorder(
            side: BorderSide(color: selected ? color : PdColors.border, width: selected ? 1.5 : 1),
            borderRadius: BorderRadius.circular(PdRadius.r12),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Opacity(
              opacity: sys.online ? 1 : .6,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12, vertical: PdSpace.s10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(PdIcons.pc, size: 18, color: color),
                        const SizedBox(width: PdSpace.s8),
                        Expanded(
                          child: Text(
                            name,
                            style: PdText.body.copyWith(
                              fontSize: PdFontSize.s13_5,
                              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (!sys.online)
                          Text(DeskTexts.offline, style: PdText.small)
                        else if (selected)
                          Icon(PdIcons.check, size: 16, color: color),
                      ],
                    ),
                    const SizedBox(height: PdSpace.s8),
                    Row(children: [bar('CPU', sys.cpu), const SizedBox(width: PdSpace.s10), bar('RAM', sys.ram)]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tab whose session is not listed: closed on the computer, or Playdown
/// started anew there. A chat is looked for under its new id, and can be
/// opened again; for a terminal a new one can be opened in its folder.
class _Gone extends ConsumerStatefulWidget {
  const _Gone({super.key, required this.tab, required this.text, this.again = false});

  final DeskTab tab;
  final String text;
  final bool again;

  @override
  ConsumerState<_Gone> createState() => _GoneState();
}

class _GoneState extends ConsumerState<_Gone> {
  /// Just connected, the list may not be here yet.
  static const _wait = Duration(seconds: 2);
  Timer? _timer;
  bool _shown = false;
  bool _busy = false;
  String? _error;

  DeskTab get _tab => widget.tab;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_wait, () {
      setState(() => _shown = true);
      unawaited(_find());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String? get _ws => ref.read(liveFolderProvider(_tab.folder))?.ws;

  /// The chat may be open under another id: then the tab shows that one.
  Future<bool> _find() async {
    final sid = _tab.sid, ws = _ws;
    if (sid == null || ws == null) return false;
    final desk = ref.read(deskProvider.notifier);
    try {
      final page = await ref.read(
        sessionHistoryProvider(HistoryQuery(computer: _tab.computer, ws: ws, root: _tab.folder.root)).future,
      );
      for (final e in page.entries) {
        if (e.id == sid && e.rowId != null && e.rowId != _tab.id) {
          desk.relink(_tab.key, e.rowId!);
          return true;
        }
      }
    } catch (_) {} // it can still be opened again
    return false;
  }

  Future<void> _again() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final desk = ref.read(deskProvider.notifier), actions = ref.read(sessionActionsProvider), ws = _ws;
    String? error;
    try {
      if (!await _find()) {
        final key = await actions.resume(_tab.computer, HistoryEntry(id: _tab.sid!, modified: DateTime.now()), ws: ws);
        key == null ? error = TabletTexts.notStarted(_name) : desk.relink(_tab.key, key.id);
      }
    } on SessionActionError catch (e) {
      error = e.text;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  /// A new terminal in the folder, in this tab.
  Future<void> _terminal() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final actions = ref.read(sessionActionsProvider), t = _tab;
    String? error;
    try {
      final id = await ref.read(deskProvider.notifier).renew(t.key, () async {
        final ws = await actions.ensureWindow(t.computer, t.folder.root);
        return (await actions.newTerminal(t.computer, ws, agent: t.agent))?.id;
      });
      if (id == null) error = TabletTexts.notStarted(_name);
    } on SessionActionError catch (e) {
      error = e.text;
    } catch (_) {
      error = TabletTexts.notStarted(_name);
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  String get _name => ref.read(sessionsOfComputerProvider(_tab.computer))?.name ?? '';

  @override
  Widget build(BuildContext context) {
    if (!_shown) return const SizedBox.expand();
    final canOpen = widget.again && _tab.sid != null && ref.watch(liveFolderProvider(_tab.folder))?.ws != null;
    final canRenew = widget.again && !_tab.chat && _tab.folder.root.isNotEmpty;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.text, style: PdText.body, textAlign: TextAlign.center),
          if (_error != null) ...[
            const SizedBox(height: PdSpace.s8),
            Text(_error!, style: PdText.small, textAlign: TextAlign.center),
          ],
          const SizedBox(height: PdSpace.s16),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canOpen || canRenew) ...[
                PdButton.tonal(
                  _busy ? TabletTexts.starting : (canRenew ? DeskTexts.newTerminal : DeskTexts.openAgain),
                  onPressed: _busy ? null : (canRenew ? _terminal : _again),
                ),
                const SizedBox(width: PdSpace.s8),
              ],
              PdButton(DeskTexts.takeOff, onPressed: () => ref.read(deskProvider.notifier).remove(_tab.key)),
            ],
          ),
        ],
      ),
    );
  }
}

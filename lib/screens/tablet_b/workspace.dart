// Tablet folder workspace (T3, T3b, T3c, T3d, T3e, T4): rail + folder bar +
// optional side panel + one or two tab panels, each with its own mixed
// session / file tab list. Rail Split / Hide bar and the side-panel items
// are live toggles; tabs select, close, reorder; files open from the tree.
//
// Every T3-family screen is this widget with a different [WorkspaceSetup],
// inside the one TabletShell (rail Split / Hide bar / panels call back here).
//
// Live mode (wave 2, SESS-8): [FolderWorkspace.computerId] + [root] name a
// folder on a paired computer. Its session tabs come from the sessions of
// that folder (folderSessionsProvider, W2-A): new sessions join at the end,
// closed ones leave, hidden ones ("Keep running") stay hidden, and the order
// is kept on this device. ✕ on a session tab asks Keep running / Stop
// session (T0). `?session=` opens with that tab active (and unhidden);
// `?file=[&line=]` with that file tab active (phone P8, W4-DEV-11);
// `?panel=[&q=]` with the Search panel holding that text (W4-DEV-12).
// Wave 4 (integrator): a live folder's Files panel (W4-B), Search panel
// and "+" → Open file (W4-D), Outline panel and file tabs (W4-C editor:
// dirty dot, Save / Discard / Cancel on ✕) are live; file tabs are kept
// per folder on this device (`editor.openFiles`, shared with the phone). While
// the workspace is open, its folder and the computer's other folder tabs are
// watched (S-D7, up to 8; W4-DEV-7).
// Wave 5 (integrator): the Meters panel is W5-A's LiveMetersPanel (the
// computer's meters plus the focused pane's session).
// Tabs move between the panels by hold-and-drag (2026-12-25): onto the other
// panel's tab strip or its content; with one panel, onto its right half,
// which splits it. Which tabs are on the right is kept per folder for the
// run ([keptPanesProvider]).
// Owner (wave 2): W2-D; wave 4 wiring: integrator.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/icons.dart';
import '../../app/router.dart';
import '../../app/shell/tablet_shell.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/mock/providers.dart' show TabletPanel, tabletLayoutProvider;
import '../../data/models.dart';
import '../../features/alerts/ui/on_screen_session.dart' show OnScreenSessionsReporter;
import '../../features/editor/editor.dart';
import '../../features/files/data/files_repo.dart' show FsWatch;
import '../../features/files/data/providers.dart' show filesRepoProvider;
import '../../features/files/ui/files_panel_live.dart';
import '../../features/meters/meters.dart' show LiveMetersPanel;
import '../../features/search/search.dart' show LiveSearchPanel, SearchPanelMode, showQuickOpen;
import '../../features/sessions/data/sessions.dart';
import '../../features/sessions/ui/tablet/close_session_dialog.dart';
import '../../features/sessions/ui/tablet/new_session_dialog.dart';
import '../../features/sessions/ui/tablet/tablet_sessions.dart';
import '../../features/sessions/ui/tablet/workspace_parts.dart';
import '../../features/terminal/terminal.dart' show TabletTerminalPane;
import '../../ui/chat/chat.dart' show LiveChatBody;
import '../../ui/chrome/chrome.dart';
import 'mock_extra.dart';
import 'widgets/pane_layout.dart';
import 'widgets/panes.dart';
import 'widgets/resize_handle.dart';
import 'widgets/side_panels.dart';
import 'widgets/toast.dart';

export 'widgets/side_panels.dart' show SidePanel;

/// The static drag picture of T3: [tab] floats at [offset] in the first
/// panel's tab strip, drop line before [dropBefore].
class DragDemo {
  const DragDemo({required this.tab, required this.dropBefore, this.offset = const Offset(300, 26)});
  final WsTab tab;
  final int dropBefore;
  final Offset offset;
}

/// Initial state of a workspace screen.
class WorkspaceSetup {
  const WorkspaceSetup({
    this.panel = SidePanel.files,
    this.split = false,
    this.barHidden = false,
    this.left = const [WsMock.wave, WsMock.project, WsMock.pnpm, WsMock.listTs],
    this.leftActive = 0,
    this.right = const [],
    this.rightActive = 0,
    this.splitFraction = 1.1 / 2.1,
    this.homeBadge = TabletShell.autoBadge,
    this.waveChat = Mock.chatTablet,
    this.listTsT3b = false,
    this.creatingFile = false,
    this.dragDemo,
    this.toasts = const [],
    this.liveToasts = true,
  });

  final SidePanel? panel;
  final bool split;
  final bool barHidden;
  final List<WsTab> left;
  final int leftActive;
  final List<WsTab> right;
  final int rightActive;

  /// Share of the first panel when split (T3c: flex 1.1 : 1; T4: 1 : 1).
  final double splitFraction;

  /// Red count on Home ([TabletShell.autoBadge] = needs-you count).
  final int? homeBadge;

  /// Transcript of "Wave 2 build".
  final List<ChatItem> waveChat;

  /// list.ts opens in the T3b state (Annotate + Find on, unsaved, 2 notes).
  final bool listTsT3b;

  /// File tree shows the new-file input (T3, T3e).
  final bool creatingFile;
  final DragDemo? dragDemo;

  /// In-app notifications (T3e), newest first.
  final List<InAppNotification> toasts;

  /// Finished toasts count down and close themselves (off in goldens).
  final bool liveToasts;
}

class FolderWorkspace extends ConsumerStatefulWidget {
  const FolderWorkspace({
    super.key,
    required this.folderId,
    this.setup = const WorkspaceSetup(),
    this.computerId,
    this.root,
    this.sessionId,
    this.openFile,
    this.openLine,
    this.openPanel,
    this.openQuery,
  });

  /// The mock folder id (mock mode).
  final String folderId;
  final WorkspaceSetup setup;

  /// Live mode: the folder ([computerId], [root]) on a paired computer.
  final String? computerId;
  final String? root;

  /// The session whose tab opens active.
  final String? sessionId;

  /// Live mode: a side panel to open (`?panel=` of [Routes.tFolderOf]):
  /// [Routes.tPanelSearch] = Search in files, [Routes.tPanelFindFile] =
  /// Find file (the phone search page turned into a tablet, W4-D).
  final String? openPanel;

  /// Live mode: the text the Search panel of [openPanel] opens with (the
  /// phone search page's `q`, W4-DEV-12).
  final String? openQuery;

  /// Live mode: a file (relative to [root] or absolute) whose tab opens
  /// active (`?file=`), at [openLine] (from 1) when given — the phone P8
  /// turned into a tablet (W4-DEV-11).
  final String? openFile;
  final int? openLine;

  bool get live => computerId != null && root != null;

  @override
  ConsumerState<FolderWorkspace> createState() => _FolderWorkspaceState();
}

/// Tab id of a live session tab (also its id in the saved order).
String liveSessionTabId(String sessionId) => 's:$sessionId';

/// Id of a file tab in the saved order.
String fileOrderId(String path) => 'f:$path';

/// The workspace tab of a live session: agent icon for chats and agent
/// terminals, the status dot, "UI" for chats; chats show the live chat.
WsTab liveSessionTab(LiveSession s) => WsTab(
  liveSessionTabId(s.id),
  WorkspaceTab(
    kind: s.agentIcon ? WorkspaceTabKind.agent : WorkspaceTabKind.terminal,
    label: s.name,
    badge: s.badge,
    dot: s.dot,
  ),
  s.chat ? WsContent.chat : WsContent.terminal,
  live: s.chatRef,
);

SidePanel? _sideOf(TabletPanel p) => switch (p) {
  TabletPanel.none => null,
  TabletPanel.files => SidePanel.files,
  TabletPanel.search => SidePanel.search,
  TabletPanel.meters => SidePanel.meters,
  TabletPanel.outline => SidePanel.outline,
};

RailItem _railOf(SidePanel p) => switch (p) {
  SidePanel.files => RailItem.files,
  SidePanel.search => RailItem.search,
  SidePanel.meters => RailItem.meters,
  SidePanel.outline => RailItem.outline,
};

SidePanel? _sideOfRail(RailItem r) => switch (r) {
  RailItem.files => SidePanel.files,
  RailItem.search => SidePanel.search,
  RailItem.meters => SidePanel.meters,
  RailItem.outline => SidePanel.outline,
  _ => null,
};

/// The tabs of a folder's right panel (order ids) and the tab shown in each
/// panel, while the app runs: opening another folder and coming back finds
/// the panels as they were left.
class KeptPanes {
  const KeptPanes(this.right, this.shown);

  final List<String> right;
  final List<String?> shown;
}

final keptPanesProvider = Provider<Map<FolderKey, KeptPanes>>((ref) => {});

class _Pane {
  _Pane(this.tabs, this.active);
  final List<WsTab> tabs;
  int active;
  WsTab? get current => tabs.isEmpty ? null : tabs[active.clamp(0, tabs.length - 1)];
}

class _FolderWorkspaceState extends ConsumerState<FolderWorkspace> {
  late SidePanel? _panel = widget.live ? _sideOf(ref.read(tabletLayoutProvider).panel) : widget.setup.panel;
  late bool _split = widget.live ? ref.read(tabletLayoutProvider).split : widget.setup.split;
  late bool _barHidden = widget.live ? ref.read(tabletLayoutProvider).hideFolderBar : widget.setup.barHidden;
  late final _panes = [
    _Pane(List.of(widget.setup.left), widget.setup.leftActive),
    _Pane(List.of(widget.setup.right), widget.setup.rightActive),
  ];
  int _focus = 0;

  /// The tab being dragged: its panel and id (its place may change while a
  /// session starts or ends).
  (int, String)? _dragged;
  late double _fraction = widget.setup.splitFraction;
  final _sideWidth = <SidePanel, double>{};
  late DragDemo? _drag = widget.setup.dragDemo;
  late bool _creatingFile = widget.setup.creatingFile;
  late final List<InAppNotification> _toasts = List.of(widget.setup.toasts);
  late final Map<String, List<ChatItem>> _chats = {
    WsMock.wave.id: List.of(widget.setup.waveChat),
    WsMock.project.id: List.of(WsMock.chatProject),
  };
  final _permissions = <String, String>{WsMock.project.id: WsMock.projectPermission};
  final _docs = <String, EditorDoc>{};
  int _outlineSelected = 1;

  // ----------------------------------------------------------- live state
  /// The live session behind each session tab (tab id → session); other
  /// tabs are files.
  final _liveSessions = <String, LiveSession>{};

  /// Sessions stopped from here (gone once the computer says so).
  final _stopped = <String>{};

  /// The kept order was applied once (first live build).
  bool _ordered = false;

  /// `?session=`: activate that tab once it is listed.
  String? _activate;

  /// The file tab `?file=` placed (its path) until the kept order knows it:
  /// the first ordering keeps it next to the tab before it instead of
  /// moving it to the end, out of sight (W4-DEV-11).
  String? _openedFile;

  /// The watches of this computer's folder tabs (live mode), root → handle
  /// (S-D7, W4-DEV-7). Every folder of [FolderWorkspace.computerId] on the
  /// folder bar is watched while a workspace of that computer is open, so a
  /// folder tab that is not on screen still gets `fs_change` (the editor's
  /// reloads, the Files panel). The folder on screen is always watched and
  /// is the newest watch (a desktop before S-D7 keeps only the newest); at
  /// most [_maxWatches] (the desktop's `WATCH_PER_DEVICE`). Switching folder
  /// tabs swaps workspaces; the new one takes its watches before the old one
  /// lets go, so the shared folders are not unwatched in between.
  final _watches = <String, FsWatch>{};
  static const _maxWatches = 8;

  /// The Search panel's mode: "Search in files" from the rail, "Find file"
  /// from the Files panel's 🔍.
  SearchPanelMode _searchMode = SearchPanelMode.contents;

  /// The text the Search panel opens with (`?q=`), and a count that makes a
  /// new `?q=` start a fresh panel holding it.
  String? _searchQuery;
  int _searchGen = 0;

  @override
  void initState() {
    super.initState();
    _activate = widget.sessionId;
    if (!widget.live) _activateMock(widget.sessionId);
    _unhide(widget.sessionId);
    if (widget.live) {
      ref.listenManual<List<LiveFolder>>(tabletFolderBarProvider, (_, bar) => _syncWatches(bar), fireImmediately: true);
      // The file tabs this folder had open (phone and tablet share them).
      final open = ref.read(openFilesProvider(_editorFolder));
      _panes[0].tabs.addAll([for (final path in open.paths) _liveFileTab(path)]);
      _applyOpenFile(widget.openFile, widget.openLine);
      _applyOpenPanel(widget.openPanel, widget.openQuery);
      // The rail of the browser over this folder changes the layout too.
      ref.listenManual(tabletLayoutProvider, (was, next) {
        if (!mounted) return;
        final panel = _sideOf(next.panel);
        if (was?.panel != next.panel && panel != _panel) {
          setState(() {
            _panel = panel;
            if (panel == SidePanel.search) _searchMode = SearchPanelMode.contents;
          });
        }
        if (was?.split != next.split && next.split != _split) _toggleSplit();
        if (next.hideFolderBar != _barHidden) setState(() => _barHidden = next.hideFolderBar);
      });
    }
  }

  /// Makes the file asked for by `?file=` the active tab (live mode), and
  /// shows [line] once its editor is built. Called from initState /
  /// didUpdateWidget (a build follows): the tab is placed here, the shared
  /// open-file list and the kept order change after the frame (providers
  /// may not change while the tree builds).
  void _applyOpenFile(String? file, int? line) {
    if (file == null || file.isEmpty) return;
    final path = absolutePath(widget.root!, file);
    _openedFile = path;
    var placed = false;
    for (var k = 0; k < 2 && !placed; k++) {
      final i = _panes[k].tabs.indexWhere((t) => t.content == WsContent.editor && t.id == path);
      if (i >= 0) {
        _panes[k].active = i;
        _focus = k;
        placed = true;
      }
    }
    if (!placed) {
      final p = _panes[0];
      final at = p.tabs.isEmpty ? 0 : p.active.clamp(0, p.tabs.length - 1) + 1;
      p.tabs.insert(at, _liveFileTab(path));
      p.active = at;
      _focus = 0;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(openFilesProvider(_editorFolder).notifier).open(path);
      _saveOrder();
      if (line != null && line > 0) {
        // The frame that built the tab's editor is done (it listens for it).
        ref.read(editorSessionProvider(DocKey(widget.computerId!, path))).reveal(line);
      }
    });
  }

  /// Opens the Search panel asked for by `?panel=` (live mode), its field
  /// holding [query] (`?q=`) when given.
  void _applyOpenPanel(String? panel, [String? query]) {
    final SearchPanelMode mode;
    switch (panel) {
      case Routes.tPanelSearch:
        mode = SearchPanelMode.contents;
      case Routes.tPanelFindFile:
        mode = SearchPanelMode.files;
      default:
        return;
    }
    _panel = SidePanel.search;
    _searchMode = mode;
    if (query != null && query.isNotEmpty && query != _searchQuery) {
      _searchQuery = query;
      _searchGen++;
    }
    // The layout keeps the open panel; it cannot change while building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(tabletLayoutProvider).panel != TabletPanel.search) {
        ref.read(tabletLayoutProvider.notifier).setPanel(TabletPanel.search);
      }
    });
  }

  /// Watches the folder on screen and this computer's other folder tabs
  /// ([bar] = the folder bar), and lets go of folders that left it.
  void _syncWatches(List<LiveFolder> bar) {
    final cid = widget.computerId!, here = widget.root!;
    final others = <String>{
      for (final f in bar)
        if (f.computer == cid && f.live && f.root != here) f.root,
    }.take(_maxWatches - 1).toSet();
    for (final root in _watches.keys.toList()) {
      if (root != here && !others.contains(root)) _watches.remove(root)!.cancel();
    }
    final repo = ref.read(filesRepoProvider(cid));
    var added = false;
    for (final root in others) {
      if (_watches.containsKey(root)) continue;
      _watches[root] = repo.watch(root);
      added = true;
    }
    final mine = _watches[here];
    if (mine == null || added) {
      // Newest last: take the folder on screen again before releasing the
      // old handle, so it stays watched (no `fs_unwatch` in between).
      _watches[here] = repo.watch(here);
      mine?.cancel();
    }
  }

  @override
  void dispose() {
    for (final w in _watches.values) {
      w.cancel();
    }
    _watches.clear();
    super.dispose();
  }

  @override
  void didUpdateWidget(FolderWorkspace old) {
    super.didUpdateWidget(old);
    if (widget.sessionId != old.sessionId && widget.sessionId != null) {
      _activate = widget.sessionId;
      if (!widget.live) _activateMock(widget.sessionId);
      _unhide(widget.sessionId);
    }
    if (widget.live &&
        widget.openPanel != null &&
        (widget.openPanel != old.openPanel || widget.openQuery != old.openQuery)) {
      _applyOpenPanel(widget.openPanel, widget.openQuery); // build follows
    }
    if (widget.live &&
        widget.openFile != null &&
        (widget.openFile != old.openFile || widget.openLine != old.openLine)) {
      _applyOpenFile(widget.openFile, widget.openLine); // build follows
    }
  }

  /// Opening a session shows its tab again if it was hidden.
  void _unhide(String? sessionId) {
    final cid = widget.computerId;
    if (sessionId == null || cid == null) return;
    final local = ref.read(sessionsLocalProvider);
    final key = SessionKey(cid, sessionId);
    if (local.isHidden(key)) local.setHidden(key, false);
  }

  /// Mock mode: the session ids are the WsMock tab ids.
  void _activateMock(String? sessionId) {
    if (sessionId == null) return;
    for (var k = 0; k < 2; k++) {
      final i = _panes[k].tabs.indexWhere((t) => t.id == sessionId);
      if (i >= 0) {
        _panes[k].active = i;
        _focus = k;
        return;
      }
    }
  }

  FolderKey get _folderKey => FolderKey(widget.computerId!, widget.root!);

  EditorFolder get _editorFolder => EditorFolder(widget.computerId!, widget.root!);

  /// The id a tab has in the saved order (files are `f:<path>`).
  String _orderId(WsTab t) => t.content == WsContent.editor ? fileOrderId(t.id) : t.id;

  /// A live file tab: its id is the file's absolute path on the computer.
  WsTab _liveFileTab(String path) => WsMock.fileTab(path);

  /// Brings the panes in line with the folder's sessions (live mode). Runs
  /// in build: it only rearranges this state's own lists.
  void _syncLive(List<LiveSession> sessions, Set<SessionKey> hidden) {
    final want = <String, LiveSession>{
      for (final s in sessions)
        if (!_stopped.contains(s.id) && (!hidden.contains(s.key) || s.id == _activate))
          liveSessionTabId(s.id): s,
    };
    _stopped.removeWhere((id) => !sessions.any((s) => s.id == id));
    for (final p in _panes) {
      final cur = p.current;
      p.tabs.removeWhere((t) => _liveSessions.containsKey(t.id) && !want.containsKey(t.id));
      for (var i = 0; i < p.tabs.length; i++) {
        final s = want[p.tabs[i].id];
        if (s != null) p.tabs[i] = liveSessionTab(s);
      }
      if (cur != null) {
        final i = p.tabs.indexWhere((t) => t.id == cur.id);
        p.active = i >= 0 ? i : p.active.clamp(0, p.tabs.isEmpty ? 0 : p.tabs.length - 1);
      }
    }
    // Every listed session has a tab: new ones (and ones back after the
    // computer reconnected) join the first panel's list in the kept order, else last.
    final shown = {for (final p in _panes) ...p.tabs.map((t) => t.id)};
    final fresh = [
      for (final e in want.entries)
        if (!shown.contains(e.key)) liveSessionTab(e.value),
    ];
    if (!_ordered || fresh.isNotEmpty) {
      final first = !_ordered;
      _ordered = true;
      final p = _panes[0];
      final cur = p.current;
      final before = [...p.tabs, ...fresh];
      final order = ref.read(sessionsLocalProvider).tabOrder(_folderKey);
      final all = [...applyTabOrder(before, _orderId, order)];
      final opened = _openedFile;
      if (opened != null && !order.contains(fileOrderId(opened))) {
        final from = all.indexWhere((t) => t.content == WsContent.editor && t.id == opened);
        final was = before.indexWhere((t) => t.content == WsContent.editor && t.id == opened);
        if (from >= 0 && was >= 0) {
          final tab = all.removeAt(from);
          final prev = was == 0 ? -1 : all.indexWhere((t) => t.id == before[was - 1].id);
          all.insert(prev + 1, tab);
        }
      }
      p.tabs
        ..clear()
        ..addAll(all);
      if (cur != null) p.active = p.tabs.indexWhere((t) => t.id == cur.id).clamp(0, p.tabs.length - 1);
      _restorePanes(first: first);
    }
    _liveSessions
      ..clear()
      ..addAll(want);
    if (_panes[1].tabs.isEmpty && _split && _panes[0].tabs.isEmpty) _split = false;
    final a = _activate;
    if (a != null) {
      for (var k = 0; k < 2; k++) {
        final i = _panes[k].tabs.indexWhere((t) => t.id == liveSessionTabId(a));
        if (i >= 0) {
          _panes[k].active = i;
          _focus = k;
          _activate = null;
          break;
        }
      }
    }
  }

  /// Puts the tabs that were in the right panel back there ([keptPanesProvider]);
  /// at the [first] ordering also shows the tabs that were shown.
  void _restorePanes({required bool first}) {
    final kept = ref.read(keptPanesProvider)[_folderKey];
    if (!_split || kept == null) return;
    final a = _panes[0], b = _panes[1];
    final cur = a.current;
    final back = [for (final t in a.tabs) if (kept.right.contains(_orderId(t))) t];
    a.tabs.removeWhere(back.contains);
    b.tabs.addAll(back);
    if (cur != null && a.tabs.contains(cur)) a.active = a.tabs.indexOf(cur);
    if (!first) return;
    for (var k = 0; k < 2; k++) {
      final i = _panes[k].tabs.indexWhere((t) => _orderId(t) == kept.shown[k]);
      if (i >= 0) _panes[k].active = i;
    }
    // A file asked for by `?file=` stays in front.
    final opened = _openedFile;
    if (opened == null) return;
    for (var k = 0; k < 2; k++) {
      final i = _panes[k].tabs.indexWhere((t) => t.content == WsContent.editor && t.id == opened);
      if (i >= 0) _panes[k].active = i;
    }
  }

  void _keepPanes() {
    if (!widget.live || !_ordered) return;
    ref.read(keptPanesProvider)[_folderKey] = KeptPanes(
      [for (final t in _panes[1].tabs) _orderId(t)],
      [for (final p in _panes) p.current == null ? null : _orderId(p.current!)],
    );
  }

  /// The layout state follows a split made or undone by moving tabs.
  void _tellSplit() {
    if (widget.live && ref.read(tabletLayoutProvider).split != _split) {
      ref.read(tabletLayoutProvider.notifier).toggleSplit();
    }
  }

  void _saveOrder() {
    if (!widget.live) return;
    final ids = [
      for (final p in _panes)
        for (final t in p.tabs) _orderId(t),
    ];
    ref.read(sessionsLocalProvider).setTabOrder(_folderKey, ids);
  }

  String get _folderName {
    if (!widget.live) return _folder.name;
    return ref.read(liveFolderProvider(_folderKey))?.name ?? folderNameOf(widget.root!);
  }

  /// This device may only look at the folder's computer.
  bool get _viewOnly => widget.live && (ref.read(sessionsOfComputerProvider(widget.computerId!))?.viewOnly ?? false);

  // -------------------------------------------------------------- helpers
  Folder get _folder => Mock.folders.firstWhere((f) => f.id == widget.folderId, orElse: () => Mock.webApp);

  Computer get _computer =>
      Mock.computers.firstWhere((c) => c.id == _folder.computerId, orElse: () => Mock.macbook);

  EditorDoc _doc(String id) => _docs.putIfAbsent(
        id,
        () => switch (id) {
          'src/chats/list.ts' => EditorDoc.listTs(t3b: widget.setup.listTsT3b),
          'README.md' => EditorDoc.readme(),
          _ => EditorDoc.empty(),
        },
      );

  bool _dirty(WsTab t) {
    if (t.content != WsContent.editor) return false;
    if (widget.live) return ref.watch(editorDirtyProvider(DocKey(widget.computerId!, t.id)));
    return _docs[t.id]?.dirty ?? (t.id == WsMock.listTs.id && widget.setup.listTsT3b);
  }

  /// Any user action ends the static T3 drag picture.
  void _act(void Function() f) {
    setState(() {
      _drag = null;
      f();
    });
    _keepPanes();
  }

  void _go(String location) {
    final router = GoRouter.maybeOf(context);
    if (router != null) router.go(location);
  }

  // --------------------------------------------------------------- rail
  void _togglePanel(SidePanel p) {
    _act(() {
      _panel = _panel == p ? null : p;
      // The rail's Search is "Search in files".
      if (p == SidePanel.search) _searchMode = SearchPanelMode.contents;
    });
    if (widget.live) {
      ref.read(tabletLayoutProvider.notifier).setPanel(switch (_panel) {
        null => TabletPanel.none,
        SidePanel.files => TabletPanel.files,
        SidePanel.search => TabletPanel.search,
        SidePanel.meters => TabletPanel.meters,
        SidePanel.outline => TabletPanel.outline,
      });
    }
  }

  void _toggleSplit() => _act(() {
        final a = _panes[0], b = _panes[1];
        if (_split) {
          // Off: tabs of the right panel move to the left panel.
          a.tabs.addAll(b.tabs);
          b.tabs.clear();
          _focus = 0;
        } else {
          // On: files and terminals go right; agent chats stay left.
          final keep = a.current;
          final moving = [for (final t in a.tabs) if (t.content != WsContent.chat && t != keep) t];
          if (moving.isEmpty && a.tabs.length > 1) moving.add(a.tabs.lastWhere((t) => t != keep));
          a.tabs.removeWhere(moving.contains);
          b.tabs.addAll(moving);
          a.active = keep == null ? 0 : a.tabs.indexOf(keep);
          b.active = 0;
        }
        _split = !_split;
        if (widget.live && ref.read(tabletLayoutProvider).split != _split) {
          ref.read(tabletLayoutProvider.notifier).toggleSplit();
        }
        _saveOrder();
      });

  void _toggleBar() => _act(() {
        _barHidden = !_barHidden;
        if (widget.live && ref.read(tabletLayoutProvider).hideFolderBar != _barHidden) {
          ref.read(tabletLayoutProvider.notifier).toggleFolderBar();
        }
      });

  // --------------------------------------------------------------- tabs
  void _select(int pane, int i) => _act(() {
        _panes[pane].active = i;
        _focus = pane;
      });

  void _removeTab(int pane, int i) {
    _act(() {
        final p = _panes[pane];
        final t = p.tabs.removeAt(i);
        if (t.content == WsContent.editor) {
          _docs.remove(t.id);
          if (widget.live) {
            ref.read(openFilesProvider(_editorFolder).notifier).close(t.id);
            _saveOrder();
          }
        }
        if (p.active >= i && p.active > 0) p.active--;
        if (pane == 1 && p.tabs.isEmpty && _split) _split = false;
      });
    _tellSplit();
  }

  /// ✕ on a tab: a file closes; a session asks Keep running / Stop session.
  Future<void> _close(int pane, int i) async {
    final t = _panes[pane].tabs[i];
    if (t.content == WsContent.editor) {
      // Unsaved edits: Save / Discard / Cancel first.
      if (widget.live &&
          !await confirmCloseEditorTab(context, ref, computer: widget.computerId!, root: widget.root!, path: t.id)) {
        return;
      }
      if (!mounted) return;
      final at = _panes[pane].tabs.indexWhere((x) => x.id == t.id);
      if (at >= 0) _removeTab(pane, at);
      return;
    }
    final live = _liveSessions[t.id];
    final cid = widget.computerId;
    final canStop = live == null || cid == null || !_viewOnly;
    final choice = await showCloseSessionDialog(context, live?.name ?? t.look.label, canStop: canStop);
    if (choice == null || !mounted) return;
    if (live == null || cid == null) {
      // Mock tab: both choices take it off the list.
      final at = _panes[pane].tabs.indexWhere((x) => x.id == t.id);
      if (at >= 0) _removeTab(pane, at);
      return;
    }
    switch (choice) {
      case CloseSessionChoice.keepRunning:
        await ref.read(sessionsLocalProvider).setHidden(live.key, true);
      case CloseSessionChoice.stop:
        try {
          ref.read(sessionActionsProvider).close(live.key);
        } on SessionActionError {
          return; // offline or view-only: the tab stays
        }
        setState(() => _stopped.add(live.id));
    }
    if (!mounted) return;
    final at = _panes[pane].tabs.indexWhere((x) => x.id == t.id);
    if (at >= 0) _removeTab(pane, at);
  }

  void _reorder(int pane, int oldIndex, int newSlot) => _act(() {
        final p = _panes[pane];
        final cur = p.current;
        final t = p.tabs.removeAt(oldIndex);
        p.tabs.insert(newSlot > oldIndex ? newSlot - 1 : newSlot, t);
        if (cur != null) p.active = p.tabs.indexOf(cur);
        _saveOrder();
      });

  /// The dragged tab goes to the other panel, at [slot] (null = last), and is
  /// shown there. With one panel this splits it; a panel left without tabs
  /// closes.
  void _moveDragged([int? slot]) {
    final dragged = _dragged;
    if (dragged == null) return;
    final (from, id) = dragged;
    final a = _panes[from], b = _panes[1 - from];
    final i = a.tabs.indexWhere((t) => t.id == id);
    if (i < 0) return;
    _act(() {
      final shown = a.current;
      final t = a.tabs.removeAt(i);
      a.active = shown == t ? (i > 0 ? i - 1 : 0) : a.tabs.indexOf(shown!);
      final at = (slot ?? b.tabs.length).clamp(0, b.tabs.length);
      b.tabs.insert(at, t);
      b.active = at;
      if (_panes[0].tabs.isEmpty) {
        _panes[0].tabs.addAll(_panes[1].tabs);
        _panes[0].active = _panes[1].active;
        _panes[1].tabs.clear();
      }
      _split = _panes[1].tabs.isNotEmpty;
      _focus = _split ? 1 - from : 0;
    });
    _tellSplit();
    _saveOrder();
  }

  void _open(WsTab tab, {int? pane}) => _act(() {
        // Already open somewhere: activate it there.
        for (var k = 0; k < (_split ? 2 : 1); k++) {
          final i = _panes[k].tabs.indexWhere((t) => t.id == tab.id);
          if (i >= 0) {
            _panes[k].active = i;
            _focus = k;
            return;
          }
        }
        final k = pane ?? (_split ? _focus : 0);
        final p = _panes[k];
        final at = p.tabs.isEmpty ? 0 : p.active + 1;
        p.tabs.insert(at, tab);
        p.active = at;
        _focus = k;
      });

  /// Opens file [path] (absolute) of the live folder in a tab, and shows
  /// [line] (from 1) once it is open (search results).
  void _openLiveFile(String path, {int? line}) {
    _open(_liveFileTab(path));
    ref.read(openFilesProvider(_editorFolder).notifier).open(path);
    _saveOrder();
    if (line != null && line > 0) {
      // After the frame that builds the tab's editor (it listens for it).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(editorSessionProvider(DocKey(widget.computerId!, path))).reveal(line);
      });
    }
  }

  /// A file or folder was renamed ([to]) or deleted ([to] null) from the
  /// Files panel: its tabs (and those under it) follow or close.
  void _pathChanged(String from, String? to) {
    String? moved(String id) {
      if (id == from) return to;
      if (id.startsWith('$from/')) return to == null ? null : '$to${id.substring(from.length)}';
      return id;
    }

    final files = ref.read(openFilesProvider(_editorFolder).notifier);
    _act(() {
      for (final p in _panes) {
        final cur = p.current;
        for (var i = p.tabs.length - 1; i >= 0; i--) {
          final t = p.tabs[i];
          if (t.content != WsContent.editor) continue;
          final next = moved(t.id);
          if (next == t.id) continue;
          if (next == null) {
            p.tabs.removeAt(i);
            files.close(t.id);
          } else {
            p.tabs[i] = _liveFileTab(next);
            files.rename(t.id, next);
          }
        }
        if (cur != null) {
          final i = p.tabs.indexWhere((t) => t.id == (moved(cur.id) ?? ''));
          p.active = i >= 0 ? i : p.active.clamp(0, p.tabs.isEmpty ? 0 : p.tabs.length - 1);
        }
      }
      if (_split && _panes[1].tabs.isEmpty) _split = false;
    });
    _tellSplit();
    _saveOrder();
  }

  Future<void> _quickOpen() async {
    final t = await showQuickOpen(context, computerId: widget.computerId!, root: widget.root!);
    if (t != null && mounted) _openLiveFile(t.path);
  }

  void _openPath(String path) {
    final tab = switch (path) {
      'src/chats/list.ts' => WsMock.listTs,
      'README.md' => WsMock.readme,
      _ => WsMock.fileTab(path),
    };
    _open(tab);
  }

  bool get _canAdd {
    if (!widget.live) return true;
    final c = ref.watch(sessionsOfComputerProvider(widget.computerId!));
    return c != null && c.online && !c.playdownClosed;
  }

  void _addMenu(int pane, BuildContext anchor) {
    final box = anchor.findRenderObject() as RenderBox?;
    final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final width = MediaQuery.sizeOf(context).width;
    showPdMenu(
      context,
      right: (width - origin.dx - 230).clamp(8.0, width),
      top: origin.dy + 40,
      entries: [
        if (!widget.live)
          PdMenuEntry.item(
            icon: PdIcons.chat,
            label: WsMock.addMenuNewSession,
            onTap: () => _open(WsMock.newSession(), pane: pane),
          )
        else if (!_viewOnly)
          PdMenuEntry.item(
            icon: PdIcons.chat,
            label: WsMock.addMenuNewSession,
            onTap: () => showNewSessionDialog(context, computerId: widget.computerId, root: widget.root),
          ),
        PdMenuEntry.item(
          icon: PdIcons.file,
          label: WsMock.addMenuOpenFile,
          onTap: widget.live ? _quickOpen : () => _act(() => _panel = SidePanel.files),
        ),
      ],
    );
  }

  // ----------------------------------------------------------- building
  Widget _sidePanel(SidePanel p) {
    final active = _panes[_focus].current;
    if (widget.live) {
      final cid = widget.computerId!, root = widget.root!;
      final editing = active?.content == WsContent.editor ? active!.id : null;
      switch (p) {
        case SidePanel.files:
          return LiveFilesPanel(
            computerId: cid,
            root: root,
            header: _folderName,
            activePath: editing,
            onOpenFile: _openLiveFile,
            onSearch: () {
              _act(() {
                _searchMode = SearchPanelMode.files;
                _panel = SidePanel.search;
              });
              ref.read(tabletLayoutProvider.notifier).setPanel(TabletPanel.search);
            },
            onPathChanged: _pathChanged,
          );
        case SidePanel.search:
          return LiveSearchPanel(
            key: ValueKey('search-$_searchMode-$_searchGen'),
            computerId: cid,
            root: root,
            initialMode: _searchMode,
            initialQuery: _searchQuery,
            onOpen: (t) => _openLiveFile(t.path, line: t.line),
          );
        case SidePanel.outline:
          return LiveOutlinePanel(docKey: editing == null ? null : DocKey(cid, editing));
        case SidePanel.meters:
          // W5-A: live CPU / RAM, processes, limits, and the focused
          // pane's session meters.
          return LiveMetersPanel(
            computerId: cid,
            sessionId: active == null ? null : _liveSessions[active.id]?.id,
          );
      }
    }
    switch (p) {
      case SidePanel.files:
        return FilesPanel(
          header: _folder.id == Mock.webApp.id ? Mock.treeHeader : _folder.name,
          entries: Mock.treeT3,
          creatingFile: _creatingFile,
          activePath: active?.content == WsContent.editor ? active!.id : null,
          onOpenFile: _openPath,
          onNewFile: () => _act(() => _creatingFile = !_creatingFile),
          onSearch: () => _act(() => _panel = SidePanel.search),
        );
      case SidePanel.search:
        return const SearchPanel();
      case SidePanel.meters:
        return MetersPanel(
          computer: _computer,
          meters: Mock.sessionMeters,
          limits: Mock.claudeLimits,
          processes: Mock.processes,
        );
      case SidePanel.outline:
        final isList = active?.id == WsMock.listTs.id;
        return OutlinePanel(
          fileName: active?.content == WsContent.editor ? active!.look.label : null,
          symbols: isList
              ? [
                  for (var i = 0; i < Mock.outlineT3b.length; i++)
                    OutlineSymbol(Mock.outlineT3b[i].name, selected: i == _outlineSelected),
                ]
              : const [],
          onSelect: (i) => _act(() => _outlineSelected = i),
        );
    }
  }

  Widget _content(int k, WsTab? tab) {
    if (tab == null) {
      if (!widget.live || k != 0) return const SizedBox.expand();
      final cid = widget.computerId!;
      final c = ref.watch(sessionsOfComputerProvider(cid));
      final viewOnly = c?.viewOnly ?? false;
      return TabletEmptyFolder(
        online: c?.online ?? false,
        playdownClosed: c?.playdownClosed ?? false,
        computerName: c?.name ?? '',
        onNewSession: viewOnly ? null : () => showNewSessionDialog(context, computerId: cid, root: widget.root),
      );
    }
    final liveSession = _liveSessions[tab.id];
    if (liveSession != null && tab.content == WsContent.terminal) {
      return TabletTerminalPane(computerId: widget.computerId!, sessionId: liveSession.id);
    }
    switch (tab.content) {
      case WsContent.chat:
        final live = tab.live;
        if (live != null) {
          final centered = _split ? null : (_panel == null ? 800.0 : 740.0);
          return LiveChatBody(
            key: ValueKey('live-${tab.id}-$k'),
            chat: live,
            centeredWidth: centered,
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: _panel == null ? 12 : 10),
          );
        }
        final items = _chats.putIfAbsent(tab.id, () => <ChatItem>[]);
        return ChatPane(
          key: ValueKey('chat-${tab.id}-$k'),
          items: items,
          centeredWidth: _split ? null : (_panel == null ? 800 : 740),
          verticalPadding: _panel == null ? 12 : 10,
          permission: _permissions[tab.id],
          onPermission: (_) => _act(() => _permissions.remove(tab.id)),
          onSend: (text) => _act(() => items.add(UserMessage(text))),
        );
      case WsContent.terminal:
        return TerminalPane(lines: Mock.terminalT4);
      case WsContent.editor:
        if (widget.live) {
          return LiveEditorPane(
            key: ValueKey('editor-${tab.id}'),
            computer: widget.computerId!,
            root: widget.root!,
            path: tab.id,
          );
        }
        return EditorPane(
          key: ValueKey('editor-${tab.id}'),
          doc: _doc(tab.id),
          onChanged: () => _act(() {}),
          onSend: () => _act(() {
            final d = _doc(tab.id);
            d.notes = 0;
            d.annotate = false;
            d.lines = [for (final l in d.lines) l.note == null ? l : CodeLine(l.number, l.tokens)];
            _open(WsMock.wave);
          }),
        );
    }
  }

  /// Cells before panel [k]'s tabs in its strip (the folder's name).
  int _labelCells(int k) => _barHidden && k == 0 ? 1 : 0;

  /// Over panel [k]'s content while a tab is dragged: the other panel's
  /// content takes it; with one panel its right half does (split).
  Widget? _dropZone(int k) {
    final dragged = _dragged;
    if (dragged == null || (_split ? dragged.$1 == k : _panes[0].tabs.length < 2)) return null;
    return PaneDropZone(pane: k, split: _split, onDrop: _moveDragged);
  }

  Widget _pane(int k) {
    final p = _panes[k];
    final current = p.current;
    final terminal = current?.content == WsContent.terminal;
    final views = <WorkspaceTab>[
      if (_barHidden && k == 0) WorkspaceTab(kind: WorkspaceTabKind.folderLabel, label: _folderName),
      for (var i = 0; i < p.tabs.length; i++)
        p.tabs[i].view(active: i == p.active, narrow: _split, dirty: _dirty(p.tabs[i])),
      // No "+" while the computer is offline or Playdown is closed there:
      // nothing it offers (new session, files) can reach the computer.
      if (_canAdd) const WorkspaceTab(kind: WorkspaceTabKind.add),
    ];
    final offset = _labelCells(k);
    final drag = k == 0 ? _drag : null;
    final box = ColoredBox(
      color: terminal ? PdColors.terminalBg : PdColors.bg,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Builder(
                builder: (context) => PdTabStrip(
                  tabs: views,
                  background: terminal ? PdColors.bg : null,
                  dropLineBefore: drag == null ? null : drag.dropBefore + offset,
                  onSelect: (i) => i >= offset ? _select(k, i - offset) : null,
                  onClose: (i) => i >= offset ? _close(k, i - offset) : null,
                  onAdd: () => _addMenu(k, context),
                  stripId: k,
                  onDragging: (i) {
                    if (mounted) setState(() => _dragged = i == null ? null : (k, p.tabs[i - offset].id));
                  },
                  onMoveIn: (_, n) => _moveDragged((n - offset).clamp(0, p.tabs.length)),
                  onReorder: (o, n) {
                    if (o < offset || o - offset >= p.tabs.length) return;
                    _reorder(k, o - offset, (n - offset).clamp(0, p.tabs.length));
                  },
                ),
              ),
              Expanded(child: Stack(children: [Positioned.fill(child: _content(k, current)), ?_dropZone(k)])),
            ],
          ),
          if (drag != null)
            Positioned(left: drag.offset.dx, top: drag.offset.dy, child: PdTabDragGhost(tab: drag.tab.look)),
        ],
      ),
    );
    if (!widget.live) return box;
    // The session on this pane's active tab is on screen: no banner or toast
    // for it (NOTIF-2). A tab switch does not change the location, so the
    // pane reports it itself (W6-A R1).
    final shown = current == null ? null : _liveSessions[current.id];
    return OnScreenSessionsReporter(sessions: {?shown?.key}, child: box);
  }

  Widget _panels() {
    if (!_split) return _pane(0);
    return PanePair(
      fraction: _fraction,
      onFraction: (f) => setState(() => _fraction = f),
      first: _pane(0),
      second: _pane(1),
    );
  }

  Widget _body() {
    final p = _panel;
    if (p == null) return _panels();
    final w = _sideWidth[p] ?? p.defaultWidth;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: w, child: ColoredBox(color: PdColors.low, child: _sidePanel(p))),
        WsResizeHandle(onDrag: (dx) => setState(() => _sideWidth[p] = (w + dx).clamp(160.0, 420.0))),
        Expanded(child: _panels()),
      ],
    );
  }

  Widget _toastStack() {
    return Positioned(
      right: 12,
      top: 38,
      child: PdToastStack(children: [
        for (final n in _toasts)
          _Toast(
            key: ObjectKey(n),
            notification: n,
            live: widget.setup.liveToasts,
            onTap: () => _go(Routes.tFolder(n.where.split(' · ').last)),
            onClose: () => setState(() => _toasts.remove(n)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final FolderKey active;
    if (widget.live) {
      final sessions = ref.watch(folderSessionsProvider(_folderKey));
      final hidden = ref.watch(hiddenTabsProvider);
      ref.watch(liveFolderProvider(_folderKey));
      // While the link to the computer is down its sessions are not listed:
      // keep the tabs as they are (chat and terminal show offline and pick
      // up again on reconnect) instead of dropping them and losing the tab
      // the user was on. Playdown closed (link up) still clears them.
      final c = ref.watch(sessionsOfComputerProvider(widget.computerId!));
      final away = c != null && !c.online && !c.removed && sessions.isEmpty && _liveSessions.isNotEmpty;
      if (!away) _syncLive(sessions, hidden);
      active = _folderKey;
    } else {
      active = FolderKey(_folder.computerId, _folder.path);
    }
    final panel = _panel;
    // Transparent: the shell paints the background (painting it twice
    // changes the anti-aliased corners of the golden frame).
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          TabletShell(
            space: true,
            selected: panel == null ? null : _railOf(panel),
            splitOn: _split,
            barHidden: _barHidden,
            activeFolder: active,
            homeBadge: widget.setup.homeBadge,
            onPanel: (item) {
              final p = _sideOfRail(item);
              if (p != null) _togglePanel(p);
            },
            onSplit: _toggleSplit,
            onHideBar: _toggleBar,
            child: _body(),
          ),
          // `.toast { right: 12px; top: 38px }` from the top of the screen
          // (status bar included), level with the folder bar.
          if (_toasts.isNotEmpty) _toastStack(),
        ],
      ),
    );
  }
}

/// One tablet toast; "finished" toasts count down (green line) and close
/// themselves after 4 s when [live].
class _Toast extends StatefulWidget {
  const _Toast({super.key, required this.notification, required this.live, this.onTap, this.onClose});

  final InAppNotification notification;
  final bool live;
  final VoidCallback? onTap;
  final VoidCallback? onClose;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  AnimationController? _timer;

  @override
  void initState() {
    super.initState();
    final start = widget.notification.timerProgress;
    if (start != null && widget.live) {
      _timer = AnimationController(
        vsync: this,
        duration: Duration(milliseconds: (4000 * start).round()),
        value: 0,
      )
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) widget.onClose?.call();
        })
        ..forward();
    }
  }

  @override
  void dispose() {
    _timer?.dispose();
    super.dispose();
  }

  Widget _banner(double? progress) => WsToast(
        notification: widget.notification,
        timerProgress: progress,
        onTap: widget.onTap,
        onClose: widget.onClose,
      );

  @override
  Widget build(BuildContext context) {
    final start = widget.notification.timerProgress;
    final t = _timer;
    if (t == null) return _banner(start);
    return AnimatedBuilder(animation: t, builder: (_, _) => _banner(start! * (1 - t.value)));
  }
}

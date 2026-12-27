// T2 · New session dialog (580px): Computer column | Folder column,
// "What do you need?" Agent | Terminal, "Resume in <folder>" (agent only),
// Cancel / Start. Opened from "+" on the folder bar (another folder) or "+"
// in a folder's tab list (that folder preselected).
//
// SESS-5 (tablet), over the sessions data (W2-A):
// - Agent = a chat (`ui_open {ws}`, D-4); Terminal = `open {ws, agent:false}`.
//   Neither returns an id: the actions wait up to 8 s for the new session,
//   then the dialog opens its folder with that tab active. When none shows
//   up, or the start fails, the dialog stays open and says so above the
//   buttons.
// - Resume rows come from `ui_history` (two rows as drawn, "All" lists every
//   row; a row already open opens that session instead of a duplicate).
// - Offline computers are dimmed and cannot be picked; a view-only computer
//   offers only its open folders and starts nothing (D-5).
// - "Another folder…" asks for a path and opens it on the computer
//   (`workspace_open`, the computer screens' dialog), then selects it.
//
// Owner: W2-D (tablet home + workspace frame).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/icons.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../data/link/link.dart' show LinkState;
import '../../../../data/mock/fixtures.dart';
import '../../../../ui/chrome/chrome.dart';
import '../../../computers/ui/computer_view.dart' show kindLabel;
import '../../../computers/ui/dialogs.dart' show showOpenFolderDialog;
import '../../data/sessions.dart';
import 'tablet_sessions.dart';
import 'tablet_texts.dart';

/// Opens the New session dialog over the current tablet screen, with
/// computer [computerId] and folder ([computerId], [root]) preselected.
/// [folderId] (older callers, e.g. T5) picks the folder by its mock id,
/// `ws` label or root.
Future<void> showNewSessionDialog(BuildContext context, {String? computerId, String? root, String? folderId}) {
  return showPdDialog<void>(
    context,
    (ctx) => NewSessionDialog(computerId: computerId, root: root, folderId: folderId),
  );
}

/// The computer column subtitle: link kind, "Connecting…" or "offline".
String computerSubtitle(ComputerSessions c) {
  if (c.online) {
    final k = kindLabel(c.kind ?? '');
    return k.isEmpty ? 'Connected' : k;
  }
  if (c.state == LinkState.connecting) return TabletTexts.connectingShort;
  return TabletTexts.offline;
}

/// Resume rows shown before "All" (T2 draws two).
const resumeRowsShown = 2;

class NewSessionDialog extends ConsumerStatefulWidget {
  const NewSessionDialog({super.key, this.computerId, this.root, this.folderId});

  final String? computerId;
  final String? root;

  /// Folder by mock id, `ws` label or root (when [root] is not given).
  final String? folderId;

  @override
  ConsumerState<NewSessionDialog> createState() => _NewSessionDialogState();
}

class _NewSessionDialogState extends ConsumerState<NewSessionDialog> {
  String? _computer;
  String? _root;
  bool _terminal = false;
  bool _all = false;
  bool _starting = false;
  String _error = '';

  /// A folder opened through "Another folder…": select it once listed.
  String? _pendingWs;

  static const _rowPadding = EdgeInsets.symmetric(horizontal: PdSpace.s20, vertical: PdSpace.s8);

  @override
  void initState() {
    super.initState();
    _computer = widget.computerId;
    _root = widget.root;
  }

  bool get _live => ref.read(sessionsLiveProvider);

  String _pickComputer(List<ComputerSessions> computers) {
    final want = _computer;
    if (want != null && computers.any((c) => c.id == want)) return want;
    for (final c in computers) {
      if (c.online) return c.id;
    }
    return computers.isEmpty ? '' : computers.first.id;
  }

  void _go(String location) {
    final router = GoRouter.maybeOf(context);
    Navigator.of(context).pop();
    router?.go(location);
  }

  /// Runs a start / resume action, then opens the folder on the new session.
  /// Without a new session the dialog stays, with the reason.
  Future<void> _run(LiveFolder folder, Future<SessionKey?> Function() action) async {
    if (_starting) return;
    setState(() {
      _starting = true;
      _error = '';
    });
    try {
      final key = await action();
      if (!mounted) return;
      if (key == null) return _failed(TabletTexts.notStarted(folder.computerName));
      _go(folder.location(session: key.id));
    } on SessionActionError catch (e) {
      _failed(e.text);
    } catch (e) {
      _failed('$e');
    }
  }

  void _failed(String text) {
    if (!mounted) return;
    setState(() {
      _starting = false;
      _error = text;
    });
  }

  void _start(LiveFolder folder) {
    if (!_live) return _go(folder.location());
    final actions = ref.read(sessionActionsProvider);
    final ws = folder.ws!;
    _run(folder, () => _terminal ? actions.newTerminal(folder.computer, ws) : actions.newChat(folder.computer, ws: ws));
  }

  void _resume(LiveFolder folder, HistoryEntry e) {
    if (!_live) return _go(folder.location());
    if (e.rowId != null) return _go(folder.location(session: e.rowId));
    _run(folder, () => ref.read(sessionActionsProvider).resume(folder.computer, e, ws: folder.ws));
  }

  Future<void> _anotherFolder(String computerId) async {
    if (!_live) return;
    final ws = await showOpenFolderDialog(context, ref, computerId);
    if (ws == null || !mounted) return;
    setState(() => _pendingWs = ws);
  }

  Widget _tap(Widget child, VoidCallback? onTap) =>
      GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child);

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(PdSpace.s24, 0, PdSpace.s24, PdSpace.s8),
    child: Text(text, style: PdText.sheetSub),
  );

  /// "Resume in `folder`": the past chats of the folder, newest first.
  List<Widget> _resumeSection(LiveFolder folder, {required bool viewOnly}) {
    final page = ref.watch(sessionHistoryProvider(HistoryQuery(computer: folder.computer, ws: folder.ws, root: folder.root)));
    final now = _live ? DateTime.now() : mockNow;
    final entries = page.value?.entries ?? const <HistoryEntry>[];
    final label = PdSheetLabel(
      'Resume in ${folder.name}',
      action: entries.length > resumeRowsShown ? Mock.resumeAll : null,
      onAction: () => setState(() => _all = !_all),
    );
    if (page.hasError) {
      final e = page.error;
      return [label, _note(e is HistoryError ? e.text : '$e')];
    }
    if (!page.hasValue) return [label, _note(TabletTexts.loading)];
    if (entries.isEmpty) return [label, _note(TabletTexts.noHistory)];
    final shown = _all ? entries : entries.take(resumeRowsShown).toList();
    return [
      label,
      for (final e in shown)
        PdRow(
          title: e.displayTitle,
          subtitles: [e.line(now)],
          icon: PdIcons.history,
          titleSuffix: e.open ? Text('  ${TabletTexts.open}', style: PdText.sheetSub) : null,
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24, vertical: PdSpace.s6),
          opacity: viewOnly && !e.open ? .5 : 1,
          onTap: viewOnly && !e.open ? null : () => _resume(folder, e),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final computers = ref.watch(sessionsSnapshotProvider).computers;
    final computerId = _pickComputer(computers);
    final computer = computers.where((c) => c.id == computerId).firstOrNull;
    final viewOnly = computer?.viewOnly ?? false;
    final online = computer?.online ?? false;
    final folders = ref.watch(tabletOpenFoldersProvider(computerId));
    if (_pendingWs != null) {
      final opened = folders.where((f) => f.ws == _pendingWs).firstOrNull;
      if (opened != null) {
        _root = opened.root;
        _pendingWs = null;
      }
    }
    final byId = widget.folderId;
    if (_root == null && byId != null && computerId == widget.computerId) {
      _root = folders.where((f) => f.mockId == byId || f.ws == byId || f.root == byId).firstOrNull?.root;
    }
    final folder = folders.where((f) => f.root == _root).firstOrNull ?? folders.firstOrNull;
    final maxHeight = MediaQuery.sizeOf(context).height - 2 * PdSpace.s24;
    final canStart = folder != null && online && !viewOnly && !_starting;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: PdDialog(
        title: Mock.newSessionTitle,
        width: 580,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // flex 1 : 1.2 (CSS) = 5 : 6.
                        Expanded(
                          flex: 5,
                          child: DecoratedBox(
                            decoration: const BoxDecoration(
                              border: Border(right: BorderSide(color: PdColors.border)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const PdSheetLabel(Mock.computerLabel),
                                for (final c in computers)
                                  PdRow(
                                    title: c.name,
                                    subtitles: [computerSubtitle(c)],
                                    icon: PdIcons.pc,
                                    selected: c.id == computerId,
                                    padding: _rowPadding,
                                    opacity: c.online ? 1 : .5,
                                    onTap: c.online
                                        ? () => setState(() {
                                            _computer = c.id;
                                            _root = null;
                                            _all = false;
                                            _error = '';
                                          })
                                        : null,
                                  ),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 6,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const PdSheetLabel(Mock.folderLabel),
                              if (folders.isEmpty)
                                Padding(
                                  padding: _rowPadding,
                                  child: Text(
                                    computer?.playdownClosed ?? false
                                        ? TabletTexts.playdownClosed(computer!.name)
                                        : TabletTexts.noFolders,
                                    style: PdText.sheetSub,
                                  ),
                                ),
                              for (final f in folders)
                                PdRow(
                                  title: f.name,
                                  subtitles: [f.path],
                                  monoSubtitle: true,
                                  leading: PdRadio(selected: f.root == folder?.root),
                                  selected: f.root == folder?.root,
                                  padding: _rowPadding,
                                  onTap: () => setState(() {
                                    _root = f.root;
                                    _all = false;
                                    _error = '';
                                  }),
                                ),
                              if (!viewOnly)
                                PdRow(
                                  title: Mock.anotherFolder,
                                  titleColor: PdColors.primary,
                                  padding: _rowPadding,
                                  opacity: online || !_live ? 1 : .5,
                                  onTap: online && _live ? () => _anotherFolder(computerId) : () {},
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const PdSheetLabel(Mock.whatLabel),
                  PdSegmented(
                    selected: _terminal ? 1 : 0,
                    onChanged: (i) => setState(() => _terminal = i == 1),
                    segments: const [
                      PdSegment(Mock.kindAgent, icon: PdIcons.chat),
                      PdSegment(Mock.kindTerminal, icon: PdIcons.term),
                    ],
                  ),
                  if (!_terminal && folder != null && online) ..._resumeSection(folder, viewOnly: viewOnly),
                  if (viewOnly)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s12, PdSpace.s24, 0),
                      child: Text(TabletTexts.viewOnlyNote, style: PdText.sheetSub),
                    ),
                ],
              ),
            ),
          ),
          // Outside the scrolling part: a failure is always in view.
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s12, PdSpace.s24, 0),
              child: Semantics(
                liveRegion: true,
                child: Text(_error, style: PdText.sheetSub.copyWith(color: PdColors.danger)),
              ),
            ),
          PdFullButtons(
            row: true,
            children: [
              _tap(
                const PdButton(Mock.cancel, size: PdButtonSize.large, expand: true),
                () => Navigator.of(context).pop(),
              ),
              if (!viewOnly)
                _tap(
                  Opacity(
                    opacity: canStart || !_live ? 1 : .5,
                    child: PdButton.fill(
                      _starting ? TabletTexts.starting : (_terminal ? TabletTexts.startTerminal : Mock.startAgent),
                      size: PdButtonSize.large,
                      expand: true,
                    ),
                  ),
                  folder == null || !(canStart || !_live) ? null : () => _start(folder),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

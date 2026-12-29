// P3 · New session sheet
// Owner: W2-B (phone home + new session). Reference: design/reference/04-P3.png
// State of P1 (sheet); not a route.
//
// [NewSessionSheet] is the sheet P1's FAB opens (SESS-5). Three pages:
//   - New session: Where (Change → Where page), What do you need? (Agent =
//     chat UI, Terminal = plain terminal; D-4) and "Resume in <folder>"
//     (the folder's last three closed chats; hidden for Terminal; All → P3c).
//     Start: opens the folder on the computer first when it is not open,
//     asks for the session, waits up to 8 s for it and opens it (P4).
//     A resume row that is still open opens that session, not a duplicate.
//   - Where (P3b, p3b.dart): computer chips, its open folders, recent ones,
//     "Another folder…" → the folder page; "Use <folder>" comes back here.
//   - Another folder (widgets/another_folder.dart): a typed path, or the
//     folder browser when the computer has `list_dir` (S-D6a).
// [P3Screen] is the mockup picture: Sessions app bar, scrim, sheet.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../app/di/di.dart';
import '../../app/icons.dart';
import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/models.dart';
import '../../features/prefs/prefs_store.dart';
import '../../features/sessions/ui/phone/home_models.dart';
import '../../features/sessions/ui/phone/home_port.dart';
import '../../features/sessions/ui/phone/home_texts.dart';
import '../../ui/chrome/chrome.dart';
import 'mock_extra.dart';
import 'p3b.dart';
import 'widgets/another_folder.dart';
import 'widgets/common.dart';

class P3Screen extends StatelessWidget {
  const P3Screen({super.key});

  @override
  Widget build(BuildContext context) =>
      const PhoneASheetBackdrop(sheet: NewSessionSheet(inRoute: false));
}

enum NewSessionPage { newSession, where, another }

/// P3c's location for [folder] (`/resume?folder=…&cid=…`). A mock folder
/// keeps its mock id, so the gallery and the old router form still work.
String resumeLocation(FolderRef folder) {
  for (final f in Mock.folders) {
    if (f.computerId == folder.computerId && f.path == folder.root) {
      return '${Routes.resume}?folder=${Uri.encodeQueryComponent(f.id)}';
    }
  }
  return '${Routes.resume}?folder=${Uri.encodeQueryComponent(folder.root)}'
      '&cid=${Uri.encodeQueryComponent(folder.computerId)}';
}

class NewSessionSheet extends StatefulWidget {
  const NewSessionSheet({
    super.key,
    this.initialWhere,
    this.initialPage = NewSessionPage.newSession,
    this.initialPickerComputerId,
    this.inRoute = true,
  });

  /// Folder to start in; null = the last one used, else the first open one.
  final FolderRef? initialWhere;
  final NewSessionPage initialPage;

  /// Computer selected on the Where page when it starts there (P3b picture:
  /// Mac mini). Defaults to the current folder's computer.
  final String? initialPickerComputerId;

  /// True when shown with showPdSheet: leaving the sheet pops its route
  /// first. False for the static mockup pictures (P3 / P3b screens).
  final bool inRoute;

  @override
  State<NewSessionSheet> createState() => _NewSessionSheetState();
}

class _NewSessionSheetState extends State<NewSessionSheet> {
  late NewSessionPage _page = widget.initialPage;
  FolderRef? _where;
  SessionKind _kind = SessionKind.agent;

  // Where page selection (committed to _where by "Use <folder>").
  String? _pickComputerId;
  FolderRef? _pick;

  /// Folders typed or browsed to in this sheet (closed, listed under Recent).
  final List<HomeFolder> _typed = [];

  // Resume list of _where.
  HistoryPage? _history;
  String? _historyError;
  FolderRef? _historyFor;
  int _historyGen = 0;

  // Start / resume in flight.
  String? _busy;
  String? _error;

  @override
  void initState() {
    super.initState();
    _where = widget.initialWhere ?? context.read<DefaultWhereCubit>().state;
    _pickComputerId = widget.initialPickerComputerId ?? _where?.computerId ?? _firstComputerId();
    _pick = _pickComputerId == _where?.computerId ? _where : _defaultFolder(_pickComputerId);
    unawaited(_loadHistory());
  }

  String? _firstComputerId() {
    final computers = context.read<PhoneHomeComputersCubit>().state;
    for (final c in computers) {
      if (c.canStart) return c.id;
    }
    return computers.isEmpty ? null : computers.first.id;
  }

  List<HomeFolder> _folders() => [
    ...context.read<PhoneHomeFoldersCubit>().state,
    for (final t in _typed)
      if (!context.read<PhoneHomeFoldersCubit>().state.any((f) => f.ref == t.ref)) t,
  ];

  FolderRef? _defaultFolder(String? computerId) =>
      computerId == null ? null : WherePicker.defaultFolder(_folders(), computerId);

  PhoneSessionsPort get _port => context.read<PhoneSessionsPort>();

  HomeFolder _folder(FolderRef ref) => folderFor(_folders(), ref, home: _port.home(ref.computerId));

  HomeComputer? _computer(String id) => context.read<PhoneHomeComputerCubit>(id).state;

  Future<void> _loadHistory() async {
    final where = _where;
    final gen = ++_historyGen;
    _historyFor = where;
    _history = null;
    _historyError = null;
    if (where == null) return;
    final computer = _computer(where.computerId);
    if (computer == null || !computer.online) return;
    try {
      final page = await _port.history(_folder(where));
      if (!mounted || gen != _historyGen) return;
      setState(() => _history = page);
    } on HistoryTimeout {
      if (!mounted || gen != _historyGen) return;
      setState(() => _historyError = HomeTexts.historyTimeout);
    } on SessionsActionError catch (e) {
      if (!mounted || gen != _historyGen) return;
      setState(() => _historyError = e.text);
    } catch (e) {
      if (!mounted || gen != _historyGen) return;
      setState(() => _historyError = '$e');
    }
  }

  void _setWhere(FolderRef ref) {
    setState(() {
      _where = ref;
      _error = null;
      _page = NewSessionPage.newSession;
    });
    if (_historyFor != ref) unawaited(_loadHistory());
  }

  /// Leaves the sheet, then opens [location].
  void _leaveTo(String location) {
    final router = GoRouter.maybeOf(context);
    if (widget.inRoute) Navigator.of(context).pop();
    router?.push(location);
  }

  void _openWhere() {
    setState(() {
      _pickComputerId = _where?.computerId ?? _pickComputerId ?? _firstComputerId();
      _pick = _where ?? _defaultFolder(_pickComputerId);
      _page = NewSessionPage.where;
    });
  }

  /// The folder's window on the computer, opened first when it is not open.
  Future<String> _windowOf(HomeFolder f) async {
    if (f.open) return f.ws!;
    return _port.openFolder(f.computerId, f.root);
  }

  void _remember(HomeFolder f) {
    _port.rememberFolder(f.computerId, f.root);
    unawaited(context.read<PrefsStore>().set<FolderRef?>(lastWhereKey, f.ref));
  }

  Future<void> _run(String busyLabel, Future<String?> Function(HomeFolder f) action) async {
    final where = _where;
    if (where == null || _busy != null) return;
    final f = _folder(where);
    final computerName = _computer(where.computerId)?.name ?? '';
    setState(() {
      _busy = busyLabel;
      _error = null;
    });
    try {
      final sid = await action(f);
      if (!mounted) return;
      if (sid == null) {
        setState(() {
          _busy = null;
          _error = HomeTexts.notStarted(computerName);
        });
        return;
      }
      _remember(f);
      _leaveTo(Routes.sessionOf(where.computerId, sid));
    } on SessionsActionError catch (e) {
      _failed(e.text);
    } catch (e) {
      _failed('$e');
    }
  }

  void _failed(String text) {
    if (!mounted) return;
    setState(() {
      _busy = null;
      _error = text;
    });
  }

  void _start() {
    final agent = _kind == SessionKind.agent;
    _run(HomeTexts.starting, (f) async {
      final ws = await _windowOf(f);
      return agent ? _port.newChat(f.computerId, ws) : _port.newTerminal(f.computerId, ws);
    });
  }

  void _resume(HistoryEntry e) {
    final where = _where;
    if (where == null) return;
    final open = e.openId;
    if (open != null) {
      _leaveTo(Routes.sessionOf(where.computerId, open));
      return;
    }
    _run(HomeTexts.opening, (f) async => _port.resume(f.computerId, await _windowOf(f), e.id));
  }

  @override
  Widget build(BuildContext context) {
    switch (_page) {
      case NewSessionPage.where:
        return _wherePage();
      case NewSessionPage.another:
        final computer = _pickComputerId == null ? null : context.watch<PhoneHomeComputerCubit>(_pickComputerId!).state;
        return AnotherFolderPage(
          computerId: _pickComputerId ?? '',
          computerName: computer?.name ?? '',
          onCancel: () => setState(() => _page = NewSessionPage.where),
          onUse: (root) {
            final f = folderFor(_folders(), FolderRef(_pickComputerId!, root), home: _port.home(_pickComputerId!));
            if (!_typed.any((t) => t.ref == f.ref) && !f.open) _typed.add(f);
            _setWhere(f.ref);
          },
        );
      case NewSessionPage.newSession:
        return _newSessionPage();
    }
  }

  Widget _wherePage() => WherePicker(
    computerId: _pickComputerId,
    folder: _pick,
    extra: _typed,
    onComputer: (id) => setState(() {
      _pickComputerId = id;
      _pick = _defaultFolder(id);
    }),
    onFolder: (f) => setState(() => _pick = f),
    onUse: () {
      final pick = _pick;
      if (pick != null) _setWhere(pick);
    },
    onAnotherFolder: _pickComputerId == null ? null : () => setState(() => _page = NewSessionPage.another),
  );

  Widget _newSessionPage() {
    context.watch<PhoneHomeFoldersCubit>();
    final where = _where;
    final folder = where == null ? null : _folder(where);
    final computer = where == null ? null : context.watch<PhoneHomeComputerCubit>(where.computerId).state;
    final agent = _kind == SessionKind.agent;
    final busy = _busy != null;
    final canStart = folder != null && computer != null && computer.canStart && !busy;

    String? blockedNote;
    if (computer != null && !computer.canStart) {
      blockedNote = !computer.online
          ? HomeTexts.offline(computer.name)
          : computer.viewOnly
          ? HomeTexts.viewOnly
          : HomeTexts.closedOn(computer.name);
    }

    final resumeLabel = folder == null ? null : PhoneAMock.resumeIn(folder.name);
    final now = DateTime.now();

    final resumeRows = <Widget>[];
    if (agent && folder != null && computer != null && computer.online) {
      final page = _history;
      if (_historyError != null) {
        resumeRows.add(
          PdRow(
            title: _historyError!,
            titleColor: PdColors.muted,
            trailing: Text(HomeTexts.tryAgain, style: PdText.small.copyWith(color: PdColors.primary)),
            onTap: () => setState(() {
              unawaited(_loadHistory());
            }),
          ),
        );
      } else if (page == null) {
        resumeRows.add(PdRow(title: HomeTexts.loading, titleColor: PdColors.muted));
      } else {
        final closed = [
          for (final e in page.entries)
            if (!e.open) e,
        ];
        if (page.entries.isEmpty) {
          resumeRows.add(PdRow(title: HomeTexts.noHistory, titleColor: PdColors.muted));
        }
        for (final e in closed.take(3)) {
          resumeRows.add(
            PdRow(
              title: historyTitle(e),
              subtitles: [historyLine(e, now)],
              icon: PdIcons.history,
              onTap: busy || !canStart ? null : () => _resume(e),
            ),
          );
        }
      }
    }

    return PdSheet(
      title: Mock.newSessionTitle,
      bottomPadding: phoneASheetBottom(context),
      notice: _error == null && blockedNote == null
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s12, PdSpace.s24, 0),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _error ?? blockedNote!,
                  style: PdText.small.copyWith(color: _error != null ? PdColors.danger : PdColors.muted),
                ),
              ),
            ),
      children: [
        const PdSheetLabel(Mock.whereLabel),
        PdRow(
          title: folder?.name ?? HomeTexts.chooseFolder,
          subtitles: [if (folder != null) '${computer?.name ?? ''} · ${folder.path}'],
          icon: PdIcons.folder,
          selected: true,
          trailing: PdButton.text(
            Mock.whereChange,
            size: PdButtonSize.small,
            onPressed: busy ? null : _openWhere,
          ),
        ),
        const PdSheetLabel(Mock.whatLabel),
        PdSegmented(
          segments: const [
            PdSegment(Mock.kindAgent, icon: PdIcons.chat),
            PdSegment(Mock.kindTerminal, icon: PdIcons.term),
          ],
          selected: agent ? 0 : 1,
          onChanged: busy
              ? null
              : (i) => setState(() => _kind = i == 0 ? SessionKind.agent : SessionKind.terminal),
        ),
        if (agent && resumeLabel != null && where != null) ...[
          PdSheetLabel(
            resumeLabel,
            action: Mock.resumeAll,
            onAction: () => _leaveTo(resumeLocation(where)),
          ),
          ...resumeRows,
        ],
        PdFullButtons.primary(
          _busy ?? (agent ? Mock.startAgent : PhoneAMock.startTerminal),
          onPressed: canStart ? _start : null,
        ),
      ],
    );
  }
}

// T1 · Sessions (Home)
// Reference: design/reference/22-T1.png. Route screen (/t).
//
// Mockup: header row (padding 16px 16px 6px, "Sessions" 24px, 340px search, New session),
// `.sec` headers with padding-left 20, `.cards3` (3 columns, gap 10,
// padding 0 16) of tablet session cards.
//
// Live (SESS-2 tablet): every session of every online computer, in Needs you
// / Working / Idle (Idle collapsed). Needs-you cards have no buttons; a tap
// opens the session's folder with its tab active (and shows a hidden tab
// again). The search filters by name, folder and computer.
// Owner (wave 2): W2-D.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/shell/tablet_shell.dart' show RailItem;
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../app/icons.dart';
import '../../features/computers/ui/providers.dart' show arrivingComputerProvider, computerActionsProvider, offlineComputerProvider;
import '../../features/sessions/data/sessions.dart';
import '../../features/sessions/ui/phone/home_filter.dart' show HomeFilter;
import '../../features/sessions/ui/tablet/new_session_dialog.dart';
import '../../features/sessions/ui/tablet/tablet_filter.dart';
import '../../features/sessions/ui/tablet/tablet_sessions.dart';
import '../../features/sessions/ui/tablet/tablet_texts.dart';
import '../../ui/chrome/chrome.dart';
import '../phone_a/p2.dart' show FilterSheet;
import 'mock_extra.dart';
import 'widgets/tablet_scaffold.dart';
import 'widgets/tap.dart';

/// Sessions whose name, folder or computer contains [query] (any case).
List<LiveSession> searchSessions(List<LiveSession> sessions, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return sessions;
  return [
    for (final s in sessions)
      if (s.name.toLowerCase().contains(q) ||
          s.folderName.toLowerCase().contains(q) ||
          s.computerName.toLowerCase().contains(q))
        s,
  ];
}

class T1Screen extends ConsumerStatefulWidget {
  const T1Screen({super.key});

  @override
  ConsumerState<T1Screen> createState() => _T1ScreenState();
}

class _T1ScreenState extends ConsumerState<T1Screen> {
  bool _showIdle = false;
  TextEditingController? _search;
  final _focus = FocusNode();

  static const _secPadding = EdgeInsets.fromLTRB(20, PdSpace.s14, PdSpace.s6, PdSpace.s8);

  @override
  void dispose() {
    _search?.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _open(LiveSession s) {
    final local = ref.read(sessionsLocalProvider);
    if (local.isHidden(s.key)) local.setHidden(s.key, false);
    tabletGo(context, s.location);
  }

  Widget _card(LiveSession s, DateTime now) {
    final ask = s.status == SessionStatus.needsYou;
    return TaTap(
      onTap: () => _open(s),
      child: PdSessionCard(
        title: s.name,
        badge: s.badge,
        kind: s.agentIcon ? SessionKind.agent : SessionKind.terminal,
        status: s.status,
        where: s.where,
        faintSeparators: false,
        preview: ask ? s.preview : null,
        time: ask ? s.timeAt(now) : null,
        progress: s.status == SessionStatus.working ? s.progress : null,
        margin: EdgeInsets.zero,
      ),
    );
  }

  /// `.cards3`: rows of three equal cards, gap 10, padding 0 16.
  Widget _grid(List<LiveSession> sessions, DateTime now) {
    final rows = <Widget>[];
    for (var i = 0; i < sessions.length; i += 3) {
      if (i > 0) rows.add(const SizedBox(height: PdSpace.s10));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = 0; j < 3; j++) ...[
                if (j > 0) const SizedBox(width: PdSpace.s10),
                Expanded(child: i + j < sessions.length ? _card(sessions[i + j], now) : const SizedBox()),
              ],
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
    );
  }

  /// Every session T1 lists, before the filter and the search.
  List<LiveSession> _sessions(WidgetRef ref) => [
    ...ref.watch(liveSessionsProvider),
    // T1 says "Idle 2"; the shared fixtures have one idle session.
    if (!ref.watch(sessionsLiveProvider))
      for (final s in TabletAMock.extraIdleSessions) mockLiveSession(s),
  ];

  /// The P2 filter as a tablet dialog; "Show N sessions" applies it.
  Future<void> _openFilter() async {
    final current = ref.read(tabletFilterProvider);
    final result = await showPdDialog<HomeFilter>(
      context,
      (_) => Consumer(
        builder: (context, ref, _) {
          final all = _sessions(ref);
          return FilterSheet(
            initial: current,
            tablet: true,
            countOf: (f) => all.where((s) => !s.cached && tabletFilterMatches(f, s) && f.statuses.contains(s.status)).length,
          );
        },
      ),
    );
    if (result == null || !mounted) return;
    ref.read(tabletFilterProvider.notifier).set(result);
    setState(() => _showIdle = result.statuses.contains(SessionStatus.idle));
  }

  void _startSearch() {
    if (_search != null) return;
    setState(() => _search = TextEditingController());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The field's own focus node is inside [_focus].
      if (mounted) _focus.descendants.firstOrNull?.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(sessionsLiveProvider);
    final now = live ? DateTime.now() : mockNow;
    final all = _sessions(ref);
    final filter = ref.watch(tabletFilterProvider);
    final computers = ref.watch(sessionsSnapshotProvider).computers;
    bool picked(ComputerSessions c) => !filter.picksAny || filter.computers.contains(c.id);
    final closed = [
      for (final c in computers)
        if (c.playdownClosed && picked(c)) c.name,
    ];
    final sessions = searchSessions([
      for (final s in all)
        if (tabletFilterMatches(filter, s)) s,
    ], _search?.text ?? '');
    // Offline computers, and those whose list is not here yet: their last
    // sessions, under their name.
    List<LiveSession> keptOf(ComputerSessions c) => [
      for (final s in sessions)
        if (s.cached && s.computer == c.id) s,
    ];
    final away = [
      for (final c in computers)
        if (keptOf(c).isNotEmpty || (c.offline && picked(c))) c,
    ];
    final needsYou = [
      if (tabletSectionShown(filter, SessionStatus.needsYou))
        for (final s in sessions)
          if (s.status == SessionStatus.needsYou) s,
    ];
    final working = [
      if (tabletSectionShown(filter, SessionStatus.working))
        for (final s in sessions)
          if (s.status == SessionStatus.working) s,
    ];
    final byId = {for (final c in computers) c.id: c};
    final chips = <Widget>[
      for (final id in filter.computers)
        if (byId[id] != null)
          PdChip(
            byId[id]!.name,
            selected: true,
            icon: PdIcons.pc,
            onRemove: () => ref.read(tabletFilterProvider.notifier).set(filter.toggleComputer(id)),
          ),
      for (final f in filter.folders)
        if (byId[f.computerId] != null)
          PdChip(
            folderNameOf(f.root),
            selected: true,
            icon: PdIcons.folder,
            onRemove: () => ref.read(tabletFilterProvider.notifier).set(filter.toggleFolder(f)),
          ),
    ];
    final idle = [
      for (final s in sessions)
        if (!s.cached && (s.status == SessionStatus.idle || s.status == SessionStatus.finished)) s,
    ];

    return TabletScaffold(
      selected: RailItem.sessions,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: PdSpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(PdSpace.s16, PdSpace.s16, PdSpace.s16, PdSpace.s6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(Mock.t1Title, style: PdText.pageTitle.copyWith(fontSize: PdFontSize.s24), maxLines: 1),
                  ),
                  const SizedBox(width: PdSpace.s12),
                  TaTap(
                    onTap: _search == null ? _startSearch : null,
                    child: Focus(
                      focusNode: _focus,
                      skipTraversal: true,
                      canRequestFocus: false,
                      // The shell has no Scaffold; a TextField needs a Material.
                      child: Material(
                        type: MaterialType.transparency,
                        child: PdSearchField(
                          placeholder: Mock.t1Search,
                          margin: EdgeInsets.zero,
                          width: 340,
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          onTap: _search == null ? _startSearch : null,
                          filter: TaTap(
                            onTap: _openFilter,
                            child: PdFilterButton(label: Mock.t1Filter, count: chips.isEmpty ? null : chips.length),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: PdSpace.s12),
                  // Sessions has no folder bar, so no "+" of its own.
                  TaTap(
                    onTap: () => showNewSessionDialog(context),
                    child: const PdButton.fill(TabletTexts.newSession, icon: PdIcons.plus, size: PdButtonSize.small),
                  ),
                ],
              ),
            ),
            if (chips.isNotEmpty) PdChipRow(children: chips),
            for (final name in closed)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, PdSpace.s8, PdSpace.s16, 0),
                child: Text(TabletTexts.playdownClosed(name), style: PdText.small),
              ),
            if (tabletSectionShown(filter, SessionStatus.needsYou)) ...[
              PdSectionHeader(Mock.sectionNeedsYou, count: needsYou.length, warn: true, padding: _secPadding),
              _grid(needsYou, now),
            ],
            if (tabletSectionShown(filter, SessionStatus.working)) ...[
              PdSectionHeader(Mock.sectionWorking, count: working.length, padding: _secPadding),
              _grid(working, now),
            ],
            PdSectionHeader(
              Mock.sectionIdle,
              count: idle.length,
              trailing: _showIdle ? TabletAMock.hide : Mock.show,
              onTrailingTap: () => setState(() => _showIdle = !_showIdle),
              padding: const EdgeInsets.fromLTRB(20, PdSpace.s14, PdSpace.s6 + PdSpace.s16, PdSpace.s8),
            ),
            if (_showIdle) _grid(idle, now),
            for (final c in away) ...[
              PdOfflineBar(
                c.offline
                    ? ref.watch(offlineComputerProvider(c.id))?.line() ?? TabletTexts.offlineLine(c.name)
                    : '${c.name} · ${TabletTexts.connecting}',
                margin: const EdgeInsets.fromLTRB(PdSpace.s16, PdSpace.s14, PdSpace.s16, PdSpace.s8),
                onReconnect: c.offline ? () => ref.read(computerActionsProvider).retry(c.id) : null,
                busy: !c.offline || ref.watch(arrivingComputerProvider(c.id)),
              ),
              Opacity(opacity: .7, child: _grid(keptOf(c), now)),
            ],
          ],
        ),
      ),
    );
  }
}

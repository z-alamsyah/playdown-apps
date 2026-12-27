// P1 · Sessions (home)
// Owner: W2-B (phone home + new session). Reference: design/reference/01-P1.png
// Route screen (/, see lib/app/router.dart).
//
// Every session from every computer, grouped Needs you / Working / Idle (SESS-2).
// A blocked chat with a plain tool request has Allow / Deny on its card
// (SESS-3: full access and online only); any other card opens its session.
// Search and the filter (P2, chips) narrow the list (SESS-4); the FAB opens
// New session (P3 → P3b / P3c, SESS-5); Settings is on the toolbar.
//
// Data: lib/features/sessions/ui/phone/home_port.dart (mock fixtures unless
// the app wires the live sessions index).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/icons.dart';
import '../../app/router.dart';
import '../../app/shell/phone_shell.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/models.dart';
import '../../features/computers/ui/providers.dart' show arrivingComputerProvider, computerActionsProvider, offlineComputerProvider;
import '../../features/sessions/ui/phone/home_filter.dart';
import '../../features/sessions/ui/phone/home_models.dart';
import '../../features/sessions/ui/phone/home_port.dart';
import '../../features/sessions/ui/phone/home_texts.dart';
import '../../ui/chrome/chrome.dart';
import 'mock_extra.dart';
import 'p2.dart';
import 'p3.dart';
import 'widgets/common.dart';

/// How long an answered request stays hidden while its session still shows
/// the same request (the computer confirms by leaving `blocked`; a lost
/// answer brings the card back).
const answeredHold = Duration(seconds: 15);

class P1Screen extends ConsumerStatefulWidget {
  const P1Screen({super.key, this.clock});

  /// Time source for the card times (tests).
  final DateTime Function()? clock;

  @override
  ConsumerState<P1Screen> createState() => _P1ScreenState();
}

class _P1ScreenState extends ConsumerState<P1Screen> {
  final _search = TextEditingController();

  /// Answered requests: session key + req → when.
  final Map<String, DateTime> _answered = {};
  bool _showIdle = false;
  Timer? _tick;

  DateTime _now() => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _showIdle = ref.read(homeFilterProvider).statuses.contains(SessionStatus.idle);
    _search.addListener(() => setState(() {}));
    // Card times ("now", "2m") and answered holds move with the clock.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _openFilter() async {
    final current = ref.read(homeFilterProvider);
    final result = await showPdSheet<HomeFilter>(context, (_) => FilterSheet(initial: current));
    if (result == null || !mounted) return;
    ref.read(homeFilterProvider.notifier).set(result);
    // "Show N sessions" counts Idle sessions only when Idle is ticked, so the
    // Idle section opens then (and stays collapsed, as in the mockup, when not).
    setState(() => _showIdle = result.statuses.contains(SessionStatus.idle));
  }

  void _openNewSession() {
    showPdSheet<void>(context, (_) => const NewSessionSheet());
  }

  void _openSession(HomeSession s) => phoneAPush(context, Routes.sessionOf(s.computerId, s.id));

  String _answerKey(HomeSession s, String req) => '${s.key}/$req';

  bool _isAnswered(HomeSession s) {
    final req = s.pending?.req;
    if (req == null) return false;
    final at = _answered[_answerKey(s, req)];
    return at != null && _now().difference(at) < answeredHold;
  }

  void _answer(HomeSession s, {required bool allow}) {
    final req = s.pending!.req;
    final port = ref.read(phoneSessionsPortProvider);
    final key = _answerKey(s, req);
    setState(() => _answered[key] = _now());
    // Not sent (offline, view-only): the card comes back at once instead of
    // after the hold, and no error escapes unhandled.
    unawaited(
      (allow ? port.allow(s.computerId, s.id, req) : port.deny(s.computerId, s.id, req)).catchError((Object _) {
        if (mounted) setState(() => _answered.remove(key));
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(phoneHomeSessionsProvider);
    final computers = ref.watch(phoneHomeComputersProvider);
    final folders = ref.watch(phoneHomeFoldersProvider);
    final filter = ref.watch(homeFilterProvider);
    final needsYouAll = ref.watch(phoneNeedsYouCountProvider);
    final canWrite = ref.watch(phoneCanWriteProvider);
    final now = _now();

    // Answers confirmed by the computer (request gone) need no hold.
    _answered.removeWhere((k, at) => now.difference(at) >= answeredHold);

    final byId = {for (final c in computers) c.id: c};
    final folderNames = {for (final f in folders) f.ref: f.name};
    String computerName(HomeSession s) => byId[s.computerId]?.name ?? '';
    String folderName(HomeSession s) {
      final f = s.folder;
      if (f == null) return '';
      return folderNames[f] ?? folderNameOf(f.root);
    }

    final sections = homeSections(
      sessions,
      filter: filter,
      query: _search.text,
      computerName: computerName,
      folderName: folderName,
      hidden: _isAnswered,
    );

    Widget card(HomeSession s) {
      final ask = s.status == SessionStatus.needsYou;
      final c = byId[s.computerId];
      final canAnswer =
          ask && s.chat && (s.pending?.simple ?? false) && c != null && c.online && !c.viewOnly;
      final where = [computerName(s), folderName(s)].where((p) => p.isNotEmpty).join(' · ');
      return PdSessionCard(
        key: ValueKey(s.key),
        title: s.title,
        kind: s.kind,
        status: s.status,
        badge: s.chat ? 'UI' : null,
        where: where,
        preview: sessionPreview(s, now: now),
        previewMuted: sessionPreviewMuted(s),
        progress: sessionProgress(s),
        time: ask ? null : sessionTime(s, now),
        allowLabel: canAnswer ? PhoneAMock.allow : null,
        denyLabel: canAnswer ? PhoneAMock.deny : null,
        onAllow: canAnswer ? () => _answer(s, allow: true) : null,
        onDeny: canAnswer ? () => _answer(s, allow: false) : null,
        onTap: () => _openSession(s),
      );
    }

    final chips = <Widget>[
      for (final id in filter.computers)
        if (byId[id] != null)
          PdChip(
            byId[id]!.name,
            selected: true,
            icon: PdIcons.pc,
            onRemove: () => ref.read(homeFilterProvider.notifier).set(filter.toggleComputer(id)),
          ),
      for (final f in filter.folders)
        if (byId[f.computerId] != null)
          PdChip(
            folderNames[f] ?? folderNameOf(f.root),
            selected: true,
            icon: PdIcons.folder,
            onRemove: () => ref.read(homeFilterProvider.notifier).set(filter.toggleFolder(f)),
          ),
    ];
    final filterCount = chips.length;

    final closed = [
      for (final c in computers)
        if (c.playdownClosed && (!filter.picksAny || filter.computers.contains(c.id))) c,
    ];

    // Offline computers, and those whose list is not here yet: their last
    // sessions, under their name.
    List<HomeSession> keptOf(HomeComputer c) => [for (final s in sections.offline) if (s.computerId == c.id) s];
    final away = [
      for (final c in computers)
        if (keptOf(c).isNotEmpty || (c.offline && (!filter.picksAny || filter.computers.contains(c.id)))) c,
    ];

    final list = <Widget>[
      for (final c in closed) _Note(HomeTexts.playdownClosed(c.name)),
      if (sections.needsYou.isNotEmpty) ...[
        PdSectionHeader(Mock.sectionNeedsYou, count: sections.needsYou.length, warn: true),
        for (final s in sections.needsYou) card(s),
      ],
      if (sections.working.isNotEmpty) ...[
        PdSectionHeader(Mock.sectionWorking, count: sections.working.length),
        for (final s in sections.working) card(s),
      ],
      if (sections.idle.isNotEmpty) ...[
        PdSectionHeader(
          Mock.sectionIdle,
          count: sections.idle.length,
          trailing: _showIdle ? PhoneAMock.hide : Mock.show,
          onTrailingTap: () => setState(() => _showIdle = !_showIdle),
        ),
        if (_showIdle)
          for (final s in sections.idle) card(s),
      ],
      for (final c in away) ...[
        PdOfflineBar(
          c.offline
              ? ref.watch(offlineComputerProvider(c.id))?.line() ?? HomeTexts.offline(c.name)
              : '${c.name} · ${HomeTexts.connecting}',
          margin: const EdgeInsets.only(top: PdSpace.s14, bottom: PdSpace.s8),
          onReconnect: c.offline ? () => ref.read(computerActionsProvider).retry(c.id) : null,
          busy: !c.offline || ref.watch(arrivingComputerProvider(c.id)),
        ),
        for (final s in keptOf(c)) Opacity(opacity: .7, child: card(s)),
      ],
      if (sections.isEmpty)
        _Note(
          sessions.isNotEmpty
              ? HomeTexts.noMatches
              : (computers.any((c) => c.online) || computers.isEmpty ? HomeTexts.noSessions : HomeTexts.connecting),
        ),
    ];

    return PhoneShell(
      tab: PhoneTab.sessions,
      sessionsBadge: needsYouAll == 0 ? null : needsYouAll,
      fab: canWrite ? PdFab(label: Mock.newSessionTitle, onPressed: _openNewSession) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PdAppBar(
            title: Mock.t1Title,
          ),
          // The text field needs a Material ancestor (PhoneShell paints a
          // plain box); transparency paints nothing.
          Material(
            type: MaterialType.transparency,
            child: PdSearchField(
              placeholder: Mock.t1Search,
              controller: _search,
              filter: PdFilterButton(
                count: filterCount == 0 ? null : filterCount,
                onPressed: _openFilter,
              ),
            ),
          ),
          if (chips.isNotEmpty) PdChipRow(children: chips),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(PdSpace.s12, 0, PdSpace.s12, 96),
              children: list,
            ),
          ),
        ],
      ),
    );
  }
}

/// A muted line in the list (empty state, Playdown closed on a computer).
class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(PdSpace.s6, PdSpace.s14, PdSpace.s6, PdSpace.s8),
    child: Text(text, style: PdText.small),
  );
}

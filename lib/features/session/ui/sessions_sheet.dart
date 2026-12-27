// The title's chevron on the session screen: every open session in a bottom
// sheet, as the cards of the Sessions page (kind, status, computer · folder,
// what it waits for or runs, since when). A tap switches to it.
//
// The list is the one a swipe goes through (sessionSwitcherProvider); the
// details come from the Sessions page's data, and a session that is not
// there yet shows its name, status and folder.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart' show Mock;
import '../../../data/models.dart' show SessionKind, SessionStatus;
import '../../../ui/chrome/chrome.dart';
import '../../sessions/ui/phone/home_models.dart' show HomeSession;
import '../../sessions/ui/phone/home_port.dart' show phoneHomeSessionsProvider;
import '../../sessions/ui/phone/home_texts.dart';
import '../data/providers.dart';
import '../data/session_shell.dart';
import 'session_texts.dart';

class OpenSessionsSheet extends ConsumerWidget {
  const OpenSessionsSheet({super.key, required this.current, required this.onPick});

  final SessionKey current;
  final ValueChanged<SessionKey> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chips = ref.watch(sessionSwitcherProvider(current)).chips;
    final details = {for (final s in ref.watch(phoneHomeSessionsProvider)) s.key: s};
    final now = DateTime.now();

    final groups = <SessionStatus, List<Widget>>{};
    for (final chip in chips) {
      final s = ref.watch(shellSessionProvider(chip.key));
      if (s == null) continue;
      final HomeSession? d = details['${s.computer}/${s.id}'];
      final group = switch (s.status) {
        SessionStatus.needsYou || SessionStatus.working => s.status,
        _ => SessionStatus.idle,
      };
      (groups[group] ??= []).add(
        PdSessionCard(
          key: ValueKey('open-session-${s.computer}/${s.id}'),
          title: s.name,
          kind: d?.kind ?? (s.isChat ? SessionKind.agent : SessionKind.terminal),
          status: s.status,
          badge: s.badge,
          where: [?s.computerName, ?s.folder].join(' · '),
          preview: d == null ? null : sessionPreview(d, now: now),
          previewMuted: d != null && sessionPreviewMuted(d),
          progress: d == null ? null : sessionProgress(d),
          time: d == null ? null : sessionTime(d, now),
          current: chip.selected,
          onTap: () => onPick(chip.key),
        ),
      );
    }

    return PdSheet(
      title: SessionTexts.openSessions(chips.length),
      bottomPadding: PdSpace.s26 + MediaQuery.paddingOf(context).bottom,
      children: [
        for (final (status, label) in const [
          (SessionStatus.needsYou, Mock.sectionNeedsYou),
          (SessionStatus.working, Mock.sectionWorking),
          (SessionStatus.idle, Mock.sectionIdle),
        ])
          if (groups[status] case final cards?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PdSectionHeader(label, count: cards.length, warn: status == SessionStatus.needsYou),
                  ...cards,
                ],
              ),
            ),
      ],
    );
  }
}

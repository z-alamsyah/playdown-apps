// Muted projects (SET-1): every project the computers list, by computer,
// with a switch that silences its alerts. Not drawn in the design (D-3):
// the Tauri "Projects" section (Settings.svelte) in the v5 settings rows.
// The phone opens it from P9 "Muted projects ›"; the tablet shows the list
// as its "Muted projects" section.
//
// Owner: W5-B (settings + theme).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../screens/phone_c/widgets/common.dart' show PcPage;
import '../../../ui/chrome/chrome.dart';
import '../data/settings_actions.dart';
import '../data/settings_providers.dart';
import 'settings_texts.dart';
import 'settings_widgets.dart' show settingsBack;

/// The list, with its own paddings (phone: 16; tablet: 0 on the left).
class MutedProjectsList extends ConsumerWidget {
  const MutedProjectsList({super.key, this.tablet = false});

  final bool tablet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(projectMuteGroupsProvider).where((g) => g.rows.isNotEmpty).toList();
    final act = ref.read(settingsActionsProvider);
    final side = tablet ? 0.0 : PdSpace.s16;
    final header = EdgeInsets.fromLTRB(side, PdSpace.s16, PdSpace.s16, PdSpace.s6);
    final row = EdgeInsets.fromLTRB(side, PdSpace.s10, PdSpace.s16, PdSpace.s10);
    final help = PdText.small.copyWith(height: PdLineHeight.settingsHelp);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, tablet ? 0 : PdSpace.s8, PdSpace.s16, PdSpace.s4),
          child: Text(groups.isEmpty ? SettingsTexts.mutedEmpty : SettingsTexts.mutedHelp, style: help),
        ),
        for (final g in groups) ...[
          PdSettingsHeader(g.name, padding: header),
          for (final r in g.rows)
            // A tap anywhere on the row toggles; the row reads to
            // accessibility as one toggle with its state (W5V-4).
            MergeSemantics(
              key: ValueKey('mute:${r.computer}:${r.root}'),
              child: Semantics(
                toggled: r.muted,
                child: PdSettingsRow(
                  title: r.name,
                  subtitle: r.path,
                  icon: r.muted ? PdIcons.mute : PdIcons.bell,
                  padding: row,
                  trailing: PdSwitch(value: r.muted, onChanged: (v) => act.setProjectMuted(r, v)),
                  onTap: () => act.setProjectMuted(r, !r.muted),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// The phone page (P9 "Muted projects ›").
class MutedProjectsPage extends StatelessWidget {
  const MutedProjectsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return PcPage(
      content: [
        PdAppBar(onBack: () => settingsBack(context), title: SettingsTexts.mutedTitle),
        Expanded(
          child: ListView(
            key: const ValueKey('muted-list'),
            padding: const EdgeInsets.only(bottom: 10),
            children: const [MutedProjectsList()],
          ),
        ),
      ],
    );
  }
}

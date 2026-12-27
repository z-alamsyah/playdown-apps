// P2 · Filter sheet
// Owner: W2-B (phone home + new session). Reference: design/reference/03-P2.png
// State of P1 (sheet); not a route.
//
// [FilterSheet] is the sheet body (P1's Filter button opens it with
// showPdSheet and gets the new [HomeFilter] back). Status chips, then every
// computer with its folders (open windows, then folders seen before; an
// offline computer keeps its last list, dimmed, with "offline"). Reset
// ticks every status and picks nothing; "Show N sessions" applies (SESS-4).
// [P2Screen] is the mockup picture: the Sessions app bar, the scrim and the
// sheet.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/models.dart';
import '../../features/sessions/ui/phone/home_filter.dart';
import '../../features/sessions/ui/phone/home_port.dart';
import '../../ui/chrome/chrome.dart';
import 'mock_extra.dart';
import 'widgets/common.dart';

class P2Screen extends StatelessWidget {
  const P2Screen({super.key});

  @override
  Widget build(BuildContext context) => PhoneASheetBackdrop(
    sheet: Consumer(
      builder: (context, ref, _) => FilterSheet(initial: ref.watch(homeFilterProvider), onApply: (_) {}),
    ),
  );
}

/// "offline" after an offline computer's name (from the mockup fixture).
final String _offlineTag = Mock.filterComputers.map((c) => c.$5).whereType<String>().first;

/// Filter sheet: status chips, then computers with their folders.
class FilterSheet extends ConsumerStatefulWidget {
  const FilterSheet({super.key, required this.initial, this.onApply, this.tablet = false, this.countOf});

  final HomeFilter initial;

  /// The "Show N sessions" count for a filter. Defaults to the phone's
  /// sessions; T1 passes its own so N matches the cards it then shows.
  final int Function(HomeFilter)? countOf;

  /// The tablet's T1 Filter: the same model in a centred dialog (480 px,
  /// "Reset" next to "Show N sessions"; the design draws no tablet filter, D-3).
  final bool tablet;

  /// Called with the new filter by "Show N sessions". Defaults to popping
  /// the sheet route with the filter as its result.
  final ValueChanged<HomeFilter>? onApply;

  @override
  ConsumerState<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<FilterSheet> {
  late HomeFilter _f = widget.initial;

  /// Computers whose folder list is open: those with a picked folder, else
  /// the first computer (MacBook Kerja in the mockup).
  late final Set<String> _expanded = () {
    final computers = ref.read(phoneHomeComputersProvider);
    final withPick = {for (final f in widget.initial.folders) f.computerId};
    final open = {
      for (final c in computers)
        if (withPick.contains(c.id)) c.id,
    };
    if (open.isEmpty && computers.isNotEmpty) open.add(computers.first.id);
    return open;
  }();

  void _apply() {
    final cb = widget.onApply;
    if (cb != null) {
      cb(_f);
    } else {
      Navigator.of(context).pop(_f);
    }
  }

  @override
  Widget build(BuildContext context) {
    final computers = ref.watch(phoneHomeComputersProvider);
    final folders = ref.watch(phoneHomeFoldersProvider);
    final sessions = ref.watch(phoneHomeSessionsProvider);

    final shown = widget.countOf?.call(_f) ?? sessions.where(_f.counts).length;
    final applyLabel = PhoneAMock.showSessions(shown);

    const statuses = [SessionStatus.needsYou, SessionStatus.working, SessionStatus.idle];

    final tree = <Widget>[];
    for (var i = 0; i < computers.length; i++) {
      final c = computers[i];
      final open = _expanded.contains(c.id);
      final own = [
        for (final f in folders)
          if (f.computerId == c.id) f,
      ];
      void toggle() => setState(() => _f = _f.toggleComputer(c.id));
      tree.add(
        PdCheckRow(
          checked: _f.computers.contains(c.id),
          title: c.name,
          computer: true,
          dot: c.online ? Dot.ok : Dot.off,
          note: c.online ? null : _offlineTag,
          dimmed: !c.online,
          expand: open ? PdExpand.expanded : PdExpand.collapsed,
          // The mockup gives the row after an open folder list 2px more top.
          padding: i > 0 && _expanded.contains(computers[i - 1].id)
              ? const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s6, PdSpace.s24, PdSpace.s4)
              : null,
          onChanged: (_) => toggle(),
          onTap: c.online ? toggle : null,
          onExpand: () => setState(() => open ? _expanded.remove(c.id) : _expanded.add(c.id)),
        ),
      );
      if (open) {
        for (final f in own) {
          void toggleFolder() => setState(() => _f = _f.toggleFolder(f.ref));
          tree.add(
            PdCheckRow(
              checked: _f.folders.contains(f.ref),
              title: f.name,
              subtitle: f.path,
              count: f.sessions,
              indent: true,
              onChanged: (_) => toggleFolder(),
              onTap: toggleFolder,
            ),
          );
        }
      }
    }

    final statusChips = PdChipRow(
      wrap: true,
      padding: const EdgeInsets.fromLTRB(PdSpace.s24, 0, PdSpace.s24, PdSpace.s2),
      children: [
        for (var i = 0; i < statuses.length; i++)
          PdChip(
            Mock.filterStatus[i].$1,
            selected: _f.statuses.contains(statuses[i]),
            onTap: () => setState(() => _f = _f.toggleStatus(statuses[i])),
          ),
      ],
    );
    final treeView = Flexible(
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: tree),
      ),
    );
    void reset() => setState(() => _f = HomeFilter.reset);

    if (widget.tablet) {
      final maxHeight = MediaQuery.sizeOf(context).height - 2 * PdSpace.s24;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: PdDialog(
          title: Mock.filterTitle,
          width: 480,
          children: [
            const PdSheetLabel(Mock.filterStatusLabel),
            statusChips,
            const PdSheetLabel(Mock.filterTreeLabel),
            treeView,
            PdFullButtons(
              row: true,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: reset,
                  child: const PdButton(Mock.filterReset, size: PdButtonSize.large, expand: true),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _apply,
                  child: PdButton.fill(applyLabel, size: PdButtonSize.large, expand: true),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return PdSheet(
      title: Mock.filterTitle,
      action: Mock.filterReset,
      onAction: reset,
      bottomPadding: phoneASheetBottom(context),
      children: [
        const PdSheetLabel(Mock.filterStatusLabel),
        statusChips,
        const PdSheetLabel(Mock.filterTreeLabel),
        treeView,
        PdFullButtons.primary(applyLabel, onPressed: _apply),
      ],
    );
  }
}

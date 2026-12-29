// Fidelity checks: P1 and T3 chrome rebuilt from chrome components only and
// rendered in the device frame, so the goldens can be compared with
// design/reference/01-P1.png and 24-T3.png via tool/compare.py:
//   python3 tool/compare.py test/goldens/chrome_replica_P1.png design/reference/01-P1.png
// These are not the real screens (the screen builders own those).
//
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';
import 'package:playdown_mobile/ui/chrome/gallery.dart';

import '../../support/golden.dart';

class _P1 extends StatelessWidget {
  const _P1();

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return ColoredBox(
      color: PdColors.bg,
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: pad.top),
          const PdAppBar(title: 'Sessions', actions: [PdIconButton(PdIcons.gear)]),
          const PdSearchField(placeholder: 'Search sessions', filter: PdFilterButton(count: 2)),
          PdChipRow(children: [
            PdChip('MacBook Kerja', selected: true, icon: PdIcons.pc, onRemove: () {}),
            PdChip('web-app', selected: true, icon: PdIcons.folder, onRemove: () {}),
          ]),
          const Expanded(
            child: ClipRect(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  PdSectionHeader('Needs you', count: 1, warn: true),
                  PdSessionCard(
                    title: 'Project module revamp',
                    badge: 'UI',
                    kind: SessionKind.agent,
                    status: SessionStatus.needsYou,
                    where: 'MacBook Kerja · web-app',
                    preview: 'Allow Bash: `pnpm test`?',
                    allowLabel: 'Allow',
                    denyLabel: 'Deny',
                  ),
                  PdSectionHeader('Working', count: 2),
                  PdSessionCard(
                    title: 'Wave 2 build',
                    badge: 'UI',
                    kind: SessionKind.agent,
                    status: SessionStatus.working,
                    where: 'MacBook Kerja · web-app',
                    preview: 'Workflow dg-wave · phase 3 of 7 · 1h 2m',
                    previewMuted: true,
                    progress: .43,
                  ),
                  PdSessionCard(
                    title: 'pnpm dev',
                    kind: SessionKind.terminal,
                    status: SessionStatus.working,
                    where: 'MacBook Kerja · web-app',
                    time: 'now',
                  ),
                  PdSectionHeader('Idle', count: 1, trailing: 'Show'),
                ]),
              ),
            ),
          ),
          const PdBottomNav(selected: 0, destinations: [
            PdNavDestination(icon: PdIcons.chat, label: 'Sessions', badge: 2),
            PdNavDestination(icon: PdIcons.pc, label: 'Computers'),
          ]),
          SizedBox(height: pad.bottom),
        ]),
        const Positioned(right: 16, bottom: 98, child: PdFab(label: 'New session')),
      ]),
    );
  }
}

class _T3 extends StatelessWidget {
  const _T3();

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return ColoredBox(
      color: PdColors.bg,
      child: Padding(
        padding: EdgeInsets.only(top: pad.top),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ChromeGallery.rail(selected: 'Files'),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              PdFolderBar(tabs: Mock.folderTabsT0),
              Expanded(
                child: PdSplitView(
                  initialStartWidth: 230,
                  start: ColoredBox(
                    color: PdColors.low,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const PdPanelHeader(
                        Mock.treeHeader,
                        padding: EdgeInsets.fromLTRB(14, 12, 10, 8),
                        actions: [(PdIcons.newfile, null), (PdIcons.newfolder, null), (PdIcons.search, null)],
                      ),
                      PdTree(children: [
                        for (final e in Mock.treeT3)
                          PdTreeRow(label: e.name, depth: e.depth, isDir: e.isDir, git: e.git, editing: e.editing),
                      ]),
                    ]),
                  ),
                  end: Stack(clipBehavior: Clip.none, children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      PdTabStrip(tabs: Mock.tabsT3, dropLineBefore: 2, onReorder: (_, _) {}),
                      const Spacer(),
                    ]),
                    const Positioned(left: 300, top: 26, child: PdTabDragGhost(tab: Mock.tabsT3Dragged)),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

void main() {
  testWidgets('chrome replica P1', (t) => goldenScreen(t, 'chrome_replica_P1', const _P1(), tablet: false, time: '14:02'));
  testWidgets('chrome replica T3', (t) => goldenScreen(t, 'chrome_replica_T3', const _T3(), tablet: true, time: '14:03'));
}

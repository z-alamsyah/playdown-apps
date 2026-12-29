// Tablet fidelity checks (see replica_test.dart): T1 header + cards, T3b
// editor bars + code + send bar, T3e toast stack.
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

Widget _shell(BuildContext context, String? sel, Widget body, {List<FolderTab> tabs = Mock.folderTabsT0}) {
  return ColoredBox(
    color: PdColors.bg,
    child: Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ChromeGallery.rail(selected: sel),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PdFolderBar(tabs: tabs),
            Expanded(child: body),
          ]),
        ),
      ]),
    ),
  );
}

class _T1 extends StatelessWidget {
  const _T1();
  @override
  Widget build(BuildContext context) {
    Widget grid(List<Widget> cards) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: i < cards.length ? cards[i] : const SizedBox()),
              ],
            ]),
          ),
        );
    return _shell(
      context,
      'Home',
      tabs: Mock.folderTabs,
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
          child: Row(children: [
            Expanded(child: Text('Sessions', style: PdText.pageTitle.copyWith(fontSize: 24))),
            const SizedBox(width: 12),
            const PdSearchField(
                placeholder: 'Search sessions', filter: PdFilterButton(), margin: EdgeInsets.zero, width: 340),
          ]),
        ),
        const PdSectionHeader('Needs you', count: 2, warn: true, padding: EdgeInsets.fromLTRB(20, 14, 6, 8)),
        grid(const [
          PdSessionCard(
            title: 'Project module revamp',
            badge: 'UI',
            kind: SessionKind.agent,
            status: SessionStatus.needsYou,
            where: 'MacBook Kerja · web-app',
            faintSeparators: false,
            preview: 'Allow Bash: `pnpm test`?',
            time: 'now',
            margin: EdgeInsets.zero,
          ),
          PdSessionCard(
            title: 'Release notes',
            kind: SessionKind.agent,
            status: SessionStatus.needsYou,
            where: 'Mac mini · playdown',
            faintSeparators: false,
            preview: 'Asks: "Ship 1.0.1 to the store?"',
            time: '2m',
            margin: EdgeInsets.zero,
          ),
        ]),
        const PdSectionHeader('Working', count: 3, padding: EdgeInsets.fromLTRB(20, 14, 6, 8)),
        grid(const [
          PdSessionCard(
            title: 'Wave 2 build',
            badge: 'UI',
            kind: SessionKind.agent,
            status: SessionStatus.working,
            where: 'MacBook Kerja · web-app',
            faintSeparators: false,
            progress: .43,
            margin: EdgeInsets.zero,
          ),
          PdSessionCard(
            title: 'pnpm dev',
            kind: SessionKind.terminal,
            status: SessionStatus.working,
            where: 'MacBook Kerja · web-app',
            faintSeparators: false,
            margin: EdgeInsets.zero,
          ),
          PdSessionCard(
            title: 'claude',
            kind: SessionKind.agent,
            status: SessionStatus.working,
            where: 'Mac mini · playdown-remote',
            faintSeparators: false,
            margin: EdgeInsets.zero,
          ),
        ]),
        const PdSectionHeader('Idle', count: 2, trailing: 'Show', padding: EdgeInsets.fromLTRB(20, 14, 22, 8)),
      ]),
    );
  }
}

class _T3b extends StatelessWidget {
  const _T3b();
  @override
  Widget build(BuildContext context) {
    return _shell(
      context,
      'Outline',
      PdSplitView(
        initialStartWidth: 200,
        start: ColoredBox(
          color: PdColors.low,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const PdPanelHeader(Mock.outlinePanelHeader),
            PdTree(children: [
              for (final s in Mock.outlineT3b) PdTreeRow(label: s.name, icon: PdIcons.list, selected: s.selected),
            ]),
          ]),
        ),
        end: Stack(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const PdTabStrip(tabs: Mock.tabsT3b),
            PdEditorToolbar(children: [
              const PdSegmented(
                small: true,
                width: 260,
                selected: 0,
                segments: [PdSegment('Edit'), PdSegment('Preview')],
              ),
              for (final t in Mock.editorTools) PdToolbarButton(label: t.$1, icon: PdIcons.byId[t.$2], on: t.$3),
              const Spacer(),
              const PdButton.fill(Mock.save, size: PdButtonSize.small),
              const PdIconButton(PdIcons.more),
            ]),
            const PdFindBar(
              query: Mock.findQuery,
              matchLabel: Mock.findCount,
              replaceHint: Mock.replacePlaceholder,
              replaceLabel: Mock.replace,
              replaceAllLabel: Mock.replaceAll,
            ),
            PdCodeView(lines: Mock.codeCanRead),
          ]),
          const Positioned(
            left: 14,
            right: 14,
            bottom: 14,
            child: PdSendBar(
              icon: PdIcons.comment,
              label: Mock.sendBarText,
              actions: [
                PdToolbarButton(label: Mock.sendBarClear),
                PdButton.fill(Mock.sendBarSend, size: PdButtonSize.small),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _T3e extends StatelessWidget {
  const _T3e();
  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      _shell(context, 'Files', const SizedBox()),
      Positioned(
        right: 12,
        top: 38,
        child: PdToastStack(children: [
          for (final n in Mock.toastsT3e) PdBanner.fromNotification(n, width: 360, closeSize: 16),
        ]),
      ),
    ]);
  }
}

void main() {
  testWidgets('chrome replica T1', (t) => goldenScreen(t, 'chrome_replica_T1', const _T1(), tablet: true, time: '14:02'));
  testWidgets('chrome replica T3b', (t) => goldenScreen(t, 'chrome_replica_T3b', const _T3b(), tablet: true, time: '14:04'));
  testWidgets('chrome replica T3e', (t) => goldenScreen(t, 'chrome_replica_T3e', const _T3e(), tablet: true, time: '14:03'));
}

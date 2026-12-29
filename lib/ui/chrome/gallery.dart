// Review gallery for every chrome component, filled with the mockup's own
// strings (from lib/data/mock/fixtures.dart where they exist). The golden
// tests in test/components/chrome/ render each section on its own.
//
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/models.dart';
import 'chrome.dart';

/// Phone sections are 344 wide (the phone app area), tablet ones 1160.
class ChromeGallery extends StatelessWidget {
  const ChromeGallery({super.key});

  static const double phoneWidth = 344;
  static const double tabletWidth = 1160;

  @override
  Widget build(BuildContext context) {
    final sections = <(String, Widget)>[
      ('Bars, search, chips, headers, buttons', bars()),
      ('Cards and banners', cards()),
      ('Sheets, rows, controls', sheets()),
      ('FAB, nav, menu, dialogs', overlays()),
      ('Meters', meters()),
      ('Settings', settings()),
      ('Files and code', files()),
      ('Tablet chrome', tablet()),
    ];
    return ColoredBox(
      color: PdColors.page,
      child: ListView(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 8, bottom: 40),
        children: [
          for (final s in sections) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
              child: Text(s.$1, style: PdText.appBarTitleSmall),
            ),
            SingleChildScrollView(scrollDirection: Axis.horizontal, child: s.$2),
          ],
        ],
      ),
    );
  }

  static Widget _caption(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
    child: Text(text, style: PdText.meta.copyWith(color: PdColors.newGreen)),
  );

  static Widget _phone(List<Widget> children) => Container(
    width: phoneWidth,
    color: PdColors.bg,
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
  );

  // ------------------------------------------------------------------ bars
  static Widget bars() => _phone([
    _caption('PdAppBar · P1'),
    PdAppBar(
      title: 'Sessions',
      actions: [PdIconButton(PdIcons.gear, onPressed: () {})],
    ),
    _caption('PdAppBar back + badge + chevron + actions · P4'),
    PdAppBar(
      onBack: () {},
      title: 'Wave 2 build',
      badge: 'UI',
      chevron: PdTitleChevron.closed,
      subtitle: const [PdIcons.pc, Mock.sessionHeaderSub],
      actions: const [PdIconButton(PdIcons.folder), PdIconButton(PdIcons.more)],
    ),
    _caption('chevron open · P4a / menu open (.ib.on) · P5'),
    PdAppBar(
      onBack: () {},
      title: 'Wave 2 build',
      badge: 'UI',
      chevron: PdTitleChevron.open,
      subtitle: const [PdIcons.pc, Mock.sessionHeaderSub],
      actions: const [PdIconButton(PdIcons.folder), PdIconButton(PdIcons.more, on: true)],
    ),
    _caption('dot subtitle · P7 / two icons · P7c / large back title · P9'),
    PdAppBar(
      onBack: () {},
      title: 'MacBook Kerja',
      subtitle: const [Dot.ok, 'Connected · Tailscale · Full access'],
      actions: const [PdIconButton(PdIcons.more)],
    ),
    PdAppBar(
      onBack: () {},
      title: 'web-app',
      subtitle: const [PdIcons.pc, 'MacBook Kerja ·', PdIcons.branch, 'feat/chats'],
      actions: const [PdIconButton(PdIcons.search), PdIconButton(PdIcons.more)],
    ),
    PdAppBar(onBack: () {}, title: 'Settings'),
    _caption('PdSearchField + PdFilterButton · P1, P3c'),
    const PdSearchField(placeholder: 'Search sessions', filter: PdFilterButton(count: 2)),
    const PdSearchField(placeholder: 'Search messages'),
    _caption('PdChipRow / PdChip removable · P1'),
    PdChipRow(
      children: [
        PdChip('MacBook Kerja', selected: true, icon: PdIcons.pc, onRemove: () {}),
        PdChip('web-app', selected: true, icon: PdIcons.folder, onRemove: () {}),
      ],
    ),
    _caption('selectable / dot chips · P2, P3b'),
    const PdChipRow(
      wrap: true,
      children: [PdChip('Needs you', selected: true), PdChip('Working', selected: true), PdChip('Idle')],
    ),
    const PdChipRow(
      children: [
        PdChip('MacBook Kerja', dot: Dot.ok),
        PdChip('Mac mini', dot: Dot.ok, selected: true),
        PdChip('Linux box', dot: Dot.off, dimmed: true),
      ],
    ),
    _caption('wrapping session chips · P4a'),
    PdChipRow(
      wrap: true,
      children: [for (final c in Mock.openSessionChips) PdChip(c.$1, dot: c.$2, selected: c.$3)],
    ),
    _caption('PdSectionHeader · P1'),
    const Padding(
      padding: EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PdSectionHeader('Needs you', count: 1, warn: true),
          PdSectionHeader('Working', count: 2),
          PdSectionHeader('Idle', count: 1, trailing: 'Show'),
        ],
      ),
    ),
    _caption('PdButton: fill / outlined / tonal / text / small · large'),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          PdButton.fill('Allow', onPressed: () {}),
          PdButton('Deny', onPressed: () {}),
          const PdButton.tonal('Files', icon: PdIcons.file, size: PdButtonSize.small),
          const PdButton('New', icon: PdIcons.plus, size: PdButtonSize.small),
          const PdButton.text('Change', size: PdButtonSize.small),
          const PdButton('Forget', size: PdButtonSize.small, foreground: PdColors.danger),
        ],
      ),
    ),
    PdFullButtons.primary('Pair a computer', onPressed: () {}),
  ]);

  // ----------------------------------------------------------------- cards
  static Widget cards() => _phone([
    _caption('PdSessionCard needs you + Allow/Deny · P1'),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PdSessionCard(
            title: 'Project module revamp',
            badge: 'UI',
            kind: SessionKind.agent,
            status: SessionStatus.needsYou,
            where: 'MacBook Kerja · web-app',
            preview: 'Allow Bash: `pnpm test`?',
            allowLabel: 'Allow',
            denyLabel: 'Deny',
            onAllow: () {},
            onDeny: () {},
          ),
          _caption('working + progress / terminal + time · P1'),
          const PdSessionCard(
            title: 'Wave 2 build',
            badge: 'UI',
            kind: SessionKind.agent,
            status: SessionStatus.working,
            where: 'MacBook Kerja · web-app',
            preview: 'Workflow dg-wave · phase 3 of 7 · 1h 2m',
            previewMuted: true,
            progress: .43,
          ),
          const PdSessionCard(
            title: 'pnpm dev',
            kind: SessionKind.terminal,
            status: SessionStatus.working,
            where: 'MacBook Kerja · web-app',
            time: 'now',
          ),
          _caption('tablet card (no buttons) · T1'),
          const PdSessionCard(
            title: 'Release notes',
            kind: SessionKind.agent,
            status: SessionStatus.needsYou,
            where: 'Mac mini · playdown',
            faintSeparators: false,
            preview: 'Asks: "Ship 1.0.1 to the store?"',
            time: '2m',
          ),
          _caption('PdCard + PdAvatar (computer) + current outline · T5'),
          const PdCard(
            current: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PdAvatar(icon: PdIcons.pc),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PdCardTitle('MacBook Kerja'),
                      SizedBox(height: 2),
                      PdWhere('Tailscale · Full access', dot: Dot.ok),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    _caption('PdBanner (phone, wraps) + PdMorePill · P1b'),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: PdBanner.fromNotification(Mock.toastP1b, wrapTitle: true, onClose: () {}),
    ),
    const SizedBox(height: 8),
    const Center(child: PdMorePill(Mock.toastMoreP1b)),
    _caption('PdToastStack (tablet, timer) · T3e'),
    Padding(
      padding: const EdgeInsets.only(right: 0),
      child: Align(
        alignment: Alignment.centerRight,
        child: PdToastStack(
          children: [for (final n in Mock.toastsT3e) PdBanner.fromNotification(n, width: 336, closeSize: 16)],
        ),
      ),
    ),
  ]);

  // ---------------------------------------------------------------- sheets
  static Widget sheets() => _phone([
    _caption('PdSheet + PdSheetLabel + PdCheckRow + PdFullButtons · P2'),
    PdSheet(
      title: Mock.filterTitle,
      action: Mock.filterReset,
      children: [
        const PdSheetLabel('Status'),
        const PdChipRow(
          wrap: true,
          padding: EdgeInsets.fromLTRB(24, 0, 24, 2),
          children: [PdChip('Needs you', selected: true), PdChip('Working', selected: true), PdChip('Idle')],
        ),
        const PdSheetLabel('Computers and folders'),
        const PdCheckRow(
          checked: true,
          title: 'MacBook Kerja',
          computer: true,
          dot: Dot.ok,
          expand: PdExpand.expanded,
        ),
        const PdCheckRow(checked: true, title: 'web-app', subtitle: '~/work/web-app', count: 4, indent: true),
        const PdCheckRow(
          checked: false,
          title: 'playdown',
          subtitle: '~/oss/playdown',
          count: 1,
          indent: true,
        ),
        const PdCheckRow(
          checked: false,
          title: 'Mac mini',
          computer: true,
          dot: Dot.ok,
          expand: PdExpand.collapsed,
          padding: EdgeInsets.fromLTRB(24, 6, 24, 4),
        ),
        const PdCheckRow(
          checked: false,
          title: 'Linux box',
          computer: true,
          note: 'offline',
          dot: Dot.off,
          expand: PdExpand.collapsed,
          dimmed: true,
        ),
        PdFullButtons.primary(Mock.filterApply, onPressed: () {}),
      ],
    ),
    _caption('PdRow selected icon + PdSegmented + label action · P3'),
    PdSheet(
      title: 'New session',
      children: [
        const PdSheetLabel('Where'),
        const PdRow(
          title: 'web-app',
          subtitles: ['MacBook Kerja · ~/work/web-app'],
          icon: PdIcons.folder,
          selected: true,
          trailing: PdButton.text('Change', size: PdButtonSize.small),
        ),
        const PdSheetLabel('What do you need?'),
        PdSegmented(
          segments: const [
            PdSegment('Agent', icon: PdIcons.chat),
            PdSegment('Terminal', icon: PdIcons.term),
          ],
          selected: 0,
          onChanged: (_) {},
        ),
        const PdSheetLabel('Resume in web-app', action: 'All'),
        const PdRow(
          title: 'Project module revamp',
          subtitles: ['Yesterday 21:40 · 142 messages'],
          icon: PdIcons.history,
        ),
      ],
    ),
    _caption('PdRadio rows · P3b'),
    PdRow(
      title: 'playdown',
      subtitles: const ['~/oss/playdown'],
      monoSubtitle: true,
      leading: const PdRadio(selected: true, surface: PdColors.sc),
      selected: true,
      trailing: Text('2 sessions', style: PdText.small),
    ),
    const PdRow(
      title: 'playdown-remote',
      subtitles: ['~/oss/playdown-remote'],
      monoSubtitle: true,
      leading: PdRadio(selected: false),
    ),
    _caption('mode rows: selected ✓, danger · P4c'),
    PdSheet(
      title: Mock.modeTitle,
      subtitle: Mock.modeSub,
      children: [
        for (final m in Mock.modes)
          PdRow(
            title: m.label,
            subtitles: [m.description],
            wrapSubtitle: true,
            icon: PdIcons.byId[m.iconId],
            selected: m.id == Mock.selectedMode,
            danger: m.danger,
            subtitleColor: m.danger ? PdColors.dangerSub : null,
            trailing: m.id == Mock.selectedMode ? const PdRowCheckMark() : null,
          ),
      ],
    ),
    _caption('PdStepSlider · P4d'),
    const PdSheetLabel('Effort · High', action: 'Auto'),
    PdStepSlider(labels: Mock.effortLevels, selected: Mock.effortSelected, onChanged: (_) {}),
    _caption('PdTiles · P4b'),
    PdSheet(
      title: Mock.addTitle,
      children: [
        PdTiles(
          columns: 4,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          items: [for (final t in Mock.addTiles) PdTileItem(icon: PdIcons.byId[t.$2]!, label: t.$1)],
        ),
      ],
    ),
  ]);

  // -------------------------------------------------------------- overlays
  static Widget overlays() => _phone([
    _caption('PdMenu · P5'),
    Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.only(right: 10),
        child: PdMenu(
          entries: [
            for (final e in Mock.sessionMenu)
              if (e == null)
                const PdMenuEntry.divider()
              else
                PdMenuEntry.item(icon: PdIcons.byId[e.$2], label: e.$1, danger: e.$3),
          ],
        ),
      ),
    ),
    _caption('PdFab · P1 / PdFabMenu + PdFabIcon · P7c'),
    Padding(
      padding: const EdgeInsets.only(right: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          PdFab(label: 'New session', onPressed: () {}),
          const SizedBox(height: 16),
          PdFabMenu(
            items: [for (final m in Mock.filesFabMenu) PdFabMenuItem(icon: PdIcons.byId[m.$2]!, label: m.$1)],
          ),
          const SizedBox(height: 16),
          PdFabIcon(onPressed: () {}),
        ],
      ),
    ),
    _caption('PdBottomNav + badge · P1 / P6'),
    PdBottomNav(
      selected: 0,
      onSelect: (_) {},
      destinations: const [
        PdNavDestination(icon: PdIcons.chat, label: 'Sessions', badge: 2),
        PdNavDestination(icon: PdIcons.pc, label: 'Computers'),
      ],
    ),
    const SizedBox(height: 8),
    const PdBottomNav(
      selected: 1,
      destinations: [
        PdNavDestination(icon: PdIcons.chat, label: 'Sessions', badge: 2),
        PdNavDestination(icon: PdIcons.pc, label: 'Computers'),
      ],
    ),
    _caption('PdSystemDialog · P0'),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: PdSystemDialog(
        icon: PdIcons.bell,
        title: const [
          TextSpan(text: 'Allow '),
          TextSpan(
            text: 'Playdown',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          TextSpan(text: ' to send you notifications?'),
        ],
        buttons: [
          PdSystemDialogButton(Mock.notifAllow, primary: true, onTap: () {}),
          PdSystemDialogButton(Mock.notifDeny, onTap: () {}),
        ],
      ),
    ),
    _caption('PdConfirmDialog (close a running session)'),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: PdConfirmDialog<int>(
        title: 'Close pnpm dev?',
        message: 'It is still running.',
        width: 328,
        onAction: (_) {},
        actions: const [
          PdDialogAction('Keep running', 0),
          PdDialogAction('Stop session', 1, style: PdButtonStyle.fill),
        ],
      ),
    ),
  ]);

  // ---------------------------------------------------------------- meters
  static Widget meters() => _phone([
    _caption('PdRingGauge big + PdMeterLegend · P7b'),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PdMeterCard(
            children: [
              const PdRings(
                children: [
                  PdRingGauge(percent: 23, label: 'CPU', caption: '10 cores', captionSub: 'Normal'),
                  PdRingGauge(percent: 78, label: 'RAM', caption: '25.0 / 32 GiB', captionSub: 'Busy'),
                ],
              ),
              PdMeterLegend(
                items: [
                  (PdColors.ok, Mock.meterLegend[0]),
                  (PdColors.warn, Mock.meterLegend[1]),
                  (PdColors.danger, Mock.meterLegend[2]),
                ],
              ),
            ],
          ),
          _caption('small rings + red · P5b / T4'),
          PdMeterCard(
            title: 'MacBook Kerja',
            trailingWidget: Text('More', style: PdText.small.copyWith(color: PdColors.primary)),
            children: const [
              PdRings(
                children: [
                  PdRingGauge(percent: 23, small: true, caption: 'CPU'),
                  PdRingGauge(percent: 78, small: true, caption: 'RAM'),
                  PdRingGauge(percent: 91, small: true, caption: 'GPU'),
                ],
              ),
            ],
          ),
          _caption('PdStatTiles + PdMeterLine + PdMeterBar · P5b'),
          PdMeterCard(
            title: 'This session',
            children: [
              const PdStatTiles(
                background: PdColors.highest,
                padding: EdgeInsets.fromLTRB(0, 4, 0, 6),
                tiles: [('240k', 'tokens'), (r'$0.42', 'cost'), ('1h 2m', 'running')],
              ),
              const PdMeterLine(label: 'Context used', value: '68%', valueColor: PdColors.warn),
              const PdMeterBar(68),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(Mock.sessionMeters.agentsLine, style: PdText.small),
              ),
            ],
          ),
          const PdMeterCard(
            title: 'Claude limits',
            children: [
              PdMeterLine(label: '5-hour', value: '72% · resets in 2h 10m', small: true),
              PdMeterBar(72),
              SizedBox(height: 8),
              PdMeterLine(label: 'Weekly', value: '41%', small: true),
              PdMeterBar(41),
            ],
          ),
          _caption('PdProcessRow + PdMiniBar · P7b'),
          PdMeterCard(
            title: 'Top processes',
            children: [
              for (var i = 0; i < Mock.processes.length; i++)
                PdProcessRow(name: Mock.processes[i].name, percent: Mock.processes[i].percent, first: i == 0),
            ],
          ),
          _caption('PdProgressBar · P1'),
          const PdProgressBar(.43),
        ],
      ),
    ),
  ]);

  // -------------------------------------------------------------- settings
  static Widget settings() => _phone([
    const PdSettingsHeader('Notifications'),
    PdOffCard(
      icon: PdIcons.bell,
      title: Mock.notificationsOffTitle,
      body: Mock.notificationsOffBody,
      action: PdButton.fill(Mock.turnOn, size: PdButtonSize.small, onPressed: () {}),
    ),
    const PdSettingsRow(
      title: 'Needs you',
      subtitle: 'A terminal or agent is waiting for an answer.',
      icon: PdIcons.bell,
      trailing: PdSwitch(value: true),
      dimmed: true,
    ),
    PdSettingsRow(
      title: 'Details on the lock screen',
      subtitle: 'Off: only "A session needs you".',
      icon: PdIcons.info,
      trailing: PdSwitch(value: false, onChanged: (_) {}),
    ),
    const PdSettingsRow(
      title: 'Muted projects',
      subtitle: '2 muted',
      icon: PdIcons.mute,
      trailing: PdChevron(),
    ),
    const PdSettingsHeader('Staying connected'),
    const PdSettingsRow(
      title: Mock.keepConnectedTitle,
      subtitle: Mock.keepConnectedSub,
      icon: PdIcons.link,
      trailing: PdSwitch(value: true),
    ),
    const PdNoteCard(
      spans: [
        TextSpan(text: Mock.batteryNote),
        TextSpan(
          text: Mock.batteryLink,
          style: TextStyle(color: PdColors.primary),
        ),
      ],
    ),
    const PdSettingsHeader('Appearance'),
    const PdThemePicker(
      tiles: [
        PdThemeTile(
          label: 'Auto',
          selected: true,
          preview: PdThemePreview(
            background: PdColors.themeLightBg,
            backgroundRight: PdColors.bg,
            accent: PdColors.primary,
            line: PdColors.muted,
          ),
        ),
        PdThemeTile(
          label: 'Dark',
          preview: PdThemePreview(background: PdColors.bg, accent: PdColors.primary, line: PdColors.border),
        ),
        PdThemeTile(
          label: 'Dimmed',
          preview: PdThemePreview(
            background: PdColors.themeDimmedBg,
            accent: PdColors.themeDimmedAccent,
            line: PdColors.themeDimmedLine,
          ),
        ),
        PdThemeTile(
          label: 'Light',
          preview: PdThemePreview(
            background: PdColors.themeWhite,
            accent: PdColors.themeLightAccent,
            line: PdColors.themeLightBorder,
            border: PdColors.themeLightBorder,
          ),
        ),
      ],
    ),
    _caption('tablet: PdNavRow · T6'),
    const PdNavRow(icon: PdIcons.bell, label: 'Notifications', trailing: 'on'),
    const PdNavRow(icon: PdIcons.palette, label: 'Appearance', selected: true),
    _caption('T6b: PdValueSlider, PdKbd, small PdSegmented'),
    PdSettingsRow(
      title: 'Text size',
      subtitle: '13 px',
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      trailing: PdValueSlider(value: .3, onChanged: (_) {}),
    ),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [for (final k in Mock.extraKeys) PdKbd(k), const PdKbd('Edit', dashed: true)],
      ),
    ),
    PdSettingsRow(
      title: 'Cursor',
      trailing: PdSegmented(
        small: true,
        width: 200,
        selected: 0,
        onChanged: (_) {},
        segments: const [PdSegment('Block'), PdSegment('Bar'), PdSegment('Line')],
      ),
    ),
  ]);

  // ----------------------------------------------------------------- files
  static Widget files() => _phone([
    _caption('PdBreadcrumb + PdFileRow · P7c'),
    const PdBreadcrumb(parts: Mock.crumbs),
    for (final f in Mock.filesInChats.take(6)) PdFileRow.entry(f, onTap: () {}),
    _caption('PdFileTabs · P8'),
    const PdFileTabs(labels: Mock.editorTabs, selected: Mock.editorActiveTab),
    PdCodeView(lines: Mock.codeListTs),
    _caption('PdPageTabs · P7'),
    PdPageTabs(labels: Mock.computerTabs, selected: 0, onSelect: (_) {}),
    _caption('PdPanelHeader + PdTreeRow (editing, git M) · T3'),
    Container(
      color: PdColors.low,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PdPanelHeader(
            Mock.treeHeader,
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
            actions: [(PdIcons.newfile, () {}), (PdIcons.newfolder, () {}), (PdIcons.search, () {})],
          ),
          PdTree(
            children: [
              for (final e in Mock.treeT3)
                PdTreeRow(label: e.name, depth: e.depth, isDir: e.isDir, git: e.git, editing: e.editing),
            ],
          ),
        ],
      ),
    ),
    _caption('outline rows with line numbers · P8'),
    PdTree(
      children: [
        for (final s in Mock.outlineP8)
          PdTreeRow(
            label: s.name,
            depth: s.depth,
            icon: PdIcons.list,
            selected: s.selected,
            trailingText: s.line?.toString(),
          ),
      ],
    ),
  ]);

  // ---------------------------------------------------------------- tablet
  static Widget tablet() {
    return Container(
      width: tabletWidth,
      color: PdColors.bg,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 700, child: rail(selected: 'Files')),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PdFolderBar(tabs: Mock.folderTabsT0, onSelect: (_) {}, onAdd: () {}),
                _caption('PdTabStrip with drop line + PdTabDragGhost · T3'),
                SizedBox(
                  height: 80,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      PdTabStrip(tabs: Mock.tabsT3, dropLineBefore: 2, onReorder: (_, _) {}),
                      const Positioned(left: 300, top: 26, child: PdTabDragGhost(tab: Mock.tabsT3Dragged)),
                    ],
                  ),
                ),
                _caption('active dirty file tab · T3b'),
                const PdTabStrip(tabs: Mock.tabsT3b),
                _caption('folder label + PdVerticalSeparator (bar hidden) · T3d'),
                const PdTabStrip(tabs: Mock.tabsT3d),
                _caption(
                  'PdSplitView + PdResizeHandle · T3c / PdEditorToolbar + PdFindBar + PdCodeView · T3b',
                ),
                SizedBox(
                  height: 330,
                  child: PdSplitView(
                    initialFraction: .7,
                    start: Stack(
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            PdEditorToolbar(
                              children: [
                                PdSegmented(
                                  small: true,
                                  width: 170,
                                  selected: 0,
                                  onChanged: (_) {},
                                  segments: const [PdSegment('Edit'), PdSegment('Preview')],
                                ),
                                for (final t in Mock.editorTools)
                                  PdToolbarButton(label: t.$1, icon: PdIcons.byId[t.$2], on: t.$3),
                                const Spacer(),
                                PdButton.fill(Mock.save, size: PdButtonSize.small, onPressed: () {}),
                                const PdIconButton(PdIcons.more),
                              ],
                            ),
                            const PdFindBar(
                              query: Mock.findQuery,
                              matchLabel: Mock.findCount,
                              replaceHint: Mock.replacePlaceholder,
                              replaceLabel: Mock.replace,
                              replaceAllLabel: Mock.replaceAll,
                            ),
                            Expanded(
                              child: ClipRect(
                                child: SingleChildScrollView(child: PdCodeView(lines: Mock.codeCanRead)),
                              ),
                            ),
                          ],
                        ),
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
                      ],
                    ),
                    end: Stack(
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const PdTabStrip(tabs: Mock.tabsT4Right),
                            Expanded(
                              child: ColoredBox(
                                color: PdColors.terminalBg,
                                child: PdTerminalView(lines: Mock.terminalT4),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The full tablet rail as on T1–T6 ([selected] is a rail label).
  static Widget rail({String? selected, bool splitOn = false, bool barHidden = false, int? badge = 2}) {
    PdRailItem item(String label, IconData icon, {int? b, int turns = 0}) => PdRailItem(
      icon: icon,
      label: label,
      selected: label == selected,
      badge: b,
      quarterTurns: turns,
      onTap: () {},
    );
    return PdRail(
      children: [
        item('Home', PdIcons.home, b: badge),
        const PdRailSeparator(),
        item('Files', PdIcons.file),
        item('Search', PdIcons.search),
        item('Meters', PdIcons.speed),
        item('Outline', PdIcons.list),
        const PdRailSpacer(),
        PdRailItem(icon: PdIcons.split, label: 'Split', toggled: splitOn, quarterTurns: 1, onTap: () {}),
        PdRailItem(
          icon: PdIcons.topbar,
          label: barHidden ? Mock.railShowBar : 'Hide bar',
          toggled: barHidden,
          onTap: () {},
        ),
        const PdRailSeparator(),
        item('Computers', PdIcons.pc),
        item('Settings', PdIcons.gear),
      ],
    );
  }
}

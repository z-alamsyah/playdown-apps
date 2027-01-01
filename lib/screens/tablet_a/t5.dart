// T5 · Computers
// Owner: W1-D (was tablet_a). Reference: design/reference/30-T5.png
// Route screen (/t/computers, see lib/app/router.dart).
//
// Mockup: .twopane — left 340px list (title + tonal "Add", computer cards,
// the open one outlined), right detail (avatar, name, link line, Edit /
// Forget, keep-connected switch, Projects / Meters / Sessions tabs, 2-column
// grid of folder cards).
//
// Live data (COMP-1, COMP-2): MeteredComputerViewsCubit (W5-A: the
// computer views plus live CPU / RAM) for the list and the
// detail line, ComputerProjectsCubit for the folders (workspaces + seen),
// "Open another folder…" runs workspace_open, Retry on an offline computer,
// Edit / Forget / Keep connected on the store. Write controls are hidden
// on a view-only device.

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../app/di/di.dart';
import '../../app/icons.dart';
import '../../app/router.dart';
import '../../app/shell/tablet_shell.dart' show RailItem;
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/models.dart';
import '../../features/background/background_cubits.dart';
import '../../features/browser/ui/browser_texts.dart';
import '../../features/computers/ui/computer_avatar.dart';
import '../../features/computers/ui/computer_group.dart';
import '../../features/computers/ui/computer_view.dart';
import '../../features/computers/ui/cubits.dart';
import '../../features/computers/ui/dialogs.dart';
import '../../features/meters/data/meter_cubits.dart';
import '../../features/meters/meters.dart' show MeterOfflineBar, MeterStill;
import '../../features/pairing/ui/pair_routes.dart';
import '../../ui/chrome/chrome.dart';
import 'mock_extra.dart';
import 't2.dart' show showNewSessionDialog;
import 'widgets/css_grid.dart';
import 'widgets/tablet_scaffold.dart';
import 'widgets/tap.dart';

class T5Screen extends StatefulWidget {
  const T5Screen({super.key, this.computerId = 'macbook'});

  final String computerId;

  @override
  State<T5Screen> createState() => _T5ScreenState();
}

class _T5ScreenState extends State<T5Screen> {
  late String _selected = widget.computerId;
  int _tab = 0;
  final Map<String, bool> _keepConnected = {};

  @override
  Widget build(BuildContext context) {
    final computers = context.watch<MeteredComputerViewsCubit>().state;
    final ComputerView? computer = computers.isEmpty
        ? null
        : computers.firstWhere((c) => c.id == _selected, orElse: () => computers.first);
    final actions = context.read<ComputerActions>();
    return TabletScaffold(
      selected: RailItem.computers,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: PdSize.twoPaneLeft,
            decoration: const BoxDecoration(
              border: Border(right: BorderSide(color: PdColors.border)),
            ),
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(PdSpace.s20, PdSpace.s16, PdSpace.s20, PdSpace.s10),
                  child: Row(
                    children: [
                      Expanded(child: Text(Mock.computersTitle, style: PdText.pageTitle, maxLines: 1)),
                      TaTap(
                        onTap: () => openPairing(context),
                        child: const PdButton.tonal(
                          Mock.addShort,
                          icon: PdIcons.qr,
                          size: PdButtonSize.small,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
                  child: Column(
                    children: [
                      ...groupedComputers(
                        computers,
                        (c, {required inGroup}) => _ComputerCard(
                          computer: c,
                          current: c.id == computer?.id,
                          inGroup: inGroup,
                          onTap: () => setState(() {
                            _selected = c.id;
                            _tab = 0;
                          }),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: computer == null
                ? const _NoComputers()
                : RemovedComputerListener(
                    computerId: computer.id,
                    child: _Detail(
                      computer: computer,
                      tab: _tab,
                      onTab: (i) => setState(() => _tab = i),
                      keepConnected: _keepConnected[computer.id] ?? computer.keepConnected,
                      onKeepConnected: (v) {
                        setState(() => _keepConnected[computer.id] = v);
                        actions.setKeepConnected(computer.id, v);
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// No computer paired yet: how to pair (Tauri "No computers yet").
/// Below this width the T5 detail header puts its buttons on a second line.
const double _detailHeaderNarrow = 460;

class _NoComputers extends StatelessWidget {
  const _NoComputers();

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const PdAvatar(icon: PdIcons.pc, size: 64, iconSize: 32),
          const SizedBox(height: PdSpace.s16),
          Text(ComputerTexts.noComputersTitle, style: PdText.cardTitle, textAlign: TextAlign.center),
          const SizedBox(height: PdSpace.s8),
          Text(
            ComputerTexts.noComputersBody,
            style: PdText.small.copyWith(height: PdLineHeight.preview),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}

/// Left list card: avatar, name, link dot + "Tailscale · Full access",
/// CPU / RAM coloured by level. Offline computers at .75 opacity.
class _ComputerCard extends StatelessWidget {
  const _ComputerCard({required this.computer, required this.current, required this.inGroup, required this.onTap});

  final ComputerView computer;
  final bool current;

  /// Inside the card of a group ([groupedComputers]).
  final bool inGroup;
  final VoidCallback onTap;

  Widget _meter(String label, int value) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: '$label '),
        TextSpan(
          text: '$value%',
          style: TextStyle(fontWeight: FontWeight.w700, color: pdMeterColor(value)),
        ),
      ],
    ),
    style: PdText.body.copyWith(fontSize: PdFontSize.s12_5),
  );

  @override
  Widget build(BuildContext context) {
    final c = computer;
    return TaTap(
      onTap: onTap,
      child: PdCard(
        current: current && !inGroup,
        margin: inGroup ? EdgeInsets.zero : const EdgeInsets.only(bottom: PdSpace.s8),
        color: !inGroup
            ? null
            : current
            ? PdColors.sc
            : const Color(0x00000000),
        opacity: c.online ? 1 : .75,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ComputerAvatar(c),
            const SizedBox(width: PdSpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PdCardTitle(c.name),
                  const SizedBox(height: PdSpace.s2),
                  PdWhere(inGroup && c.via != null ? c.groupStatus : c.shortStatus, dot: c.dot),
                  if (c.cpu != null && c.ram != null) ...[
                    const SizedBox(height: PdSpace.s6),
                    Row(
                      children: [
                        _meter(TabletAMock.cpu, c.cpu!),
                        const SizedBox(width: PdSpace.s14),
                        _meter(TabletAMock.ram, c.ram!),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({
    required this.computer,
    required this.tab,
    required this.onTab,
    required this.keepConnected,
    required this.onKeepConnected,
  });

  final ComputerView computer;
  final int tab;
  final ValueChanged<int> onTab;
  final bool keepConnected;
  final ValueChanged<bool> onKeepConnected;

  @override
  Widget build(BuildContext context) {
    final c = computer;
    final line = c.detailLine;
    final browser = context.read<ComputersLive>().it && c.online && !c.viewOnly && c.via == null;
    // One more button: the name keeps its room.
    final oneLine = browser ? _detailHeaderNarrow + 120 : _detailHeaderNarrow;
    final Widget body = switch (tab) {
      0 => _Projects(computer: c),
      1 => _Meters(computer: c),
      _ => _Sessions(computer: c),
    };
    return ListView(
      padding: const EdgeInsets.only(bottom: PdSpace.s20),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(PdSpace.s20, PdSpace.s16, PdSpace.s20, 0),
          // A narrow pane (iPad in portrait: about 420 wide) has no room for
          // Edit / Forget beside the name: they go on a line of their own.
          child: LayoutBuilder(
            builder: (context, box) {
              final buttons = <Widget>[
                if (c.canRetry) ...[
                  TaTap(
                    onTap: () => context.read<ComputerActions>().retry(c.id),
                    child: const PdButton.tonal(Mock.retry, size: PdButtonSize.small),
                  ),
                  const SizedBox(width: PdSpace.s12),
                ],
                if (browser) ...[
                  TaTap(
                    onTap: () => GoRouter.maybeOf(context)?.push(Routes.browser(c.id)),
                    child: const PdButton.tonal(BrowserTexts.title, icon: PdIcons.globe, size: PdButtonSize.small),
                  ),
                  const SizedBox(width: PdSpace.s12),
                ],
                TaTap(
                  onTap: () => showEditComputer(context, c),
                  child: const PdButton(ComputerTexts.edit, size: PdButtonSize.small),
                ),
                // A Member is managed on its Master.
                if (c.via == null) ...[
                  const SizedBox(width: PdSpace.s12),
                  TaTap(
                    onTap: () => confirmForgetComputer(context, c),
                    child: const PdButton(Mock.forget, size: PdButtonSize.small, foreground: PdColors.danger),
                  ),
                ],
              ];
              final title = Row(
                children: [
                  ComputerAvatar(c),
                  const SizedBox(width: PdSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.name, style: PdText.body.copyWith(fontSize: PdFontSize.s20), maxLines: 1),
                        Text(line, style: PdText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  if (box.maxWidth >= oneLine) ...[const SizedBox(width: PdSpace.s12), ...buttons],
                ],
              );
              if (box.maxWidth >= oneLine) return title;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  Padding(
                    padding: const EdgeInsets.only(left: 60, top: PdSpace.s8),
                    child: Row(children: buttons),
                  ),
                ],
              );
            },
          ),
        ),
        // Not on iOS: no background connection there (D-15, REL-2).
        if (context.read<BackgroundSupported>().it && c.via == null)
        PdSettingsRow(
          title: Mock.keepConnectedTitle,
          subtitle: Mock.keepConnectedTabletSub,
          titleSize: PdFontSize.s14,
          minHeight: 48,
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s20, vertical: PdSpace.s6),
          trailing: PdSwitch(value: keepConnected, onChanged: onKeepConnected),
        ),
        if (c.wifiIsChoice)
          PdSettingsRow(
            title: ComputerTexts.wifiTooRow,
            subtitle: ComputerTexts.wifiTooSub,
            titleSize: PdFontSize.s14,
            minHeight: 48,
            padding: const EdgeInsets.symmetric(horizontal: PdSpace.s20, vertical: PdSpace.s6),
            trailing: PdSwitch(value: c.wifiToo, onChanged: (_) => toggleWifiToo(context, c)),
          ),
        if (c.wifiHeld)
          Padding(
            padding: const EdgeInsets.fromLTRB(PdSpace.s20, PdSpace.s4, PdSpace.s12, PdSpace.s8),
            child: WifiHeldNote(c),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(PdSpace.s20, PdSpace.s4, PdSpace.s20, PdSpace.s8),
          // Three 130-wide tabs do not fit a narrow pane (iPad in portrait).
          child: LayoutBuilder(
            builder: (context, box) => PdPageTabs(
              labels: Mock.computerTabs,
              selected: tab,
              onSelect: onTab,
              tabWidth: box.maxWidth < 3 * 130 ? box.maxWidth / 3 : 130,
              margin: EdgeInsets.zero,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s20),
          child: body,
        ),
      ],
    );
  }
}

/// Two columns, gap 10, rows stretched to the taller card. [minContent]
/// sizes the columns like CSS `1fr 1fr` (a column never narrower than its
/// widest card's single-line content); otherwise the columns are equal.
class _Grid extends StatelessWidget {
  const _Grid({required this.children, this.minContent = false});

  final List<Widget> children;
  final bool minContent;

  @override
  Widget build(BuildContext context) => TaCssGrid2(minContent: minContent, children: children);
}

class _Projects extends StatelessWidget {
  const _Projects({required this.computer});

  final ComputerView computer;

  static const _folderAvatarBg = PdColors.highest;

  @override
  Widget build(BuildContext context) {
    final folders = context.watch<ComputerProjectsCubit>(computer.id).state;
    final online = computer.online;
    final write = online && !computer.viewOnly;
    final live = context.read<ComputersLive>().it;
    final cards = <Widget>[
      for (final f in folders)
        if (f.open)
          PdCard(
            margin: EdgeInsets.zero,
            // Offline: the last list, dimmed, with its buttons off (as the P6 card).
            opacity: online ? 1 : .75,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const PdAvatar(
                      icon: PdIcons.folder,
                      background: _folderAvatarBg,
                      foreground: PdColors.folderIcon,
                    ),
                    const SizedBox(width: PdSpace.s12),
                    Expanded(
                      child: TaNoWrap(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PdCardTitle(f.name),
                            const SizedBox(height: PdSpace.s2),
                            PdWhere(f.pathLine, icon: null, mono: true),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 52, top: PdSpace.s8),
                  // `.small` 12px: the mockup's line box is 14.3px and the browser
                  // snaps the card to 129px; Flutter rounds a 12px line to 14px
                  // (card 128px), so use a 15px line box.
                  child: Text(f.sessionsLine, style: PdText.small.copyWith(height: 15 / 12)),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 52, top: PdSpace.s10),
                  // Wrap: a narrow pane (iPad in portrait) puts "+ New" under Open.
                  child: Wrap(
                    spacing: PdSpace.s8,
                    runSpacing: PdSpace.s8,
                    children: [
                      TaTap(
                        // Computer id + root, as the folder bar: f.id is the
                        // window label on live data, which the one-id form
                        // reads as a mock folder id.
                        // Offline too: its last state is on this device.
                        onTap: () => tabletGo(context, Routes.tFolderOf(computer.id, f.root)),
                        child: const PdButton.tonal(Mock.openAction, size: PdButtonSize.small),
                      ),
                      if (!computer.viewOnly) ...[
                        TaTap(
                          onTap: online
                              ? () => showNewSessionDialog(context, computerId: computer.id, folderId: f.id)
                              : null,
                          child: Opacity(
                            opacity: online ? 1 : .5,
                            child: const PdButton(Mock.newWithPlus, size: PdButtonSize.small),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          PdCard(
            margin: EdgeInsets.zero,
            opacity: .8,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PdAvatar(icon: PdIcons.folder, background: _folderAvatarBg, foreground: PdColors.muted),
                const SizedBox(width: PdSpace.s12),
                Expanded(
                  child: TaNoWrap(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PdCardTitle(f.name),
                        const SizedBox(height: PdSpace.s2),
                        PdWhere(f.pathLine, icon: null, mono: true),
                      ],
                    ),
                  ),
                ),
                if (write || (live && !online)) ...[
                  const SizedBox(width: PdSpace.s12),
                  TaTap(
                    onTap: () => online
                        ? openRecentFolder(context, computer.id, f.root)
                        : tabletGo(context, Routes.tFolderOf(computer.id, f.root)),
                    child: const PdButton.text(Mock.openAction, size: PdButtonSize.small),
                  ),
                ],
              ],
            ),
          ),
      if (write)
        TaTap(
          onTap: () => showOpenFolderDialog(context, computer.id),
          child: PdCard(
            margin: EdgeInsets.zero,
            child: Row(
              children: [
                const PdAvatar(icon: PdIcons.plus, background: _folderAvatarBg),
                const SizedBox(width: PdSpace.s12),
                Expanded(
                  child: Text(
                    Mock.openAnotherFolder,
                    style: PdText.body.copyWith(fontSize: 16, color: PdColors.primary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
    if (cards.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: PdSpace.s8),
        child: Text(online ? TabletAMock.noProjects : TabletAMock.offlineDetail, style: PdText.small),
      );
    }
    return _Grid(minContent: true, children: cards);
  }
}

class _Meters extends StatelessWidget {
  const _Meters({required this.computer});

  final ComputerView computer;

  @override
  Widget build(BuildContext context) {
    final c = computer;
    if (c.cpu == null || c.ram == null) {
      return Padding(
        padding: const EdgeInsets.only(top: PdSpace.s8),
        child: Text(TabletAMock.metersOffline, style: PdText.small),
      );
    }
    PdMeterCard card(String title, int value, String? note) => PdMeterCard(
      title: title,
      trailing: '$value%',
      margin: EdgeInsets.zero,
      children: [
        PdMeterBar(value),
        if (note != null) Text(note, style: PdText.small),
      ],
    );
    final cards = _Grid(
      children: [card(TabletAMock.cpu, c.cpu!, c.cores), card(TabletAMock.ram, c.ram!, c.ramUsed)],
    );
    if (c.online) return cards;
    // Offline: the last reading.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MeterOfflineBar(computer: c.id),
        MeterStill(child: cards),
      ],
    );
  }
}

class _Sessions extends StatelessWidget {
  const _Sessions({required this.computer});

  final ComputerView computer;

  @override
  Widget build(BuildContext context) {
    final sessions = context.watch<ComputerSessionsCubit>(computer.id).state;
    final projects = context.watch<ComputerProjectsCubit>(computer.id).state;
    String folderName(String id) {
      for (final p in projects) {
        if (p.id == id || p.ws == id) return p.name;
      }
      return id;
    }

    // T3 on the session's folder (computer id + root, as the folder bar),
    // with its tab active; the old one-id form only when the folder is unknown.
    String location(Session s) {
      for (final p in projects) {
        if (p.id == s.folderId || p.ws == s.folderId) {
          return Routes.tFolderOf(computer.id, p.root, session: s.id);
        }
      }
      return Routes.tFolder(s.folderId);
    }

    if (sessions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: PdSpace.s8),
        child: Text(TabletAMock.noSessions, style: PdText.small),
      );
    }
    return _Grid(
      children: [
        for (final s in sessions)
          TaTap(
            onTap: () => tabletGo(context, location(s)),
            child: PdSessionCard(
              title: s.title,
              badge: s.badge,
              kind: s.kind,
              status: s.status,
              where: folderName(s.folderId),
              faintSeparators: false,
              preview: s.status == SessionStatus.needsYou ? s.preview : null,
              time: s.status == SessionStatus.needsYou ? s.time : null,
              progress: s.status == SessionStatus.working ? s.progress : null,
              margin: EdgeInsets.zero,
            ),
          ),
      ],
    );
  }
}

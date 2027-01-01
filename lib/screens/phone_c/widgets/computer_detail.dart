// Computer detail page shared by P7 (Projects tab) and P7b (Meters tab):
// back · name + status · ⋮, then the Projects / Meters / Sessions tabs.
//
// Mockup: <!-- P7 Computer detail projects -->, <!-- P7b Meters rings -->
// (.appbar.back .tt, .ptabs, .scroll padding-top 6, .card, .mcard, .rings,
// .legend, .bar, .proc, .minibar).
//
// Live data (COMP-2): header from ComputerViewCubit, Projects from the
// computer's `workspaces` (+ folders seen open before) with Files / Search /
// New (Files / Search open the live browser and search, wave 4),
// "Open another folder…" (workspace_open), the ⋮ menu (Edit, Access
// read-only per D-5, Keep connected, Companion version, Forget per D-6) and
// the Removed dialog. Write controls are hidden on a view-only device.
// Meters tab = W5-A's ComputerMetersTab (live rings, processes, limits;
// mockup values in mock mode).
//
// Owner: W1-D (was phone_c).

import 'package:material_ui/material_ui.dart';

import '../../../app/di/di.dart';
import '../../../app/icons.dart';
import '../../../app/router.dart' show Routes;
import '../../../app/theme/tokens.dart';
import '../../../data/mock/cubits.dart';
import '../../../data/mock/fixtures.dart';
import '../../../features/background/background_cubits.dart';
import '../../../features/browser/ui/browser_texts.dart';
import '../../../features/computers/ui/computer_view.dart';
import '../../../features/computers/ui/cubits.dart';
import '../../../features/computers/ui/dialogs.dart';
import '../../../features/files/ui/files_cubits.dart' show FilesRoutes;
import '../../../features/meters/meters.dart' show ComputerMetersTab;
import '../../../features/search/search.dart' show SearchRoutes;
import '../../../ui/chrome/chrome.dart';
import '../mock_extra.dart';
import 'common.dart';

class ComputerDetail extends StatefulWidget {
  const ComputerDetail({
    super.key,
    required this.computerId,
    this.initialTab = 0,
  });

  final String computerId;

  /// 0 Projects, 1 Meters, 2 Sessions.
  final int initialTab;

  @override
  State<ComputerDetail> createState() => _ComputerDetailState();
}

class _ComputerDetailState extends State<ComputerDetail> {
  late int _tab = widget.initialTab;

  /// Optimistic Keep connected (the store answers through the cubit).
  bool? _keepConnected;

  ComputerView? _view() {
    final v = context.read<ComputerViewCubit>(widget.computerId).state;
    if (v != null || context.read<ComputersLive>().it) return v;
    return ComputerView.fromMock(Mock.macbook);
  }

  bool _left = false;

  /// Back to the computers list, once.
  void _leave() {
    if (_left) return;
    _left = true;
    pcBack(context, PcRoutes.computers);
  }

  void _openMenu(BuildContext context) {
    final c = _view();
    if (c == null) return;
    final keep = _keepConnected ?? c.keepConnected;
    showPdMenu(
      context,
      top: MediaQuery.paddingOf(context).top + 46,
      entries: computerMenuEntries(
        computer: c,
        keepConnected: keep,
        showKeepConnected: this.context.read<BackgroundSupported>().it,
        onEdit: () => showEditComputer(context, c),
        onAccess: () => showAccessInfo(context, c),
        onKeepConnected: () {
          setState(() => _keepConnected = !keep);
          this.context.read<ComputerActions>().setKeepConnected(c.id, !keep);
        },
        // The page's own context: the menu's is gone once the dialog closes.
        onWifiToo: () => toggleWifiToo(this.context, c),
        onForget: () async {
          // The menu's context goes away when the computer does: leave with
          // the page's own context.
          if (await confirmForgetComputer(context, c) && mounted) _leave();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = context.read<ComputersLive>().it;
    final c = context.watch<ComputerViewCubit>(widget.computerId).state ?? (live ? null : ComputerView.fromMock(Mock.macbook));
    if (c == null) {
      // Forgotten (or never paired): nothing to show; back to the list.
      // Not from under another screen: that would close the other one.
      if (ModalRoute.isCurrentOf(context) ?? true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) _leave();
        });
      }
      return PcPage(
        content: [PdAppBar(onBack: () => pcBack(context, PcRoutes.computers), title: Mock.computersTitle)],
      );
    }
    final body = switch (_tab) {
      0 => _ProjectsTab(computer: c),
      1 => ComputerMetersTab(computer: c),
      _ => _SessionsTab(computer: c),
    };
    return RemovedComputerListener(
      computerId: c.id,
      child: PcPage(
        content: [
          PdAppBar(
            onBack: () => pcBack(context, PcRoutes.computers),
            title: c.name,
            subtitle: [c.dot, c.statusLine],
            actions: [
              if (live && !c.viewOnly && !c.removed && c.via == null)
                PdIconButton(
                  PdIcons.globe,
                  tooltip: BrowserTexts.title,
                  onPressed: () => pcPush(context, Routes.browser(c.id)),
                ),
              Builder(
                builder: (context) => PdIconButton(
                  PdIcons.more,
                  tooltip: 'More',
                  onPressed: () => _openMenu(context),
                ),
              ),
            ],
          ),
          PdPageTabs(
            labels: Mock.computerTabs,
            selected: _tab,
            onSelect: (i) => setState(() => _tab = i),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Projects

class _ProjectsTab extends StatelessWidget {
  const _ProjectsTab({required this.computer});

  final ComputerView computer;

  @override
  Widget build(BuildContext context) {
    final c = computer;
    final projects = context.watch<ComputerProjectsCubit>(c.id).state;
    final live = context.read<ComputersLive>().it;
    final write = c.online && !c.viewOnly;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      children: [
        if (c.wifiHeld)
          Padding(padding: const EdgeInsets.fromLTRB(6, 4, 0, 8), child: WifiHeldNote(c)),
        if (projects.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
            child: Text(
              c.online ? ComputerTexts.noOpenFolders : ComputerTexts.waitingForComputer,
              style: PdText.where,
            ),
          ),
        for (final f in projects)
          if (f.open)
            ProjectCard(
              project: f,
              // Live folders open the file browser / search of that root
              // (wave 4); mock folders keep the mock P7c.
              onFiles: () => pcPush(context, live ? FilesRoutes.browse(c.id, f.root) : PcRoutes.files(f.id)),
              onSearch: () => pcPush(context, live ? SearchRoutes.page(c.id, f.root) : PcRoutes.files(f.id)),
              // New session is a write (hidden on a view-only device).
              onNew: c.viewOnly ? null : () => pcPush(context, PcRoutes.sessions),
            )
          else
            RecentFolderCard(
              project: f,
              onOpen: write
                  ? () => openRecentFolder(context, c.id, f.root)
                  // Offline: its last state is on this device.
                  : live && !c.online && !c.removed
                  ? () => pcPush(context, FilesRoutes.browse(c.id, f.root))
                  : null,
            ),
        if (!c.viewOnly)
          PcTap(
            onTap: c.online ? () => showOpenFolderDialog(context, c.id) : null,
            child: Opacity(
              opacity: c.online ? 1 : .5,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(
                  children: [
                    const PdRowIcon(PdIcons.plus),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        Mock.openAnotherFolder,
                        style: pcCss(PdText.row.copyWith(color: PdColors.primary)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

TextStyle get _monoWhere => PdText.where.copyWith(
  fontFamily: PdFonts.mono,
  fontFamilyFallback: PdFonts.monoFallback,
  height: 15 / 12.5,
);

/// Open folder on P7: folder avatar, name, path, "open", branch line and
/// Files / Search / New buttons.
class ProjectCard extends StatelessWidget {
  const ProjectCard({
    super.key,
    required this.project,
    this.onFiles,
    this.onSearch,
    this.onNew,
  });

  final ProjectView project;
  final VoidCallback? onFiles;
  final VoidCallback? onSearch;

  /// Null hides New (view-only device).
  final VoidCallback? onNew;

  @override
  Widget build(BuildContext context) {
    return PdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const PdAvatar(
                icon: PdIcons.folder,
                background: PdColors.highest,
                foreground: PdColors.folderIcon,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PdCardTitle(project.name, style: pcCss(PdText.cardTitle)),
                    const SizedBox(height: 2),
                    Text(
                      project.path,
                      style: _monoWhere,
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ],
                ),
              ),
              Text('open', style: pcCss(PdText.small)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 52, top: 8),
            child: Row(
              children: [
                if (project.branch != null) ...[
                  const Icon(PdIcons.branch, size: 14, color: PdColors.muted),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    project.branchLine,
                    // Measured: this flex line is 15px tall in the reference.
                    style: PdText.small.copyWith(height: 15 / 12),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              PdButton.tonal(
                Mock.filesAction,
                icon: PdIcons.file,
                size: PdButtonSize.small,
                onPressed: onFiles,
              ),
              const SizedBox(width: 8),
              PdButton.tonal(
                Mock.searchAction,
                icon: PdIcons.search,
                size: PdButtonSize.small,
                onPressed: onSearch,
              ),
              if (onNew != null) ...[
                const SizedBox(width: 8),
                PdButton(
                  Mock.newAction,
                  icon: PdIcons.plus,
                  size: PdButtonSize.small,
                  onPressed: onNew,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Recent (not open) folder on P7: dimmed .8, path · recent, "Open".
class RecentFolderCard extends StatelessWidget {
  const RecentFolderCard({super.key, required this.project, this.onOpen});

  final ProjectView project;

  /// Opens it on the computer (`workspace_open`); null hides Open.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return PdCard(
      opacity: .8,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PdAvatar(
            icon: PdIcons.folder,
            background: PdColors.highest,
            foreground: PdColors.muted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PdCardTitle(project.name, style: pcCss(PdText.cardTitle)),
                const SizedBox(height: 2),
                Text(
                  '${project.path}${project.recent ? ' · recent' : ''}',
                  style: _monoWhere,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                ),
              ],
            ),
          ),
          if (onOpen != null) ...[
            const SizedBox(width: 12),
            PdButton.text(
              Mock.openAction,
              size: PdButtonSize.small,
              onPressed: onOpen,
            ),
          ],
        ],
      ),
    );
  }
}

// Meters: W5-A's ComputerMetersTab (lib/features/meters).

// ------------------------------------------------------------------ Sessions

class _SessionsTab extends StatelessWidget {
  const _SessionsTab({required this.computer});

  final ComputerView computer;

  @override
  Widget build(BuildContext context) {
    final sessions = context.watch<ComputerSessionsCubit>(computer.id).state;
    final projects = context.watch<ComputerProjectsCubit>(computer.id).state;
    String folderName(String id) {
      for (final p in projects) {
        if (p.id == id || p.ws == id) return p.name;
      }
      return context.read<MockFolder>(id).it?.name ?? id;
    }
    if (sessions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          PcMock.noSessions,
          style: PdText.where,
          textAlign: TextAlign.center,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      children: [
        for (final s in sessions)
          PcTap(
            // Live: the session of this computer (`/session/:cid/:sid`); the
            // old `/session/:sid` has no computer and shows the mock screen.
            onTap: () => pcPush(
              context,
              context.read<ComputersLive>().it ? Routes.sessionOf(computer.id, s.id) : PcRoutes.session(s.id),
            ),
            radius: PdRadius.r16,
            child: PdSessionCard(
              title: s.title,
              kind: s.kind,
              status: s.status,
              where: '${computer.name} · ${folderName(s.folderId)}',
              badge: s.badge,
              preview: s.preview,
              previewMuted: s.previewMuted,
              progress: s.progress,
              time: s.time,
            ),
          ),
      ],
    );
  }
}

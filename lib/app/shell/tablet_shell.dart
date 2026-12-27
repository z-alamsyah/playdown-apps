// Tablet shell: left rail (always visible) + optional folder bar + content.
//
// Every tablet screen (T1, T2, T5, T6, T6b and the T3 folder workspace)
// builds itself inside one TabletShell and says which rail item is selected
// or toggled, so each golden is a complete screen. Built from the chrome
// components (PdRail, PdFolderBar).
//
// Defaults, so a screen only passes what it changes:
// - only Space (a folder workspace, [TabletShell.space]) and Desk
//   ([TabletShell.desk], tabs from any folder) have the folder bar and the
//   rail's Files / Meters / Outline / Split / Hide bar;
// - the folder bar shows every open folder (live, or the design's three
//   tabs in mock mode) with its needs-you count; [activeFolder] marks one;
//   a tab opens that folder (T3), "+" opens the New session dialog (T2);
// - the Sessions badge is the needs-you count across computers;
// - Sessions / Computers / Settings navigate; Space and Desk are a pair, one is
//   chosen (desk.dart) and marked while neither is on screen; Space opens the
//   folder it showed last; Search opens the chosen one with its panel on. Browser opens over the whole
//   screen (no folder bar) and closes again, with its tabs as they were left;
//   away from Space it asks which computer's when there are several.
// The workspace passes its own [onPanel], [onSplit] and [onHideBar].
//
// Owner: W2-D (wave 2; was the chrome components agent).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/mock/fixtures.dart';
import '../../data/mock/providers.dart';
import '../../data/models.dart';
import '../../features/browser/ui/open_browser.dart';
import '../../features/computers/data/computer_color.dart';
import '../../features/computers/ui/providers.dart' show computerViewProvider;
import '../../features/prefs/prefs_store.dart';
import '../../features/sessions/data/sessions.dart'
    show FolderKey, LiveFolder, liveFolderProvider, needsYouCountProvider, sessionsLiveProvider;
import '../../features/sessions/ui/tablet/desk.dart';
import '../../features/sessions/ui/tablet/folder_order.dart';
import '../../features/sessions/ui/tablet/new_session_dialog.dart';
import '../../features/sessions/ui/tablet/tablet_sessions.dart';
import '../../ui/chrome/chrome.dart';
import '../icons.dart';
import '../router.dart';
import '../theme/tokens.dart';

enum RailItem { search, sessions, space, desk, files, meters, outline, browser, computers, settings }

/// The layout panel a rail item opens (null for navigation items).
TabletPanel? panelOfRail(RailItem item) => switch (item) {
  RailItem.files => TabletPanel.files,
  RailItem.search => TabletPanel.search,
  RailItem.meters => TabletPanel.meters,
  RailItem.outline => TabletPanel.outline,
  _ => null,
};

/// The folder Space showed last, while the app runs.
class LastSpace {
  FolderKey? folder;
}

final lastSpaceProvider = Provider<LastSpace>((ref) => LastSpace());

/// Opens the chosen one of Space and Desk. Space: the folder it showed last
/// when that is still on the bar, else the first one; with no folder open,
/// Computers (where one is opened).
void openWork(BuildContext context, WidgetRef ref) {
  final router = GoRouter.maybeOf(context);
  if (ref.read(workModeProvider) == WorkMode.desk) return router?.go(Routes.tDesk);
  final bar = ref.read(tabletFolderBarProvider);
  if (bar.isEmpty) return router?.go(Routes.tComputers);
  final last = ref.read(lastSpaceProvider).folder;
  router?.go(bar.firstWhere((f) => f.key == last, orElse: () => bar.first).location());
}

class TabletShell extends ConsumerWidget {
  const TabletShell({
    super.key,
    required this.child,
    this.selected,
    this.space = false,
    this.desk = false,
    this.splitOn,
    this.barHidden,
    this.folderTabs,
    this.activeFolder,
    this.homeBadge = autoBadge,
    this.onRailTap,
    this.onPanel,
    this.onBrowser,
    this.onSplit,
    this.onHideBar,
    this.onFolderSelect,
    this.onFolderAdd,
    this.onFolder,
    this.folderSub,
    this.belowBar,
  });

  /// [homeBadge] value meaning "the needs-you count" (the default).
  static const autoBadge = -1;

  final Widget child;

  /// Highlighted rail item (tonal pill), or null for none (T3c/T3d).
  final RailItem? selected;

  /// On Space: the folder bar and the rail's Files … Hide bar are there.
  final bool space;

  /// On Desk: the same.
  final bool desk;

  /// Split toggle on (filled blue pill, T3c/T4). Null = the layout state.
  final bool? splitOn;

  /// Folder bar hidden (T3d): the toggle reads "Show bar" and is filled
  /// blue. Null = the layout state.
  final bool? barHidden;

  /// Folder tabs as drawn (goldens). Null = the open folders, live.
  final List<FolderTab>? folderTabs;

  /// The folder whose tab is active on the live bar.
  final FolderKey? activeFolder;

  /// Red count on Sessions; [autoBadge] = needs-you count, null = none.
  final int? homeBadge;

  /// Overrides every rail tap (old API).
  final void Function(RailItem item)? onRailTap;

  /// Files / Search / Meters / Outline tapped.
  final ValueChanged<RailItem>? onPanel;

  /// Browser tapped (null = open it).
  final VoidCallback? onBrowser;
  final VoidCallback? onSplit;
  final VoidCallback? onHideBar;

  /// A folder tab tapped (index in the bar).
  final ValueChanged<int>? onFolderSelect;

  /// A folder of the live bar tapped (null = opens it).
  final ValueChanged<LiveFolder>? onFolder;

  /// Its second line; null = its number of sessions.
  final String? Function(LiveFolder folder)? folderSub;

  /// Under the folder bar, hidden with it.
  final Widget? belowBar;

  /// "+" at the end of the folder bar.
  final VoidCallback? onFolderAdd;

  void _go(BuildContext context, String location) => GoRouter.maybeOf(context)?.go(location);

  void _tap(BuildContext context, WidgetRef ref, RailItem item) {
    if (onRailTap != null) return onRailTap!(item);
    switch (item) {
      case RailItem.sessions:
        _go(context, Routes.tHome);
      case RailItem.space:
        // Under the browser the folder is still open: back to it as it was.
        if (space) return onBrowser?.call();
        ref.read(workModeProvider.notifier).choose(WorkMode.space);
        openWork(context, ref);
      case RailItem.desk:
        if (desk) return selected == RailItem.browser ? onBrowser?.call() : null;
        ref.read(workModeProvider.notifier).choose(WorkMode.desk);
        openWork(context, ref);
      case RailItem.computers:
        _go(context, Routes.tComputers);
      case RailItem.settings:
        _go(context, Routes.tSettings);
      case RailItem.files || RailItem.search || RailItem.meters || RailItem.outline:
        if (onPanel != null) return onPanel!(item);
        final p = panelOfRail(item)!;
        final layout = ref.read(tabletLayoutProvider.notifier);
        layout.setPanel(p);
        openWork(context, ref);
      case RailItem.browser:
        onBrowser != null ? onBrowser!() : openBrowser(context, ref, near: activeFolder?.computer);
    }
  }

  void _split(BuildContext context, WidgetRef ref) {
    if (onSplit != null) return onSplit!();
    ref.read(tabletLayoutProvider.notifier).toggleSplit();
    openWork(context, ref);
  }

  void _hideBar(WidgetRef ref) {
    if (onHideBar != null) return onHideBar!();
    ref.read(tabletLayoutProvider.notifier).toggleFolderBar();
  }

  /// The computers of [folders] (each one's stand together).
  List<PdFolderGroup> _groups(BuildContext context, WidgetRef ref, List<LiveFolder> folders) {
    final ids = {for (final f in folders) f.computer};
    return [
      for (final id in ids)
        () {
          final mine = folders.where((f) => f.computer == id);
          return PdFolderGroup(
            id: id,
            name: mine.first.computerName,
            color: (ref.watch(computerViewProvider(id))?.color ?? ComputerColor.iris).of(context),
            count: mine.length,
            away: mine.every((f) => f.cached),
          );
        }(),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(tabletLayoutProvider);
    final live = ref.watch(sessionsLiveProvider);
    final split = splitOn ?? (desk ? ref.watch(deskProvider).split : layout.split);
    final hidden = barHidden ?? layout.hideFolderBar;
    final badge = homeBadge == autoBadge ? ref.watch(needsYouCountProvider) : homeBadge;
    final shownBadge = badge != null && badge > 0 ? badge : null;

    final inSpace = space || folderTabs != null;
    final working = inSpace || desk;
    final mode = ref.watch(workModeProvider);
    if (inSpace && activeFolder != null) ref.read(lastSpaceProvider).folder = activeFolder;

    PdRailItem item(String label, IconData icon, RailItem id, {int? badge, bool toggled = false, bool outlined = false}) => PdRailItem(
      icon: icon,
      label: label,
      selected: selected == id,
      toggled: toggled,
      outlined: outlined,
      badge: badge,
      onTap: () => _tap(context, ref, id),
    );
    final rail = PdRail(
      children: [
        // The phone's toolbar order; Space and what belongs to it is the
        // tablet's own, then the browser. Computers and Settings stay at the bottom.
        item('Search', PdIcons.search, RailItem.search),
        item('Sessions', PdIcons.chat, RailItem.sessions, badge: shownBadge),
        const PdRailSeparator(),
        item(
          'Space',
          PdIcons.folder,
          RailItem.space,
          toggled: inSpace,
          outlined: live && !working && mode == WorkMode.space,
        ),
        if (live)
          item(
            'Desk',
            PdIcons.desk,
            RailItem.desk,
            toggled: desk,
            outlined: !working && mode == WorkMode.desk,
          ),
        PdRailGroup(
          after: item('Browser', PdIcons.globe, RailItem.browser, toggled: selected == RailItem.browser),
          children: [
            if (working) ...[
              item('Files', PdIcons.file, RailItem.files),
              item('Meters', PdIcons.speed, RailItem.meters),
              item('Outline', PdIcons.list, RailItem.outline),
              PdRailItem(
                icon: PdIcons.split,
                label: 'Split',
                quarterTurns: 1,
                toggled: split,
                onTap: () => _split(context, ref),
              ),
              PdRailItem(
                icon: PdIcons.topbar,
                label: hidden ? Mock.railShowBar : 'Hide bar',
                toggled: hidden,
                onTap: () => _hideBar(ref),
              ),
            ],
          ],
        ),
        item('Computers', PdIcons.pc, RailItem.computers),
        item('Settings', PdIcons.gear, RailItem.settings),
      ],
    );

    Widget? bar;
    if (working && !hidden && selected != RailItem.browser) {
      final drawn = folderTabs;
      if (drawn != null) {
        bar = PdFolderBar(
          tabs: drawn,
          onSelect: (i) {
            if (onFolderSelect != null) return onFolderSelect!(i);
            final id = mockFolderIdOfTab(drawn[i]);
            if (id != null) _go(context, mockFolderLocation(id));
          },
          onAdd: onFolderAdd ?? () => showNewSessionDialog(context),
        );
      } else {
        var folders = ref.watch(tabletFolderBarProvider);
        // The folder on screen stays on the bar while its computer is away
        // (its tabs are kept, see the workspace), so the user keeps their
        // place; it is back in line when the computer returns.
        final here = activeFolder;
        if (here != null && !folders.any((f) => f.key == here)) {
          final kept = ref.watch(liveFolderProvider(here));
          if (kept != null) folders = arrangeFolders([...folders, kept], ref.watchPref(folderOrderPref));
        }
        void keep(Map<String, Object?> Function(Map<String, Object?> order) change) {
          final prefs = ref.read(prefsStoreProvider);
          unawaited(prefs.set(folderOrderPref, change(prefs.get(folderOrderPref))));
        }

        bar = PdFolderBar(
          tabs: [for (final f in folders) f.tab(active: f.key == activeFolder, sub: folderSub?.call(f))],
          groups: _groups(context, ref, folders),
          onMoveGroup: (from, to) => keep((o) => moveComputer(o, folders, from, to)),
          onMoveTab: (id, from, to) => keep((o) => moveFolder(o, folders, id, from, to)),
          onSelect: (i) {
            if (onFolderSelect != null) return onFolderSelect!(i);
            if (onFolder != null) return onFolder!(folders[i]);
            if (folders[i].key != activeFolder) _go(context, folders[i].location());
          },
          onAdd: onFolderAdd ?? () => showNewSessionDialog(context),
        );
      }
    }

    // System insets: status bar on top, and on a device the gesture bar
    // (bottom) or a side navigation bar in landscape. The mockup's tablet
    // frame has only the status bar, so goldens see top 30 and nothing else.
    // The on-screen keyboard lifts the content (folder bar + screen) above
    // it, so a composer or a terminal prompt at the bottom stays visible
    // (there is no Scaffold here to do it). The rail stays full height.
    final pad = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom - pad.bottom;
    return ColoredBox(
      color: PdColors.bg,
      child: Padding(
        padding: pad,
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          removeBottom: true,
          removeLeft: true,
          removeRight: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              rail,
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(bottom: keyboard > 0 ? keyboard : 0),
                  child: Builder(
                    // Inner Scaffolds must not lift a second time.
                    builder: (context) => MediaQuery.removeViewInsets(
                      context: context,
                      removeBottom: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ?bar,
                          if (bar != null) ?belowBar,
                          Expanded(child: child),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

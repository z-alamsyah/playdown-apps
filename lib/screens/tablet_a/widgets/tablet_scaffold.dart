// Tablet frame for the tablet_a screens (T1, T2, T5, T6, T6b): the one
// TabletShell (rail + folder bar + content, lib/app/shell/tablet_shell.dart).
//
// The shell wires every tap: rail Home / Computers / Settings navigate;
// Files / Search / Meters / Outline, Split and Hide bar set the tablet
// layout state and open the first folder (T3); a folder tab opens that
// folder; "+" opens the New session dialog.
//
// Owner: W2-D (wave 2; was the tablet_a screen builder).

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../app/shell/tablet_shell.dart';
import '../../../data/mock/fixtures.dart';
import '../../../data/models.dart';

/// Folder id of a mock folder bar tab (name + computer name).
String folderIdOfTab(FolderTab tab) {
  for (final f in Mock.folders) {
    if (f.name != tab.folder) continue;
    for (final c in Mock.computers) {
      if (c.id == f.computerId && c.name == tab.computer) return f.id;
    }
  }
  return Mock.webApp.id;
}

/// Goes to [location] when a router is present (the golden harness has none).
void tabletGo(BuildContext context, String location) => GoRouter.maybeOf(context)?.go(location);

class TabletScaffold extends StatelessWidget {
  const TabletScaffold({
    super.key,
    required this.child,
    this.selected,
    this.folderTabs,
    this.homeBadge = TabletShell.autoBadge,
  });

  final Widget child;

  /// Highlighted rail item (tonal pill), or null.
  final RailItem? selected;

  /// Folder tabs as drawn (T2 golden); null = the open folders.
  final List<FolderTab>? folderTabs;

  /// Red count on Home ([TabletShell.autoBadge] = needs-you count).
  final int? homeBadge;

  @override
  Widget build(BuildContext context) =>
      TabletShell(selected: selected, folderTabs: folderTabs, homeBadge: homeBadge, child: child);
}

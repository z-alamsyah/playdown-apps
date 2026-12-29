// T3b · File tab = editor
// Owner: tablet_b screen builder. Reference: design/reference/25-T3b.png
// State of T3 (file tab active); not a route.
//
// Outline panel, list.ts active (unsaved ●), Annotate + Find on, find /
// replace bar, git gutter, annotation note and the "Send to" bar.

import 'package:material_ui/material_ui.dart';

import 'mock_extra.dart';
import 'workspace.dart';

class T3bScreen extends StatelessWidget {
  const T3bScreen({super.key, this.folderId = 'web-app'});

  final String folderId;

  @override
  Widget build(BuildContext context) => FolderWorkspace(
        folderId: folderId,
        setup: const WorkspaceSetup(
          panel: SidePanel.outline,
          left: [WsMock.wave, WsMock.project, WsMock.pnpm, WsMock.listTs, WsMock.readme],
          leftActive: 3,
          listTsT3b: true,
        ),
      );
}

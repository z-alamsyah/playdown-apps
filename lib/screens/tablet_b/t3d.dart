// T3d · Focus: folder bar hidden
// Owner: tablet_b screen builder. Reference: design/reference/27-T3d.png
// State of T3 (hide bar); not a route.
//
// Rail "Show bar" on: no folder bar, the folder name leads the tab list; no
// side panel, so the chat column is 800 wide.

import 'package:material_ui/material_ui.dart';

import 'mock_extra.dart';
import 'workspace.dart';

class T3dScreen extends StatelessWidget {
  const T3dScreen({super.key, this.folderId = 'web-app'});

  final String folderId;

  @override
  Widget build(BuildContext context) => FolderWorkspace(
        folderId: folderId,
        setup: const WorkspaceSetup(
          panel: null,
          barHidden: true,
          left: [WsMock.wave, WsMock.project, WsMock.pnpm, WsMock.listTs, WsMock.readme],
        ),
      );
}

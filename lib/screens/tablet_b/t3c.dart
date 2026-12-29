// T3c · Split on
// Owner: tablet_b screen builder. Reference: design/reference/26-T3c.png
// State of T3 (split); not a route.
//
// Rail Split on, no side panel; two panels (flex 1.1 : 1), each with its own
// tab list: chat on the left, README.md preview on the right.

import 'package:material_ui/material_ui.dart';

import 'mock_extra.dart';
import 'workspace.dart';

class T3cScreen extends StatelessWidget {
  const T3cScreen({super.key, this.folderId = 'web-app'});

  final String folderId;

  @override
  Widget build(BuildContext context) => FolderWorkspace(
        folderId: folderId,
        setup: const WorkspaceSetup(
          panel: null,
          split: true,
          left: [WsMock.wave, WsMock.project],
          right: [WsMock.readme, WsMock.listTs, WsMock.pnpm],
        ),
      );
}

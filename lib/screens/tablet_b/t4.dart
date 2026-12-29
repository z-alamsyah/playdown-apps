// T4 · Meters panel + split of two sessions
// Owner: tablet_b screen builder. Reference: design/reference/29-T4.png
// State of T3 (meters + split); not a route.
//
// Meters for the folder's computer in the side panel; split 1 : 1 with the
// agent chat on the left and the "pnpm dev" terminal on the right.

import 'package:material_ui/material_ui.dart';

import '../../data/mock/fixtures.dart';
import 'mock_extra.dart';
import 'workspace.dart';

class T4Screen extends StatelessWidget {
  const T4Screen({super.key, this.folderId = 'web-app'});

  final String folderId;

  @override
  Widget build(BuildContext context) => FolderWorkspace(
        folderId: folderId,
        setup: const WorkspaceSetup(
          panel: SidePanel.meters,
          split: true,
          splitFraction: .5,
          left: [WsMock.wave, WsMock.project],
          right: [WsMock.pnpm],
          waveChat: Mock.chatT4,
        ),
      );
}

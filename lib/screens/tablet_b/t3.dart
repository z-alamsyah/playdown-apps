// T3 · Folder workspace (one tab list, one panel)
// Reference: design/reference/24-T3.png
// Route screen (/t/folder/:cid/:root?session=|file=[&line=]|panel=[&q=], see
// lib/app/router.dart).
//
// Files panel open, one mixed tab list ("Wave 2 build" active) and the chat.
// [demo] draws the exact mockup moment: README.md being dragged (drop line
// after "Project module…") and the new-file input in the tree.
//
// Live (wave 2): with the computers wired and [computerId] a paired
// computer, the workspace shows that folder's sessions as tabs (SESS-8).
// Owner (wave 2): W2-D.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/sessions/data/sessions.dart' show sessionsLiveProvider, sessionsOfComputerProvider;
import 'mock_extra.dart';
import 'workspace.dart';

class T3Screen extends ConsumerWidget {
  const T3Screen({
    super.key,
    this.folderId = 'web-app',
    this.computerId,
    this.root,
    this.sessionId,
    this.file,
    this.line,
    this.panel,
    this.query,
    this.demo = false,
    this.liveTabs,
  });

  /// The mock folder id; on the new route, the mock folder at
  /// ([computerId], [root]) or else [root] itself.
  final String folderId;

  /// Route identity (wave 2): a folder is computer id + folder root (absolute
  /// path). Null on the old one-id route and in goldens.
  final String? computerId;
  final String? root;

  /// The session whose tab opens active (`?session=`), if any.
  final String? sessionId;

  /// The file whose tab opens active (`?file=`, relative to [root] or
  /// absolute), at [line] (`&line=`, from 1) when given; see
  /// [FolderWorkspace.openFile].
  final String? file;
  final int? line;

  /// The side panel to open (`?panel=`, live folders; see
  /// [FolderWorkspace.openPanel]), its search field holding [query] (`&q=`).
  final String? panel;
  final String? query;

  /// Show the mockup's drag-in-progress + new-file input (golden).
  final bool demo;

  /// Live chats to open as the tabs (chat sync v2; debug connect screen).
  final List<WsTab>? liveTabs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = liveTabs;
    if (live != null && live.isNotEmpty) {
      return FolderWorkspace(
        folderId: folderId,
        setup: WorkspaceSetup(panel: null, left: live, homeBadge: null, liveToasts: false),
      );
    }
    final cid = computerId, r = root;
    if (cid != null && r != null && ref.watch(sessionsLiveProvider) && ref.watch(sessionsOfComputerProvider(cid)) != null) {
      return FolderWorkspace(
        key: ValueKey('live-folder:$cid\n$r'),
        folderId: folderId,
        computerId: cid,
        root: r,
        sessionId: sessionId,
        openFile: file,
        openLine: line,
        openPanel: panel,
        openQuery: query,
        setup: const WorkspaceSetup(left: [], liveToasts: false),
      );
    }
    return FolderWorkspace(
      folderId: folderId,
      sessionId: sessionId,
      setup: WorkspaceSetup(
        panel: SidePanel.files,
        creatingFile: demo,
        dragDemo: demo ? const DragDemo(tab: WsMock.readme, dropBefore: 2) : null,
      ),
    );
  }
}

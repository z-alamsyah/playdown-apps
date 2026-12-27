// Extra mock content for the tablet folder workspace (T3, T3b–T3e, T4) that
// the shared fixtures do not have: tab ids, the content behind tabs the
// mockup never shows, the Search panel and the editor ⋮ menu.
//
// Strings shown in the reference screens come from Mock (lib/data/mock);
// only content that is not visible in any reference is defined here.
// Owner: tablet_b screen builder.

import '../../app/icons.dart';
import '../../data/mock/fixtures.dart';
import '../../data/models.dart';
import '../../data/sync/chat_sync.dart' show ChatRef;

/// Kind of content a workspace tab shows.
enum WsContent { chat, terminal, editor }

/// One tab of the folder workspace. [look] is the tab as drawn (its
/// `active` flag is ignored; the workspace sets it). [shortLabel] is used in
/// the narrow panels of a split ("Project…").
class WsTab {
  const WsTab(this.id, this.look, this.content, {this.shortLabel, this.live});

  /// An agent tab showing a live chat from a computer (chat sync v2).
  WsTab.live(ChatRef chat, String title)
    : this(
        'live:${chat.computer}/${chat.rowId}',
        WorkspaceTab(kind: WorkspaceTabKind.agent, label: title),
        WsContent.chat,
        live: chat,
      );

  final String id;
  final WorkspaceTab look;
  final WsContent content;
  final String? shortLabel;

  /// The live chat behind an agent tab; null = mock transcript.
  final ChatRef? live;

  WorkspaceTab view({required bool active, required bool narrow, bool dirty = false}) => WorkspaceTab(
        kind: look.kind,
        label: narrow && shortLabel != null ? shortLabel! : look.label,
        badge: look.badge,
        dot: look.dot,
        ext: look.ext,
        active: active,
        dirty: dirty,
      );
}

class WsMock {
  WsMock._();

  // ---------------------------------------------------------------- tabs
  static const wave = WsTab(
    'wave-2-build',
    WorkspaceTab(kind: WorkspaceTabKind.agent, label: 'Wave 2 build', badge: 'UI', dot: Dot.run),
    WsContent.chat,
  );
  static const project = WsTab(
    'project-module-revamp',
    WorkspaceTab(kind: WorkspaceTabKind.agent, label: 'Project module…', dot: Dot.ask),
    WsContent.chat,
    shortLabel: 'Project…',
  );
  static const pnpm = WsTab(
    'pnpm-dev',
    WorkspaceTab(kind: WorkspaceTabKind.terminal, label: 'pnpm dev', dot: Dot.run),
    WsContent.terminal,
  );
  static const listTs = WsTab(
    'src/chats/list.ts',
    WorkspaceTab(kind: WorkspaceTabKind.file, label: 'list.ts', ext: 'TS'),
    WsContent.editor,
  );
  static const readme = WsTab(
    'README.md',
    WorkspaceTab(kind: WorkspaceTabKind.file, label: 'README.md', ext: 'MD'),
    WsContent.editor,
  );

  /// A file opened from the tree that has no mock content.
  static WsTab fileTab(String path) {
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    final ext = dot > 0 ? name.substring(dot + 1).toUpperCase() : 'TXT';
    return WsTab(path, WorkspaceTab(kind: WorkspaceTabKind.file, label: name, ext: ext), WsContent.editor);
  }

  static int _newSessions = 0;

  /// "+" → New session: a fresh agent tab.
  static WsTab newSession() {
    _newSessions++;
    return WsTab(
      'new-session-$_newSessions',
      const WorkspaceTab(kind: WorkspaceTabKind.agent, label: 'New session', dot: Dot.off),
      WsContent.chat,
    );
  }

  // ------------------------------------------------------------- content
  /// "Project module revamp" is waiting for a permission (P1 card text).
  static const chatProject = <ChatItem>[
    ToolCall(name: 'Bash', detail: 'pnpm test', dot: Dot.ask),
  ];
  static const projectPermission = 'Allow Bash: `pnpm test`?';

  /// File path of each tree entry (tree rows → tabs).
  static const treePaths = {
    'privacy.test.ts': 'src/chats/privacy.test.ts',
    'list.ts': 'src/chats/list.ts',
    'api.ts': 'src/chats/api.ts',
    'export.ts': 'src/chats/export.ts',
    'README.md': 'README.md',
    'package.json': 'package.json',
  };

  /// README.md in the editor's Edit mode (Markdown source as code lines).
  static List<CodeLine> readmeSource() {
    final lines = Mock.readmeMarkdown.trimRight().split('\n');
    return [
      for (var i = 0; i < lines.length; i++)
        CodeLine(i + 1, [
          if (lines[i].startsWith('#'))
            CodeToken(lines[i], CodeTokenKind.keyword)
          else
            CodeToken(lines[i]),
        ]),
    ];
  }

  // ------------------------------------------------------- search panel
  static const searchHeader = 'SEARCH';
  static const searchPlaceholder = 'Search in files';

  // -------------------------------------------------- editor ⋮ menu
  /// (label, icon)
  static const editorMenu = [
    ('Format JSON', PdIcons.list),
    ('Minify JSON', PdIcons.list),
    ('Zoom in', PdIcons.max),
    ('Zoom out', PdIcons.min),
    ('Copy path', PdIcons.link),
    ('Copy relative path', PdIcons.link),
    ('Open in browser', PdIcons.upload),
  ];

  /// "+" in a tab strip.
  static const addMenuNewSession = 'New session';
  static const addMenuOpenFile = 'Open file';

  /// Outline panel with a non-file tab active.
  static const outlineEmpty = 'Open a file to see its outline.';
  static const outlineHeader = 'OUTLINE';

  /// Annotate: text of a note added by tapping a line.
  static String noteLabel(int line) => 'Note · line $line';
  static const newNoteText = 'New note';
}

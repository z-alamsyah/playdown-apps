// Left side panels of the folder workspace (rail Files / Search / Meters /
// Outline): T3 file tree, T3b outline, T4 meters.
//
// Mockup: `.panel` (width 230 / 200 / 240, background --low), `h6`, `.tree`,
// `.mcard`, `.rings`, `.bar`, `.proc`.
// Owner: tablet_b screen builder.

import 'package:material_ui/material_ui.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../data/models.dart';
import '../../../ui/chrome/chrome.dart';
import '../mock_extra.dart';

/// Which side panel is open (rail item selected).
enum SidePanel { files, search, meters, outline }

extension SidePanelWidth on SidePanel {
  /// Default width from the mockup (Search has no reference; same as Files).
  double get defaultWidth => switch (this) {
        SidePanel.files => 230,
        SidePanel.search => 230,
        SidePanel.meters => 240,
        SidePanel.outline => 200,
      };
}

/// T3 Files panel: "WEB-APP" header with New file / New folder / Search,
/// then the tree. Folders collapse on tap; files open as tabs.
class FilesPanel extends StatefulWidget {
  const FilesPanel({
    super.key,
    required this.header,
    required this.entries,
    this.creatingFile = false,
    this.activePath,
    this.onOpenFile,
    this.onNewFile,
    this.onSearch,
  });

  final String header;
  final List<FileEntry> entries;

  /// Show the new-file name input (T3: "privacy.test.ts" being typed).
  final bool creatingFile;

  /// Path of the file tab that is active (row highlighted).
  final String? activePath;
  final ValueChanged<String>? onOpenFile;
  final VoidCallback? onNewFile;
  final VoidCallback? onSearch;

  @override
  State<FilesPanel> createState() => _FilesPanelState();
}

class _FilesPanelState extends State<FilesPanel> {
  final _collapsed = <int>{};

  List<Widget> _rows() {
    final rows = <Widget>[];
    int? hideDeeperThan;
    for (var i = 0; i < widget.entries.length; i++) {
      final e = widget.entries[i];
      if (hideDeeperThan != null) {
        if (e.depth > hideDeeperThan) continue;
        hideDeeperThan = null;
      }
      if (e.editing && !widget.creatingFile) continue;
      final path = WsMock.treePaths[e.name] ?? e.name;
      rows.add(PdTreeRow(
        label: e.name,
        depth: e.depth,
        isDir: e.isDir,
        git: e.git,
        editing: e.editing,
        selected: !e.isDir && path == widget.activePath,
        onTap: e.isDir
            ? () => setState(() => _collapsed.contains(i) ? _collapsed.remove(i) : _collapsed.add(i))
            : () => widget.onOpenFile?.call(path),
      ));
      if (e.isDir && _collapsed.contains(i)) hideDeeperThan = e.depth;
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PdPanelHeader(
          widget.header,
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
          actions: [
            (PdIcons.newfile, widget.onNewFile),
            (PdIcons.newfolder, widget.onNewFile),
            (PdIcons.search, widget.onSearch),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            child: PdTree(children: _rows()),
          ),
        ),
      ],
    );
  }
}

/// T3b Outline panel: symbols of the active file; tap selects one.
class OutlinePanel extends StatelessWidget {
  const OutlinePanel({super.key, required this.fileName, required this.symbols, this.onSelect});

  /// Active file name, or null when no file tab is active.
  final String? fileName;
  final List<OutlineSymbol> symbols;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final header = fileName == null
        ? WsMock.outlineHeader
        : (fileName == Mock.editorFile ? Mock.outlinePanelHeader : '${WsMock.outlineHeader} · $fileName');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PdPanelHeader(header),
        if (symbols.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(WsMock.outlineEmpty, style: PdText.small),
          )
        else
          Expanded(
            child: SingleChildScrollView(
              child: PdTree(children: [
                for (var i = 0; i < symbols.length; i++)
                  PdTreeRow(
                    label: symbols[i].name,
                    // The mockup's outline glyph is a bulleted list.
                    icon: Icons.format_list_bulleted,
                    selected: symbols[i].selected,
                    onTap: onSelect == null ? null : () => onSelect!(i),
                  ),
              ]),
            ),
          ),
      ],
    );
  }
}

/// Search panel (no reference screen): header and a "Search in files" field.
class SearchPanel extends StatelessWidget {
  const SearchPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PdPanelHeader(WsMock.searchHeader),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: PdColors.highest,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(children: [
              const Icon(PdIcons.search, size: 17, color: PdColors.muted),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  style: PdText.body.copyWith(fontSize: PdFontSize.s13_5),
                  cursorColor: PdColors.primary,
                  decoration: InputDecoration.collapsed(
                    hintText: WsMock.searchPlaceholder,
                    hintStyle: PdText.body.copyWith(fontSize: PdFontSize.s13_5, color: PdColors.faint),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

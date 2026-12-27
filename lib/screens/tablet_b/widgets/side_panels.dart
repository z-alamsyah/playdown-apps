// Left side panels of the folder workspace (rail Files / Search / Meters /
// Outline): T3 file tree, T3b outline, T4 meters.
//
// Mockup: `.panel` (width 230 / 200 / 240, background --low), `h6`, `.tree`,
// `.mcard`, `.rings`, `.bar`, `.proc`.
// Owner: tablet_b screen builder.

import 'package:flutter/material.dart';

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

/// T4 Meters panel for the computer that owns the folder.
class MetersPanel extends StatelessWidget {
  const MetersPanel({
    super.key,
    required this.computer,
    required this.meters,
    required this.limits,
    required this.processes,
  });

  final Computer computer;
  final SessionMeters meters;
  final ClaudeLimits limits;
  final List<ProcessUsage> processes;

  /// Height of a CSS `line-height: normal` line box in the references.
  /// Chrome rounds the system font's line box up to whole pixels (measured
  /// on T4: 12px -> 15, 12.5px -> 15, 13px -> 16), so the cards come out
  /// 1-3px taller than `fontSize * 1.19`.
  static double _lineBox(double fontSize) => (fontSize * 1.19).ceilToDouble();

  /// A one-line box of CSS height (text vertically centred in it).
  static Widget _box(double fontSize, Widget child) =>
      SizedBox(height: _lineBox(fontSize), child: Align(alignment: Alignment.centerLeft, child: child));

  /// `.mcard`: --elev, radius 16, padding 12 14, margin-bottom 8.
  static Widget _card(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: PdColors.elev, borderRadius: BorderRadius.circular(PdRadius.r16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  /// `.mcard h4` (13px semibold muted, margin-bottom 6) with an optional
  /// `span` (--text, 500; the span colour wins over `.t-warn` in the mockup).
  static Widget _h4(String title, [String? span]) {
    final st = PdText.meterTitle.copyWith(height: 1);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _box(
        13,
        Row(children: [
          Expanded(child: Text(title, style: st)),
          if (span != null) Text(span, style: st.copyWith(color: PdColors.text, fontWeight: FontWeight.w500)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final line = PdText.body.copyWith(fontSize: PdFontSize.s12_5, height: 1);
    final shown = processes.take(2).toList();
    final cap = PdText.where.copyWith(color: PdColors.text, height: 1);
    Widget gauge(num pct, String label) => Column(mainAxisSize: MainAxisSize.min, children: [
          PdRing(percent: pct, small: true),
          const SizedBox(height: 6),
          SizedBox(height: _lineBox(12.5), child: Center(child: Text(label, style: cap))),
        ]);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
            child: _box(
              12,
              Text(
                computer.id == Mock.macbook.id ? Mock.metersPanelHeader : 'METERS · ${computer.name.toUpperCase()}',
                style: PdText.panelHeader.copyWith(height: 1),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          _card([
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [gauge(computer.cpu ?? 0, 'CPU'), gauge(computer.ram ?? 0, 'RAM')],
              ),
            ),
          ]),
          _card([
            _h4(Mock.thisSession, Mock.t4SessionLine),
            _box(
              12.5,
              Row(children: [
                Expanded(child: Text(Mock.t4ContextLabel, style: line)),
                Text('${meters.contextUsed}%', style: line.copyWith(color: pdMeterColor(meters.contextUsed))),
              ]),
            ),
            PdMeterBar(meters.contextUsed),
          ]),
          _card([
            _h4(Mock.t4LimitTitle, '${limits.fiveHour}%'),
            // The h4 and .bar margins (6 + 6) collapse to 6 in the mockup.
            PdMeterBar(limits.fiveHour, margin: const EdgeInsets.only(bottom: 2)),
            _box(12, Text(Mock.t4LimitSub, style: PdText.small.copyWith(height: 1))),
          ]),
          _card([
            _h4(Mock.topProcesses),
            for (var i = 0; i < shown.length; i++)
              // `.proc`: the value stays muted (`.proc .v` wins over `.t-warn`).
              Container(
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  border: i == 0 ? null : const Border(top: BorderSide(color: PdColors.border)),
                ),
                child: _box(
                  12.5,
                  Row(children: [
                    Expanded(
                      child: Text(shown[i].name,
                          style: PdText.processName.copyWith(height: 1),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          softWrap: false),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: PdSize.processValueWidth,
                      child: Text('${shown[i].percent}%',
                          textAlign: TextAlign.right,
                          style: PdText.where.copyWith(color: PdColors.muted, height: 1)),
                    ),
                  ]),
                ),
              ),
          ]),
        ],
      ),
    );
  }
}

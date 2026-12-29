// Content of a workspace tab: agent chat, terminal, file editor (T3b) and
// Markdown preview (T3c right panel).
//
// Mockup: `.chat` + `.composer` (T3 / T3c / T3d / T4), `.code` terminal +
// key row (T4), `.etb` / `.findbar` / `.code` / `.note` / `.sendbar` (T3b),
// `.prev` (T3c).
// Owner: tablet_b screen builder.

import 'package:material_ui/material_ui.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../data/models.dart';
import '../../../ui/chat/chat.dart';
import '../../../ui/chrome/chrome.dart';
import '../mock_extra.dart';
import 'code_lines.dart';
import 'glyphs.dart';

// ------------------------------------------------------------------- chat

/// Agent session: transcript + composer.
///
/// [centeredWidth] = single panel (`.chat` 12 0 with a centred column, the
/// composer in the same column); null = split panel (`.chat` padding 16
/// sideways, [verticalPadding] 12 on T3c, 10 on T4).
class ChatPane extends StatelessWidget {
  const ChatPane({
    super.key,
    required this.items,
    this.centeredWidth,
    this.verticalPadding = 12,
    this.permission,
    this.onPermission,
    this.onSend,
  });

  final List<ChatItem> items;
  final double? centeredWidth;
  final double verticalPadding;

  /// Pending permission prompt (inline markdown) shown as a card at the end.
  final String? permission;
  final ValueChanged<bool>? onPermission;
  final ValueChanged<String>? onSend;

  void _menu(BuildContext context, List<String> labels) {
    final box = context.findRenderObject() as RenderBox?;
    final screen = MediaQuery.sizeOf(context);
    final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    showPdMenu(
      context,
      right: screen.width - origin.dx - (box?.size.width ?? 0) + 12,
      top: origin.dy + (box?.size.height ?? 0) - 60 - labels.length * 44.0,
      entries: [for (final l in labels) PdMenuEntry.item(icon: PdIcons.check, label: l, onTap: () {})],
    );
  }

  @override
  Widget build(BuildContext context) {
    final extra = [
      if (permission != null)
        PermissionCard(
          prompt: permission!,
          onAllow: () => onPermission?.call(true),
          onDeny: () => onPermission?.call(false),
        ).block(),
    ];
    final list = centeredWidth != null
        ? ChatList.centered(items: items, extra: extra, maxWidth: centeredWidth!)
        : ChatList(
            items: items,
            extra: extra,
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: verticalPadding),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: list),
        Builder(
          builder: (context) => Composer(
            modeLabel: Mock.composerMode,
            modelLabel: Mock.composerModel,
            maxWidth: centeredWidth,
            onSend: onSend,
            onMode: () => _menu(context, [for (final m in Mock.modes) m.label]),
            onModel: () => _menu(context, [for (final m in Mock.models) m.label]),
          ),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------- terminal

/// Terminal session (T4 right panel): output on #010409 + extra keys row.
class TerminalPane extends StatelessWidget {
  const TerminalPane({super.key, required this.lines, this.onKey});

  final List<TermLine> lines;
  final ValueChanged<String>? onKey;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: PdColors.terminalBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: TerminalLines(lines: lines),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(children: [
              for (var i = 0; i < Mock.terminalKeys.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                WsKeyButton(
                  Mock.terminalKeys[i],
                  onPressed: () => onKey?.call(Mock.terminalKeys[i]),
                ),
              ],
            ]),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- editor

/// Editor state of one open file (kept by the workspace while the tab is
/// open, so switching tabs keeps it).
class EditorDoc {
  EditorDoc({
    required this.lines,
    this.markdown,
    this.preview = false,
    this.annotate = false,
    this.find = false,
    this.findQuery = '',
    this.findIndex = 0,
    this.goToLine = false,
    this.changes = false,
    this.dirty = false,
    this.notes = 0,
  });

  /// list.ts in the T3b state.
  factory EditorDoc.listTs({bool t3b = false}) => EditorDoc(
        lines: List.of(Mock.codeCanRead),
        annotate: t3b,
        find: t3b,
        findQuery: t3b ? Mock.findQuery : '',
        findIndex: 1,
        dirty: t3b,
        notes: t3b ? 2 : 1,
      );

  /// README.md (opens as preview, T3c).
  factory EditorDoc.readme() =>
      EditorDoc(lines: WsMock.readmeSource(), markdown: Mock.readmeMarkdown, preview: true);

  factory EditorDoc.empty() => EditorDoc(lines: const [CodeLine(1, [])]);

  List<CodeLine> lines;

  /// Markdown source (Edit / Preview available).
  final String? markdown;
  bool preview;
  bool annotate;
  bool find;
  String findQuery;
  int findIndex;
  bool goToLine;
  bool changes;
  bool dirty;
  int notes;

  int? highlightLine;

  int get matchCount {
    if (findQuery.isEmpty) return 0;
    var n = 0;
    for (final l in lines) {
      for (final t in l.tokens) {
        if (t.find != FindMark.none || t.text.contains(findQuery)) n++;
      }
    }
    // The fixture shows two of the four matches of "canRead".
    return findQuery == Mock.findQuery ? 4 : n;
  }

  String get matchLabel => findQuery == Mock.findQuery && findIndex == 1
      ? Mock.findCount
      : '${matchCount == 0 ? 0 : findIndex + 1} of $matchCount';

  String get notesLabel => notes == 2 ? Mock.sendBarText : '$notes ${notes == 1 ? 'note' : 'notes'} in 1 file';
}

/// File tab content: editor toolbar, find bar, code (or Markdown preview),
/// annotate send bar.
class EditorPane extends StatelessWidget {
  const EditorPane({
    super.key,
    required this.doc,
    required this.onChanged,
    this.onSend,
  });

  final EditorDoc doc;

  /// Call after mutating [doc] (the workspace rebuilds, e.g. the ● on the tab).
  final VoidCallback onChanged;

  /// "Send to Wave 2 build": notes go to the agent session.
  final VoidCallback? onSend;

  void _set(void Function() f) {
    f();
    onChanged();
  }

  void _menu(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    final screen = MediaQuery.sizeOf(context);
    final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    showPdMenu(
      context,
      right: screen.width - origin.dx - (box?.size.width ?? 0) + 4,
      top: origin.dy + (box?.size.height ?? 0),
      entries: [for (final e in WsMock.editorMenu) PdMenuEntry.item(icon: e.$2, label: e.$1, onTap: () {})],
    );
  }

  void _tapLine(int i) {
    final line = doc.lines[i];
    if (!doc.annotate) {
      _set(() => doc.highlightLine = line.number);
      return;
    }
    if (line.note != null || line.number == null) return;
    _set(() {
      doc.lines[i] = CodeLine(line.number, line.tokens,
          mark: LineMark.annotated, note: (WsMock.noteLabel(line.number!), WsMock.newNoteText));
      doc.notes++;
    });
  }

  List<CodeLine> _shownLines() {
    if (!doc.changes && doc.highlightLine == null) return doc.lines;
    return [
      for (final l in doc.lines)
        if (l.number == doc.highlightLine ||
            (doc.changes && (l.mark == LineMark.gitAdded || l.mark == LineMark.gitModified)))
          CodeLine(l.number, l.tokens, mark: LineMark.highlighted, note: l.note)
        else
          l,
    ];
  }

  /// Below this pane width the editor tools show icons only (the labelled
  /// toolbar needs about 700px; the T3c right panel is ~495px).
  static const double compactBelow = 720;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => _build(context, compact: c.maxWidth < compactBelow),
      );

  Widget _build(BuildContext context, {required bool compact}) {
    final hasPreview = doc.markdown != null;
    final previewOn = hasPreview && doc.preview;
    // Left group scrolls sideways when the pane is narrow (T3c right panel
    // in Edit mode); Save and ⋮ stay pinned at the right end.
    final left = <Widget>[
      PdSegmented(
        small: true,
        width: 170,
        selected: previewOn ? 1 : 0,
        segments: [for (final m in Mock.editorModes) PdSegment(m)],
        onChanged: (i) => hasPreview ? _set(() => doc.preview = i == 1) : null,
      ),
      WsToolButton(
        label: Mock.editorTools[0].$1,
        compact: compact && !previewOn,
        sprite: Sprite.comment,
        on: doc.annotate,
        onPressed: () => _set(() => doc.annotate = !doc.annotate),
      ),
      WsToolButton(
        label: Mock.editorTools[1].$1,
        compact: compact && !previewOn,
        sprite: Sprite.search,
        on: doc.find,
        onPressed: () => _set(() {
          doc.find = !doc.find;
          doc.goToLine = false;
        }),
      ),
      if (!previewOn) ...[
        WsToolButton(
          label: Mock.editorTools[2].$1,
        compact: compact && !previewOn,
          sprite: Sprite.hash,
          on: doc.goToLine,
          onPressed: () => _set(() {
            doc.goToLine = !doc.goToLine;
            doc.find = false;
          }),
        ),
        WsToolButton(
          label: Mock.editorTools[3].$1,
        compact: compact && !previewOn,
          sprite: Sprite.diff,
          on: doc.changes,
          onPressed: () => _set(() => doc.changes = !doc.changes),
        ),
      ],
    ];
    final tools = <Widget>[
      Expanded(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (var i = 0; i < left.length; i++) ...[
              if (i > 0) const SizedBox(width: PdSpace.s4),
              left[i],
            ],
          ]),
        ),
      ),
      if (!previewOn) ...[
        PdButton.fill(
          Mock.save,
          size: PdButtonSize.small,
          onPressed: doc.dirty ? () => _set(() => doc.dirty = false) : null,
        ),
        Builder(builder: (context) => PdIconButton(PdIcons.more, onPressed: () => _menu(context))),
      ],
    ];

    final Widget body = previewOn
        ? SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: MarkdownView(doc.markdown!, style: MdStyle.preview, padding: MarkdownView.previewPadding),
            ),
          )
        : SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 80),
            child: CodeLines(lines: _shownLines(), onLineTap: _tapLine),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PdEditorToolbar(children: tools),
        if (doc.find && !previewOn)
          // The find bar has fixed 220px fields; in a narrow panel it
          // scrolls sideways instead of overflowing.
          LayoutBuilder(
            builder: (context, c) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: c.maxWidth),
                child: PdFindBar(
                  query: doc.findQuery,
                  matchLabel: doc.matchLabel,
                  replaceHint: Mock.replacePlaceholder,
                  replaceLabel: Mock.replace,
                  replaceAllLabel: Mock.replaceAll,
                  onPrev: () => _set(() => doc.findIndex = (doc.findIndex - 1) % doc.matchCount.clamp(1, 999)),
                  onNext: () => _set(() => doc.findIndex = (doc.findIndex + 1) % doc.matchCount.clamp(1, 999)),
                ),
              ),
            ),
          ),
        if (doc.goToLine && !previewOn)
          _GoToLineBar(onGo: (n) => _set(() {
                doc.highlightLine = n;
                doc.goToLine = false;
              })),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: body),
              if (doc.annotate && doc.notes > 0 && !previewOn)
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 14,
                  child: WsSendBar(
                    label: doc.notesLabel,
                    actions: [
                      PdToolbarButton(
                        label: Mock.sendBarClear,
                        onPressed: () => _set(() {
                          doc.notes = 0;
                          doc.lines = [
                            for (final l in doc.lines)
                              l.note == null ? l : CodeLine(l.number, l.tokens),
                          ];
                        }),
                      ),
                      PdButton.fill(Mock.sendBarSend, size: PdButtonSize.small, onPressed: onSend),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Go to line" bar (same look as the find bar).
class _GoToLineBar extends StatelessWidget {
  const _GoToLineBar({required this.onGo});

  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: PdSize.findBar,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: PdColors.low,
        border: Border(bottom: BorderSide(color: PdColors.border)),
      ),
      child: Row(children: [
        Container(
          width: 120,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            border: Border.all(color: PdColors.primary, width: 1.5),
            borderRadius: BorderRadius.circular(PdRadius.r8),
          ),
          child: TextField(
            autofocus: true,
            keyboardType: TextInputType.number,
            style: PdText.code.copyWith(height: null),
            cursorColor: PdColors.primary,
            decoration: InputDecoration.collapsed(
              hintText: Mock.editorTools[2].$1,
              hintStyle: PdText.crumbs.copyWith(color: PdColors.faint),
            ),
            onSubmitted: (v) {
              final n = int.tryParse(v.trim());
              if (n != null) onGo(n);
            },
          ),
        ),
      ]),
    );
  }
}

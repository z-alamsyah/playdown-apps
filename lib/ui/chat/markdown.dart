// Markdown renderer: package:markdown parses (GitHub-flavoured: tables,
// fenced code, task lists, strikethrough, autolinks), this file renders the
// AST to plain Flutter widgets. No other markdown package is used.
//
// Two looks from the mockup:
//   * MdStyle.chat    = `.chat` (14.5px / 1.5, `.chat p` margin 0 0 8,
//                       `table.md`, inline `code.k` in --primary as in T3).
//   * MdStyle.preview = `.prev` (14.5px / 1.6, h1 24/600 with a rule,
//                       h2 18/600, ul padding-left 20, p margin 0 0 10).
// Elements the mockup does not show (h3+, code blocks, blockquote, hr in chat)
// follow the same tokens; their values are marked "not in mockup".

import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderTable;
import 'package:flutter/widgets.dart';
import 'package:markdown/markdown.dart' as md;

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import 'blocks.dart';
import 'chat_scope.dart';
import 'css_box.dart';
import 'link_target.dart';
import 'look.dart';

/// Callback for a tapped link: the raw `href`.
typedef MdLinkTap = void Function(String href);

/// Heading look: size, weight and CSS margins.
@immutable
class MdHeadingStyle {
  const MdHeadingStyle({
    required this.fontSize,
    this.weight = FontWeight.w600,
    this.top = 0,
    this.bottom = 0,
    this.rule = false,
    this.rulePadding = 0,
    this.lineHeight,
    this.color,
  });

  final double fontSize;
  final FontWeight weight;
  final double top;
  final double bottom;

  /// Draw a 1px --border line under the heading (`.prev h1`).
  final bool rule;

  /// Space between the text and the rule (`.prev h1` padding-bottom 6).
  final double rulePadding;

  /// Null: those of the text around it.
  final double? lineHeight;
  final Color? color;
}

/// Everything the renderer needs to know about one markdown look.
@immutable
class MdStyle {
  const MdStyle({
    required this.fontSize,
    required this.lineHeight,
    required this.paragraphBottom,
    required this.headings,
    this.textColor = PdColors.text,
    this.mutedColor = PdColors.muted,
    this.linkColor = PdColors.primary,
    this.inlineCodeColor = PdColors.text,
    this.inlineCodeFontSize = PdFontSize.s12_5,
    this.inlineCodeBackground = PdColors.inlineCodeBg,
    this.inlineCodePadding = const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    this.inlineCodeRadius = PdRadius.r4,
    this.tableFontSize = PdFontSize.s13,
    this.tableTop = 2,
    this.tableBottom = 10,
    this.tableCellPadding = const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    this.tableBorderColor = PdColors.border,
    this.tableHeaderBackground = PdColors.highest,
    this.listIndent = 20,
    this.listBottom = 8,
    this.codeBlockFontSize = PdFontSize.s12_5,
    this.codeBlockLineHeight = PdLineHeight.code,
    this.codeBlockBackground = PdColors.elev,
    this.codeBlockBorder = PdColors.border,
    this.codeBlockRadius = PdRadius.r10,
    this.codeBlockPadding = const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    this.quoteBorderColor = PdColors.outline,
    this.ruleMargin = 12,
    this.ruleHeight = 1,
    this.listItemGap = 0,
    this.tableHeaderWeight = FontWeight.w700,
    this.tableStripe,
    this.tableFills = true,
    this.codeLinkColor,
  });

  /// Base font size of paragraphs and list items.
  final double fontSize;

  /// CSS line-height factor; inherited by every block (tables, headings).
  final double lineHeight;

  /// `p` margin-bottom (also used under code blocks and quotes).
  final double paragraphBottom;

  /// h1..h6 (index 0 = h1). Missing levels reuse the last entry.
  final List<MdHeadingStyle> headings;

  final Color textColor;
  final Color mutedColor;
  final Color linkColor;
  final Color inlineCodeColor;
  final double inlineCodeFontSize;
  final Color inlineCodeBackground;
  final EdgeInsets inlineCodePadding;
  final double inlineCodeRadius;
  final double tableFontSize;
  final double tableTop;
  final double tableBottom;
  final EdgeInsets tableCellPadding;
  final Color tableBorderColor;
  final Color tableHeaderBackground;

  /// `ul`/`ol` padding-left: the marker column width.
  final double listIndent;

  /// Top-level list margin-bottom.
  final double listBottom;
  final double codeBlockFontSize;
  final double codeBlockLineHeight;
  final Color codeBlockBackground;
  final Color codeBlockBorder;
  final double codeBlockRadius;
  final EdgeInsets codeBlockPadding;
  final Color quoteBorderColor;
  final double ruleMargin;
  final double ruleHeight;

  /// Margin above and below a list item.
  final double listItemGap;
  final FontWeight tableHeaderWeight;

  /// Background of every second row of a table.
  final Color? tableStripe;

  /// As wide as the chat; false: as its words.
  final bool tableFills;

  /// `code` that names a page or a file; null: as the other `code`.
  final Color? codeLinkColor;

  /// `.chat`: 14.5 / 1.5, `p` 0 0 8, `table.md` 2 0 10, inline code in
  /// --primary (T3/T3c/T3d/T3e chat: `code.k style="color:var(--primary)"`).
  static const chat = MdStyle(
    fontSize: PdFontSize.s14_5,
    lineHeight: PdLineHeight.chat,
    paragraphBottom: 8,
    inlineCodeColor: PdColors.primary,
    // Headings are not in the mockup chat; sized between .t and .appbar .tt.
    headings: [
      MdHeadingStyle(fontSize: PdFontSize.s18, top: 12, bottom: 6),
      MdHeadingStyle(fontSize: 16, top: 12, bottom: 6),
      MdHeadingStyle(fontSize: PdFontSize.s14_5, top: 10, bottom: 4),
    ],
  );

  /// `.prev` (T3c README preview): 14.5 / 1.6, `p` 0 0 10, h1 24/600 with
  /// rule (padding-bottom 6, margin-bottom 12), h2 18/600 margin 16 0 8,
  /// `ul` padding-left 20 margin 0 0 8. Inline code keeps the text colour.
  static const preview = MdStyle(
    fontSize: PdFontSize.s14_5,
    lineHeight: PdLineHeight.markdownPreview,
    paragraphBottom: 10,
    headings: [
      MdHeadingStyle(fontSize: PdFontSize.s24, bottom: 12, rule: true, rulePadding: 6),
      MdHeadingStyle(fontSize: PdFontSize.s18, top: 16, bottom: 8),
      // h3+ not in mockup.
      MdHeadingStyle(fontSize: 16, top: 14, bottom: 6),
      MdHeadingStyle(fontSize: PdFontSize.s14_5, top: 12, bottom: 6),
    ],
  );

  MdHeadingStyle heading(int level) => headings[math.min(math.max(level, 1), headings.length) - 1];

  MdStyle copyWith({Color? inlineCodeColor, Color? textColor, double? paragraphBottom}) => MdStyle(
    fontSize: fontSize,
    lineHeight: lineHeight,
    paragraphBottom: paragraphBottom ?? this.paragraphBottom,
    headings: headings,
    textColor: textColor ?? this.textColor,
    mutedColor: mutedColor,
    linkColor: linkColor,
    inlineCodeColor: inlineCodeColor ?? this.inlineCodeColor,
    inlineCodeFontSize: inlineCodeFontSize,
    inlineCodeBackground: inlineCodeBackground,
    inlineCodePadding: inlineCodePadding,
    inlineCodeRadius: inlineCodeRadius,
    tableFontSize: tableFontSize,
    tableTop: tableTop,
    tableBottom: tableBottom,
    tableCellPadding: tableCellPadding,
    tableBorderColor: tableBorderColor,
    tableHeaderBackground: tableHeaderBackground,
    listIndent: listIndent,
    listBottom: listBottom,
    codeBlockFontSize: codeBlockFontSize,
    codeBlockLineHeight: codeBlockLineHeight,
    codeBlockBackground: codeBlockBackground,
    codeBlockBorder: codeBlockBorder,
    codeBlockRadius: codeBlockRadius,
    codeBlockPadding: codeBlockPadding,
    quoteBorderColor: quoteBorderColor,
    ruleMargin: ruleMargin,
    ruleHeight: ruleHeight,
    listItemGap: listItemGap,
    tableHeaderWeight: tableHeaderWeight,
    tableStripe: tableStripe,
    tableFills: tableFills,
    codeLinkColor: codeLinkColor,
  );

  /// Base text style at [size] (defaults to [fontSize]) with the inherited
  /// line-height factor, like CSS `line-height: 1.5` on the container.
  TextStyle text({double? size, FontWeight weight = FontWeight.w400, Color? color}) => ChatLook.of(TextStyle(
    fontFamily: PdFonts.sans,
    fontFamilyFallback: PdFonts.sansFallback,
    fontSize: size ?? fontSize,
    fontWeight: weight,
    color: color ?? textColor,
    height: lineHeight,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
    decoration: TextDecoration.none,
  ));

  TextStyle mono({required double size, double? height, Color? color}) => ChatLook.of(TextStyle(
    fontFamily: PdFonts.mono,
    fontFamilyFallback: PdFonts.monoFallback,
    fontSize: size,
    color: color ?? textColor,
    height: height,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
    decoration: TextDecoration.none,
  ));
}

// ---------------------------------------------------------------- parsing

final LinkedHashMap<String, List<md.Node>> _cache = LinkedHashMap();
const _cacheSize = 256;

/// Parses [source] as GitHub-flavoured Markdown. Results are cached (the same
/// message is rebuilt many times while a chat scrolls).
List<md.Node> parseMarkdown(String source) {
  final hit = _cache.remove(source);
  if (hit != null) {
    _cache[source] = hit;
    return hit;
  }
  final doc = md.Document(extensionSet: md.ExtensionSet.gitHubFlavored, encodeHtml: false);
  final nodes = doc.parse(source);
  _cache[source] = nodes;
  if (_cache.length > _cacheSize) _cache.remove(_cache.keys.first);
  return nodes;
}

const _inlineTags = {'strong', 'b', 'em', 'i', 'del', 's', 'code', 'a', 'br', 'img', 'input', 'span', 'sup', 'sub'};

String _decodeEntities(String s) {
  if (!s.contains('&')) return s;
  return s
      .replaceAll('&nbsp;', '\u00a0')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');
}

// ---------------------------------------------------------------- blocks

/// Renders parsed markdown into [ChatBlock]s (so a chat list can collapse the
/// margins with the blocks around it, as the browser does).
List<ChatBlock> markdownBlocks(String source, {MdStyle style = MdStyle.chat, MdLinkTap? onTapLink}) {
  final s = identical(style, MdStyle.chat) ? ChatLook.markdown ?? style : style;
  return _MdBlockBuilder(s, onTapLink).blocks(parseMarkdown(source), s.text(), 0);
}

class _MdBlockBuilder {
  _MdBlockBuilder(this.s, this.onTapLink);

  final MdStyle s;
  final MdLinkTap? onTapLink;

  List<ChatBlock> blocks(List<md.Node> nodes, TextStyle base, int listDepth) {
    final out = <ChatBlock>[];
    final pending = <md.Node>[];
    void flush() {
      if (pending.isEmpty) return;
      final inline = List<md.Node>.of(pending);
      pending.clear();
      // Skip whitespace-only runs between blocks.
      if (inline.every((n) => n is md.Text && n.text.trim().isEmpty)) return;
      out.add(ChatBlock(_inline(inline, base)));
    }

    for (final n in nodes) {
      if (n is md.Text || (n is md.Element && _inlineTags.contains(n.tag))) {
        pending.add(n);
        continue;
      }
      flush();
      if (n is! md.Element) continue;
      final b = _block(n, base, listDepth);
      if (b != null) out.add(b);
    }
    flush();
    return out;
  }

  Widget _inline(List<md.Node> nodes, TextStyle style, {TextAlign align = TextAlign.start}) =>
      MarkdownInline.nodes(nodes, style: style, mdStyle: s, onTapLink: onTapLink, textAlign: align);

  ChatBlock? _block(md.Element e, TextStyle base, int depth) {
    switch (e.tag) {
      case 'p':
        return ChatBlock(_inline(e.children ?? const [], base), bottom: s.paragraphBottom);
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        return _heading(e, base);
      case 'ul' || 'ol':
        return _list(e, base, depth);
      case 'pre':
        return _codeBlock(e);
      case 'blockquote':
        final inner = blocks(e.children ?? const [], base.copyWith(color: s.mutedColor), depth);
        return ChatBlock(
          SnapBox(
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: s.quoteBorderColor, width: 3)),
            ),
            child: BlockColumn(inner, keepOuter: false),
          ),
          bottom: s.paragraphBottom,
        );
      case 'hr':
        return ChatBlock(
          SnapBox(
            decoration: BoxDecoration(color: s.tableBorderColor),
            child: SizedBox(height: s.ruleHeight),
          ),
          top: s.ruleMargin,
          bottom: s.ruleMargin,
        );
      case 'table':
        return ChatBlock(_table(e), top: s.tableTop, bottom: s.tableBottom);
      default:
        // div, section, footnotes…: render the children as blocks.
        final inner = blocks(e.children ?? const [], base, depth);
        if (inner.isEmpty) return null;
        return BlockColumn.asBlock(inner);
    }
  }

  ChatBlock _heading(md.Element e, TextStyle base) {
    final level = int.parse(e.tag.substring(1));
    final h = s.heading(level);
    final look = base.copyWith(fontSize: h.fontSize, fontWeight: h.weight, height: h.lineHeight, color: h.color);
    Widget child = _inline(e.children ?? const [], ChatLook.of(look));
    if (h.rule) {
      child = SnapBox(
        padding: EdgeInsets.only(bottom: h.rulePadding),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: s.tableBorderColor)),
        ),
        child: child,
      );
    }
    return ChatBlock(child, top: h.top, bottom: h.bottom);
  }

  ChatBlock _list(md.Element e, TextStyle base, int depth) {
    final ordered = e.tag == 'ol';
    final start = int.tryParse(e.attributes['start'] ?? '') ?? 1;
    final items = <ChatBlock>[];
    var i = 0;
    for (final li in (e.children ?? const <md.Node>[]).whereType<md.Element>()) {
      if (li.tag != 'li') continue;
      final content = blocks(li.children ?? const [], base, depth + 1);
      final fontSize = base.fontSize ?? s.fontSize;
      // Chrome's ::marker: "1. " ends one space before the text; the disc is
      // a 5px circle ending 10px (at 14.5px) before the text (T3c reference).
      final task = li.attributes['class'] == 'task-list-item';
      final Widget marker = task
          ? const SizedBox.shrink()
          : ordered
          ? Padding(
              padding: EdgeInsets.only(right: fontSize * 0.28),
              child: Text('${start + i}.', textAlign: TextAlign.right, style: base, maxLines: 1, softWrap: false),
            )
          : Padding(
              padding: EdgeInsets.only(right: fontSize * 10 / 14.5),
              child: SizedBox(
                // One line box tall, disc centred in it; Text keeps the row baseline.
                height: fontSize * (base.height ?? s.lineHeight),
                child: Align(alignment: Alignment.centerRight, child: _Bullet(depth, base.color ?? s.textColor)),
              ),
            );
      final row = Row(
        crossAxisAlignment: ordered && !task ? CrossAxisAlignment.baseline : CrossAxisAlignment.start,
        textBaseline: TextBaseline.alphabetic,
        children: [
          SizedBox(width: s.listIndent, child: marker),
          Expanded(child: BlockColumn(content, keepOuter: false)),
        ],
      );
      final first = content.isEmpty ? 0.0 : content.first.top;
      final last = content.isEmpty ? 0.0 : content.last.bottom;
      items.add(ChatBlock(row, top: math.max(first, s.listItemGap), bottom: math.max(last, s.listItemGap)));
      i++;
    }
    return BlockColumn.asBlock(items, bottom: depth == 0 ? s.listBottom : 0);
  }

  ChatBlock _codeBlock(md.Element pre) {
    var code = pre.textContent;
    if (code.endsWith('\n')) code = code.substring(0, code.length - 1);
    code = _decodeEntities(code);
    return ChatBlock(
      SnapBox(
        padding: s.codeBlockPadding,
        decoration: BoxDecoration(
          color: s.codeBlockBackground,
          border: Border.all(color: s.codeBlockBorder),
          borderRadius: BorderRadius.circular(s.codeBlockRadius),
        ),
        child: ChatLook.scrolling(SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: CssText.wrap(
            s.mono(size: s.codeBlockFontSize, height: s.codeBlockLineHeight),
            Text.rich(
              ChatLook.span(code, s.mono(size: s.codeBlockFontSize, height: s.codeBlockLineHeight)),
              softWrap: false,
              style: s.mono(size: s.codeBlockFontSize, height: s.codeBlockLineHeight),
            ),
          ),
        )),
      ),
      bottom: s.paragraphBottom,
    );
  }

  Widget _table(md.Element table) {
    final rows = <md.Element>[];
    void collect(md.Element el) {
      for (final c in (el.children ?? const <md.Node>[]).whereType<md.Element>()) {
        if (c.tag == 'tr') {
          rows.add(c);
        } else {
          collect(c);
        }
      }
    }

    collect(table);
    final cols = rows.fold<int>(0, (m, r) => math.max(m, (r.children ?? const []).whereType<md.Element>().length));
    if (cols == 0) return const SizedBox.shrink();
    final cellBorder = BorderSide(color: s.tableBorderColor);
    final tableRows = <TableRow>[];
    for (final (y, r) in rows.indexed) {
      final cells = (r.children ?? const <md.Node>[]).whereType<md.Element>().toList();
      tableRows.add(
        TableRow(
          // The first row is the header.
          decoration: s.tableStripe == null || y == 0 || y.isOdd ? null : BoxDecoration(color: s.tableStripe),
          children: [for (var x = 0; x < cols; x++) _tableCell(x < cells.length ? cells[x] : null, cellBorder)]),
      );
    }
    return _TableRoom(
      fills: s.tableFills,
      fontSize: s.tableFontSize,
      thumb: s.mutedColor,
      table: (widths) => SnapBox(
        decoration: BoxDecoration(
          border: Border(top: cellBorder, left: cellBorder),
        ),
        child: Table(defaultColumnWidth: widths, children: tableRows),
      ),
    );
  }

  Widget _tableCell(md.Element? cell, BorderSide border) {
    final header = cell?.tag == 'th';
    final align = switch (cell?.attributes['align']) {
      'center' => TextAlign.center,
      'right' => TextAlign.right,
      _ => TextAlign.left,
    };
    final style = s.text(size: s.tableFontSize, weight: header ? s.tableHeaderWeight : FontWeight.w400);
    return TableCell(
      verticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
      child: SnapBox(
        padding: s.tableCellPadding,
        decoration: BoxDecoration(
          color: header ? s.tableHeaderBackground : null,
          border: Border(right: border, bottom: border),
        ),
        child: Align(
          alignment: switch (align) {
            TextAlign.center => Alignment.topCenter,
            TextAlign.right => Alignment.topRight,
            _ => Alignment.topLeft,
          },
          child: cell == null ? const SizedBox.shrink() : _inline(cell.children ?? const [], style, align: align),
        ),
      ),
    );
  }
}

/// List marker: disc (level 1), circle (level 2), square (level 3+), 5px.
class _Bullet extends StatelessWidget {
  const _Bullet(this.depth, this.color);

  final int depth;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final kind = depth % 3;
    return Container(
      width: 5,
      height: 5,
      decoration: BoxDecoration(
        color: kind == 1 ? null : color,
        border: kind == 1 ? Border.all(color: color) : null,
        shape: kind == 2 ? BoxShape.rectangle : BoxShape.circle,
      ),
    );
  }
}

/// A table in the room that the chat has. One that needs more keeps its columns
/// readable and scrolls sideways by itself; the text around it stays.
class _TableRoom extends StatefulWidget {
  const _TableRoom({required this.fills, required this.fontSize, required this.thumb, required this.table});

  final bool fills;
  final double fontSize;
  final Color thumb;
  final Widget Function(TableColumnWidth widths) table;

  @override
  State<_TableRoom> createState() => _TableRoomState();
}

class _TableRoomState extends State<_TableRoom> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final em = MediaQuery.textScalerOf(context).scale(widget.fontSize);
    return LayoutBuilder(
      builder: (context, box) => Align(
        alignment: Alignment.topLeft,
        heightFactor: 1,
        child: RawScrollbar(
          controller: _scroll,
          // Only there when there is something to scroll to.
          thumbVisibility: true,
          interactive: true,
          thickness: 3,
          radius: const Radius.circular(1.5),
          crossAxisMargin: 1.5,
          mainAxisMargin: 2,
          // Not the edges of the screen, which it would keep clear of.
          padding: EdgeInsets.zero,
          thumbColor: widget.thumb.withValues(alpha: .6),
          child: ChatLook.scrolling(SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            physics: const ClampingScrollPhysics(),
            // The border on the left is not a column's.
            child: widget.table(_RoomColumnWidth(box.maxWidth - 1, em, widget.fills)),
          )),
        ),
      ),
    );
  }
}

/// How wide the columns are in [room]:
///  * all on one line when that fits ([fills]: the rest is shared as well);
///  * else the text wraps, and the table is as wide as the room;
///  * but no column gets narrower than it can be read: then the table is wider
///    than the room.
class _RoomColumnWidth extends TableColumnWidth {
  const _RoomColumnWidth(this.room, this.em, this.fills);

  final double room, em;
  final bool fills;

  static double _most(Iterable<RenderBox> cells) =>
      cells.fold(0.0, (m, c) => math.max(m, c.getMaxIntrinsicWidth(double.infinity)));

  /// The longest word. A very long one is broken.
  double _word(Iterable<RenderBox> cells) =>
      math.min(em * 30, cells.fold(0.0, (m, c) => math.max(m, c.getMinIntrinsicWidth(double.infinity))));

  /// Short text stays on one line, longer text gets about four lines, within
  /// reason.
  double _least(Iterable<RenderBox> cells, double most) =>
      math.min(most, math.max(_word(cells), (most / 4).clamp(em * 13, em * 22)));

  double _width(Iterable<RenderBox> cells) {
    final most = _most(cells), table = cells.firstOrNull?.parent;
    if (!room.isFinite || table is! RenderTable) return most;
    var allWords = 0.0, allLeast = 0.0, allMost = 0.0;
    for (var x = 0; x < table.columns; x++) {
      final column = table.column(x), one = _most(column);
      allMost += one;
      allLeast += _least(column, one);
      allWords += math.min(one, _word(column));
    }
    if (allMost <= room) return fills && allMost > 0 ? most * room / allMost : most;
    final least = _least(cells, most), over = allLeast - room;
    if (over <= 0) return least - over * (most - least) / (allMost - allLeast);
    // A little too wide is no reason to scroll.
    final spare = allLeast - allWords;
    if (over > room * .12 || over > spare) return least;
    return least - over * (least - math.min(most, _word(cells))) / spare;
  }

  @override
  double minIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) => _width(cells);

  @override
  double maxIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) => _width(cells);

  // The same again is no reason to lay the table out again.
  @override
  bool operator ==(Object other) =>
      other is _RoomColumnWidth && other.room == room && other.em == em && other.fills == fills;

  @override
  int get hashCode => Object.hash(room, em, fills);
}

// ---------------------------------------------------------------- inline

/// One run of inline markdown (bold, italic, `code`, links, ~~strike~~) as a
/// single [Text.rich]. Use [MarkdownInline.new] for a markdown string, e.g.
/// the card preview "Allow Bash: `pnpm test`?".
class MarkdownInline extends StatefulWidget {
  /// Parses [source] and renders its inline content (block structure such as
  /// paragraphs is flattened with spaces).
  MarkdownInline(
    String source, {
    super.key,
    required this.style,
    this.mdStyle = MdStyle.chat,
    this.onTapLink,
    this.textAlign = TextAlign.start,
    this.maxLines,
    this.overflow = TextOverflow.clip,
  }) : nodes = _flatten(parseMarkdown(source));

  /// Renders already-parsed inline nodes.
  const MarkdownInline.nodes(
    this.nodes, {
    super.key,
    required this.style,
    this.mdStyle = MdStyle.chat,
    this.onTapLink,
    this.textAlign = TextAlign.start,
    this.maxLines,
    this.overflow = TextOverflow.clip,
  });

  final List<md.Node> nodes;
  final TextStyle style;
  final MdStyle mdStyle;
  final MdLinkTap? onTapLink;
  final TextAlign textAlign;
  final int? maxLines;
  final TextOverflow overflow;

  static List<md.Node> _flatten(List<md.Node> blocks) {
    final out = <md.Node>[];
    for (final b in blocks) {
      if (out.isNotEmpty) out.add(md.Text(' '));
      if (b is md.Element && (b.tag == 'p' || b.tag.startsWith('h'))) {
        out.addAll(b.children ?? const []);
      } else {
        out.add(b);
      }
    }
    return out;
  }

  @override
  State<MarkdownInline> createState() => _MarkdownInlineState();
}

class _MarkdownInlineState extends State<MarkdownInline> {
  final _recognizers = <GestureRecognizer>[];

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    final spans = <InlineSpan>[];
    _spans(widget.nodes, widget.style, null, spans);
    return CssText.wrap(
      widget.style,
      Text.rich(
        TextSpan(style: widget.style, children: spans),
        // Root style = the block's font, like the CSS line strut: a line that
        // holds only an inline code chip still gets the block's line box.
        style: widget.style,
        strutStyle: widget.style.height == null
            ? null
            : StrutStyle(
                fontFamily: widget.style.fontFamily,
                fontFamilyFallback: widget.style.fontFamilyFallback,
                fontSize: widget.style.fontSize,
                height: widget.style.height,
                leadingDistribution: TextLeadingDistribution.even,
                forceStrutHeight: true,
              ),
        textAlign: widget.textAlign,
        maxLines: widget.maxLines,
        overflow: widget.overflow,
      ),
    );
  }

  void _spans(List<md.Node> nodes, TextStyle style, String? href, List<InlineSpan> out) {
    final s = widget.mdStyle;
    for (final n in nodes) {
      if (n is md.Text) {
        final text = _decodeEntities(n.text).replaceAll('\n', ' ');
        if (text.isEmpty) continue;
        if (href != null || widget.onTapLink == null) {
          out.add(ChatLook.span(text, style, _link(href)));
          continue;
        }
        for (final (part, link) in linksIn(text)) {
          out.add(
            ChatLook.span(part, link ? style.copyWith(color: s.linkColor) : style, link ? _link(part) : null),
          );
        }
        continue;
      }
      if (n is! md.Element) {
        final text = n.textContent;
        if (text.isNotEmpty) out.add(TextSpan(text: text, style: style));
        continue;
      }
      final kids = n.children ?? const <md.Node>[];
      switch (n.tag) {
        case 'strong' || 'b':
          _spans(kids, style.copyWith(fontWeight: FontWeight.w700), href, out);
        case 'em' || 'i':
          _spans(kids, style.copyWith(fontStyle: FontStyle.italic), href, out);
        case 'del' || 's':
          _spans(kids, style.copyWith(decoration: TextDecoration.lineThrough), href, out);
        case 'a':
          final link = n.attributes['href'] ?? '';
          _spans(kids, style.copyWith(color: s.linkColor), link, out);
        case 'br':
          out.add(TextSpan(text: '\n', style: style));
        case 'code':
          out.add(_code(_decodeEntities(n.textContent), href));
        case 'img':
          final alt = n.attributes['alt'] ?? '';
          out.add(
            TextSpan(
              text: '[$alt]',
              style: style.copyWith(color: s.mutedColor),
            ),
          );
        case 'input':
          final checked = n.attributes['checked'] == 'true';
          // `.check` look: 2px --outline box, radius 4; checked = --primary.
          out.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: checked ? PdColors.primary : null,
                    border: Border.all(color: checked ? PdColors.primary : PdColors.outline, width: 2),
                    borderRadius: BorderRadius.circular(PdRadius.r4 - 1),
                  ),
                  child: checked ? const Icon(PdIcons.check, size: 10, color: PdColors.onPrimary) : null,
                ),
              ),
            ),
          );
        default:
          _spans(kids, style, href, out);
      }
    }
  }

  GestureRecognizer? _link(String? href) {
    final tap = widget.onTapLink;
    if (href == null || tap == null) return null;
    final r = TapGestureRecognizer()
      ..onTapDown = ((_) => _pressed(href))
      ..onTap = () => tap(href);
    _recognizers.add(r);
    return r;
  }

  /// For the menu of a message held on a link.
  void _pressed(String link) {
    if (mounted) ChatScope.read(context)?.pressedLink = link;
  }

  /// `code.k`: mono 12.5, rgba(255,255,255,.07), padding 1 5, radius 4.
  /// One that names a page or a file is tapped like a link.
  InlineSpan _code(String text, String? href) {
    final s = widget.mdStyle;
    final tap = widget.onTapLink;
    final link = tap == null ? null : href ?? (linkTarget(text) == null ? null : text);
    final color = href != null ? s.linkColor : (link == null ? null : s.codeLinkColor) ?? s.inlineCodeColor;
    Widget tappable(Widget child) => link == null
        ? child
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _pressed(link),
            onTap: () => tap!(link),
            child: child,
          );
    return WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: tappable(
        Container(
          padding: s.inlineCodePadding,
          decoration: BoxDecoration(
            color: s.inlineCodeBackground,
            borderRadius: BorderRadius.circular(s.inlineCodeRadius),
          ),
          child: Text(
            text,
            softWrap: false,
            style: s.mono(size: s.inlineCodeFontSize, height: 1.2, color: color),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- view

/// A whole markdown document as a column (no scrolling; wrap it in a scroll
/// view or use [markdownBlocks] inside a list). Outer margins are dropped.
class MarkdownView extends StatelessWidget {
  const MarkdownView(
    this.source, {
    super.key,
    this.style = MdStyle.chat,
    this.onTapLink,
    this.padding = EdgeInsets.zero,
  });

  final String source;
  final MdStyle style;
  final MdLinkTap? onTapLink;
  final EdgeInsetsGeometry padding;

  /// `.prev` panel: padding 18 26 (T3c README preview).
  static const previewPadding = EdgeInsets.symmetric(horizontal: 26, vertical: 18);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: BlockColumn(markdownBlocks(source, style: style, onTapLink: onTapLink), keepOuter: false),
    );
  }
}

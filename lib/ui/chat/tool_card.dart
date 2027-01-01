// A tool row of a live chat that opens (Row.svelte `.tool` + `.tb`): the
// collapsed row is the design's `.tool` (dot · bold name · mono detail); a
// row with something to show gets a chevron and opens below, inside the
// same box, to what the tool did:
//
//   cmd    "$ pnpm test" in a code block
//   diff   coloured lines (+ added, - removed, @ hunk)
//   todos  ✓ done (struck), ▸ in progress (bold), ○ to do
//   plan   markdown
//   kids   a subagent's own rows, nested behind a line
//   res / out   the result / output in code blocks
//
// The task list (TodoWrite) is open by default, everything else closed. The
// open state lives in the chat's [ChatUiState], so it survives scrolling
// away and back.

import '../../features/settings/theme/themed_color.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../data/models.dart' show Dot;
import '../../data/sync/models.dart';
import 'blocks.dart';
import 'chat_scope.dart';
import 'css_box.dart';
import 'live_format.dart';
import 'look.dart';
import 'markdown.dart';
import 'messages.dart';
import 'turns.dart' show liveRowBlocks;

/// Colours of the expanded parts that the design does not draw (ported from
/// the Tauri phone chat, dark theme, phone-chat.css).
abstract final class ChatLiveColors {
  static const codeText = PdColors.terminalText; // --c-text2 #c9d1d9
  static const codeBg = PdColors.terminalBg; // --c-inset #010409
  static const add = PdThemeColor(PdTone.diffAdd, 0xFF7EE787);
  static const addBg = PdThemeColor(PdTone.diffAddBg, 0x262EA043); // rgba(46,160,67,.15)
  static const del = PdThemeColor(PdTone.diffDel, 0xFFFFA198);
  static const delBg = PdThemeColor(PdTone.diffDelBg, 0x26F85149); // rgba(248,81,73,.15)
  static const hunk = PdThemeColor(PdTone.diffHunk, 0xFF79C0FF);
  static const errBorder = PdThemeColor(PdTone.errBorder, 0x8CF85149); // rgba(248,81,73,.55)
  static const errBg = PdThemeColor(PdTone.errBg, 0xFF3D1D1D);
  static const errText = PdThemeColor(PdTone.errText, 0xFFFFB4AC);
  static const nowBg = PdThemeColor(PdTone.nowBg, 0x1F388BFD); // rgba(56,139,253,.12)
  static const bad = PdThemeColor(PdTone.bad, 0xFFFF7B72);
}

TextStyle _uiText(double size, {FontWeight weight = FontWeight.w400, Color color = PdColors.text}) =>
    MdStyle.chat.text(size: size, weight: weight, color: color).copyWith(height: 1.4);

TextStyle chatCodeStyle([Color color = ChatLiveColors.codeText]) =>
    MdStyle.chat.mono(size: PdFontSize.s12, height: 1.45, color: color);

/// `.blk`: a code / output block (--c-inset, 1px --border, radius 8, padding
/// 9 10, mono 12 / 1.45). [wrap] breaks long lines and scrolls inside after
/// [maxHeight]; otherwise lines keep their width and the block scrolls
/// sideways.
class ChatCodeBlock extends StatelessWidget {
  const ChatCodeBlock(this.text, {super.key, this.wrap = true, this.maxHeight = 260});

  final String text;
  final bool wrap;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final t = Text(text, style: chatCodeStyle(), softWrap: wrap);
    return _CodeBox(
      maxHeight: maxHeight,
      child: wrap ? t : ChatLook.scrolling(SingleChildScrollView(scrollDirection: Axis.horizontal, child: t)),
    );
  }
}

class _CodeBox extends StatelessWidget {
  const _CodeBox({required this.child, required this.maxHeight, this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 9)});

  final Widget child;
  final double maxHeight;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    constraints: BoxConstraints(maxHeight: maxHeight),
    decoration: BoxDecoration(
      color: ChatLiveColors.codeBg,
      border: Border.all(color: PdColors.border),
      borderRadius: BorderRadius.circular(PdRadius.r8),
    ),
    clipBehavior: Clip.antiAlias,
    child: ChatLook.scrolling(SingleChildScrollView(padding: padding, child: child)),
  );
}

/// page.html `diffBlock()`: one line per `[sign, text]`, coloured by its sign
/// and as wide as the widest line (the block scrolls sideways).
class ChatDiffBlock extends StatelessWidget {
  const ChatDiffBlock(this.lines, {super.key, this.maxHeight = 260});

  final List<(String, String)> lines;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    return _CodeBox(
      maxHeight: maxHeight,
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: ChatLook.scrolling(SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: IntrinsicWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < lines.length; i++)
                _diffLine(i, lines[i].$1, lines[i].$2),
            ],
          ),
        ),
      )),
    );
  }

  /// Line [i]'s key is `diff-<i>-<kind>` (a / d / h / c): unique per line,
  /// as a diff has many lines of one kind.
  static Widget _diffLine(int i, String sign, String text) {
    final (kind, shown) = diffLine(sign, text);
    final (fg, bg) = switch (kind) {
      'a' => (ChatLiveColors.add, ChatLiveColors.addBg),
      'd' => (ChatLiveColors.del, ChatLiveColors.delBg),
      'h' => (ChatLiveColors.hunk, null),
      _ => (ChatLiveColors.codeText, null),
    };
    return Container(
      key: ValueKey('diff-$i-$kind'),
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Text(shown, style: chatCodeStyle(fg), softWrap: false),
    );
  }
}

/// A TodoWrite list: ✓ done (muted, struck), ▸ in progress (600), ○ to do.
class ChatTodoList extends StatelessWidget {
  const ChatTodoList(this.todos, {super.key});

  /// `(status, text)`: `completed` / `in_progress` / `pending`.
  final List<(String, String)> todos;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (st, text) in todos)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 20,
                child: Text(
                  st == 'completed'
                      ? '✓'
                      : st == 'in_progress'
                      ? '▸'
                      : '○',
                  style: _uiText(PdFontSize.s13_5, weight: FontWeight.w700, color: st == 'completed' ? PdColors.muted : PdColors.text),
                ),
              ),
              Expanded(
                child: Text(
                  text,
                  style: _uiText(
                    PdFontSize.s13_5,
                    weight: st == 'in_progress' ? FontWeight.w600 : FontWeight.w400,
                    color: st == 'completed' ? PdColors.muted : PdColors.text,
                  ).copyWith(decoration: st == 'completed' ? TextDecoration.lineThrough : null, decorationColor: PdColors.muted),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

String? _str(Object? v) => v is String ? v : null;

/// Whether a tool row has something to show when opened.
bool toolHasBody(Json r) =>
    (r['cmd'] is String && (r['cmd'] as String).isNotEmpty) ||
    (r['out'] is String && (r['out'] as String).isNotEmpty) ||
    (r['diff'] is List && (r['diff'] as List).isNotEmpty) ||
    r['todos'] is List ||
    (r['plan'] is String && (r['plan'] as String).isNotEmpty) ||
    (r['res'] is String && (r['res'] as String).isNotEmpty) ||
    (r['kids'] is List && (r['kids'] as List).isNotEmpty);

Dot toolDot(Object? s) => switch (s) {
  'run' => Dot.run,
  'err' => Dot.ask,
  'off' => Dot.off,
  _ => Dot.ok,
};

/// A tool row ([ToolRow] look) that opens to what the tool did.
class LiveToolRow extends StatefulWidget {
  const LiveToolRow({super.key, required this.row, required this.rowKey, this.style = MdStyle.chat, this.onTapLink});

  /// The row object (`t:"tool"`).
  final Json row;

  /// Where it is in the chat (`<ix>:<row>[.<kid>]`): its open state's key.
  final String rowKey;
  final MdStyle style;
  final MdLinkTap? onTapLink;

  ChatBlock block() => ChatBlock(this, top: ToolRow.margin, bottom: ToolRow.margin);

  @override
  State<LiveToolRow> createState() => _LiveToolRowState();
}

class _LiveToolRowState extends State<LiveToolRow> {
  ChatUiState? _ui;
  ChatUiState? _own;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ui = ChatScope.maybeOf(context) ?? (_own ??= ChatUiState());
    if (ui != _ui) {
      _ui?.removeListener(_changed);
      _ui = ui..addListener(_changed);
    }
  }

  bool? _was;

  void _changed() {
    final now = _open;
    if (now != _was && mounted) setState(() {});
  }

  bool get _open => _ui!.isOpen(widget.rowKey, widget.row['todos'] is List);

  @override
  void dispose() {
    _ui?.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  List<Widget> _body(Json r) {
    final out = <Widget>[];
    final cmd = _str(r['cmd']);
    if (cmd != null && cmd.isNotEmpty) out.add(ChatCodeBlock('\$ $cmd'));
    if (r['diff'] is List && (r['diff'] as List).isNotEmpty) {
      out.add(ChatDiffBlock([
        for (final l in r['diff'] as List)
          if (l is List && l.length >= 2) ('${l[0]}', '${l[1]}'),
      ]));
    }
    if (r['todos'] is List) {
      out.add(ChatTodoList([
        for (final td in r['todos'] as List)
          if (td is List && td.length >= 2) ('${td[0]}', '${td[1]}'),
      ]));
    }
    final plan = _str(r['plan']);
    if (plan != null && plan.isNotEmpty) {
      out.add(BlockColumn(markdownBlocks(plan, style: widget.style, onTapLink: widget.onTapLink), keepOuter: false));
    }
    if (r['kids'] is List && (r['kids'] as List).isNotEmpty) {
      final kids = r['kids'] as List;
      out.add(
        Container(
          key: const ValueKey('tool-kids'),
          margin: const EdgeInsets.only(left: 4),
          padding: const EdgeInsets.only(left: 9),
          decoration: const BoxDecoration(border: Border(left: BorderSide(color: PdColors.border, width: 2))),
          child: BlockColumn([
            for (var i = 0; i < kids.length; i++)
              if (kids[i] is Map)
                ...liveRowBlocks((kids[i] as Map).cast<String, dynamic>(), '${widget.rowKey}.$i', widget.style, widget.onTapLink),
          ], keepOuter: false),
        ),
      );
    }
    final res = _str(r['res']);
    if (res != null && res.isNotEmpty) out.add(ChatCodeBlock(res));
    final o = _str(r['out']);
    if (o != null && o.isNotEmpty) out.add(ChatCodeBlock(o));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final body = toolHasBody(r);
    final open = body && _open;
    _was = open;
    final err = r['s'] == 'err';
    final name = _str(r['v'])?.isNotEmpty == true ? r['v'] as String : (_str(r['n']) ?? 'Tool');
    final detail = _str(r['d']) ?? '';
    final trailing = _str(r['bg']);
    final detailStyle = MdStyle.chat.mono(size: PdFontSize.s12, height: PdLineHeight.chat, color: PdColors.muted);
    final nameStyle = MdStyle.chat.text(size: PdFontSize.s13, weight: FontWeight.w600);

    Widget header = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          Container(
            width: PdSize.dot,
            height: PdSize.dot,
            decoration: BoxDecoration(color: dotColor(toolDot(r['s'])), shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          CssText.wrap(MdStyle.chat.text(size: PdFontSize.s13), Text(name, style: nameStyle)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(detail, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: detailStyle),
          ),
          if (trailing != null && trailing.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(trailing, maxLines: 1, softWrap: false, style: _uiText(PdFontSize.s12, color: PdColors.muted)),
          ],
          if (body) ...[
            const SizedBox(width: 6),
            Icon(open ? Icons.expand_more : Icons.chevron_right, size: 16, color: PdColors.faint),
          ],
        ],
      ),
    );
    if (body) {
      header = Semantics(
        button: true,
        expanded: open,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _ui!.flip(widget.rowKey, open),
          child: header,
        ),
      );
    }
    final parts = open ? _body(r) : const <Widget>[];
    return Container(
      decoration: BoxDecoration(
        color: PdColors.elev,
        border: Border.all(color: err ? ChatLiveColors.errBorder : PdColors.border),
        borderRadius: BorderRadius.circular(PdRadius.r10),
      ),
      // Not clipped: nothing in it reaches the corners, and a clip per card is
      // the dearest part of drawing a long turn.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          header,
          if (parts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < parts.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    parts[i],
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

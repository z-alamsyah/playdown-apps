// Chat message pieces: user bubble + time, tool / workflow row, meta line,
// inline permission card. Each one also has a `block()` helper returning the
// widget with its CSS margins (see blocks.dart) for use in a chat list.

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../data/models.dart';
import 'blocks.dart';
import 'css_box.dart';
import 'look.dart';
import 'markdown.dart';

/// Colour of a status dot (`.d`, `.dd`, `.sic i`).
Color dotColor(Dot dot) => switch (dot) {
  Dot.ok => PdColors.dotOk,
  Dot.run => PdColors.dotRun,
  Dot.ask => PdColors.dotAsk,
  Dot.off => PdColors.dotOff,
};

TextStyle _chatText({
  double size = PdFontSize.s14_5,
  FontWeight weight = FontWeight.w400,
  Color color = PdColors.text,
}) => MdStyle.chat.text(size: size, weight: weight, color: color);

// ------------------------------------------------------------ user bubble

/// `.ububble`: right aligned, max 80 % of the chat width, #1f3a5f, padding
/// 9 14, radius 18 18 4 18, 14.5 / 1.5. Margin 4 0 4 auto.
class UserBubble extends StatelessWidget {
  const UserBubble(this.text, {super.key, this.onLongPressStart, this.attachments, this.command});

  final String text;
  final GestureLongPressStartCallback? onLongPressStart;

  /// Pictures / file chips above the text (live chats).
  final Widget? attachments;

  /// A slash command the message ran, shown before [text] as "/name " in
  /// the code font (live chats).
  final String? command;

  static const margin = 4.0;

  ChatBlock block() => ChatBlock(this, top: margin, bottom: margin);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final style = _chatText();
        final cmd = command;
        final Widget? said = cmd == null
            ? (text.isEmpty && attachments != null
                  ? null
                  : ChatLook.words == null
                  ? Text(text, style: style)
                  : Text.rich(ChatLook.span(text, style), style: style))
            : Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '/$cmd ',
                      style: MdStyle.chat.mono(size: PdFontSize.s13, height: style.height, color: PdColors.primary).copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    ChatLook.span(text, style),
                  ],
                ),
                style: style,
              );
        final content = attachments == null
            ? CssText.wrap(style, said!)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  attachments!,
                  if (said != null) ...[const SizedBox(height: 6), CssText.wrap(style, said)],
                ],
              );
        final bubble = ConstrainedBox(
          constraints: BoxConstraints(maxWidth: c.maxWidth * 0.8),
          child: SnapBox(
            padding: ChatLook.bubblePadding ?? const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: ChatLook.bubble ?? const BoxDecoration(
              color: PdColors.userBubble,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(PdRadius.r18),
                topRight: Radius.circular(PdRadius.r18),
                bottomRight: Radius.circular(PdRadius.r4),
                bottomLeft: Radius.circular(PdRadius.r18),
              ),
            ),
            child: content,
          ),
        );
        return Align(
          alignment: Alignment.centerRight,
          child: onLongPressStart == null ? bubble : GestureDetector(onLongPressStart: onLongPressStart, child: bubble),
        );
      },
    );
  }
}

/// `.utime`: right aligned 12px --faint (line 1.5), margin-bottom 8.
class UserTime extends StatelessWidget {
  const UserTime(this.time, {super.key});

  final String time;

  ChatBlock block() => ChatBlock(this, bottom: 8);

  @override
  Widget build(BuildContext context) => Text(
    time,
    textAlign: TextAlign.right,
    style: _chatText(size: PdFontSize.s12, color: PdColors.faint),
  );
}

// ------------------------------------------------------------ tool row

/// `.tool`: border 1 --border, --elev, radius 10, padding 8 10, gap 8, 13px.
/// Dot 8px, bold name (600), mono 12px --muted detail with ellipsis, and an
/// optional right-aligned [trailing] in the UI font (Workflow row:
/// "12 agents · 1h 2m"). Margin 8 0.
class ToolRow extends StatelessWidget {
  const ToolRow({super.key, required this.name, required this.detail, this.dot = Dot.ok, this.trailing, this.onTap});

  /// From a [ToolCall] chat item.
  ToolRow.fromItem(ToolCall item, {Key? key, VoidCallback? onTap})
    : this(key: key, name: item.name, detail: item.detail, dot: item.dot, trailing: item.trailing, onTap: onTap);

  /// Workflow row (T3 chat): blue dot, "Workflow", workflow id, trailing
  /// agents · duration.
  const ToolRow.workflow({
    super.key,
    required String workflow,
    required String this.trailing,
    this.name = 'Workflow',
    this.dot = Dot.run,
    this.onTap,
  }) : detail = workflow;

  final String name;
  final String detail;
  final Dot dot;
  final String? trailing;
  final VoidCallback? onTap;

  static const margin = 8.0;

  ChatBlock block() => ChatBlock(this, top: margin, bottom: margin);

  @override
  Widget build(BuildContext context) {
    final detailStyle = MdStyle.chat.mono(size: PdFontSize.s12, height: PdLineHeight.chat, color: PdColors.muted);
    final row = SnapBox(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: PdColors.elev,
        border: Border.all(color: PdColors.border),
        borderRadius: BorderRadius.circular(PdRadius.r10),
      ),
      child: Row(
        children: [
          Container(
            width: PdSize.dot,
            height: PdSize.dot,
            decoration: BoxDecoration(color: dotColor(dot), shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          CssText.wrap(
            _chatText(size: PdFontSize.s13),
            Text(
              name,
              style: _chatText(size: PdFontSize.s13, weight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          // With a trailing text the detail takes the free width so the
          // trailing sits at the right edge (CSS margin-left: auto).
          if (trailing == null)
            Flexible(
              child: Text(detail, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: detailStyle),
            )
          else ...[
            Expanded(
              child: Text(detail, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: detailStyle),
            ),
            const SizedBox(width: 8),
            Text(
              trailing!,
              maxLines: 1,
              softWrap: false,
              style: _chatText(size: PdFontSize.s12, color: PdColors.muted),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: row);
  }
}

// ------------------------------------------------------------ meta line

/// `.meta`: 12px --faint (line 1.5), e.g. "14:01 · 28s · $0.42 total".
class MetaText extends StatelessWidget {
  const MetaText(this.text, {super.key});

  final String text;

  ChatBlock block() => ChatBlock(this);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: _chatText(size: PdFontSize.s12, color: PdColors.faint),
  );
}

// ------------------------------------------------------------ permission

/// Inline permission request. The mockup answers permissions on the
/// "Needs you" card (P1 `.card.ask`): --warn-c, radius 16, padding 12 14,
/// `.pv` 13.5 / 1.4 prompt with inline code, then `.acts` (margin-top 10,
/// gap 8) with a filled "Allow" and an outlined "Deny" button sharing the
/// width (`.btn` 36px, radius 18, 14px 500). The chat version uses the same
/// look without the avatar. Margin 8 0, like a tool row.
class PermissionCard extends StatelessWidget {
  const PermissionCard({
    super.key,
    required this.prompt,
    this.title,
    this.allowLabel = 'Allow',
    this.denyLabel = 'Deny',
    this.onAllow,
    this.onDeny,
    this.actions = true,
    this.note,
  });

  /// Inline markdown, e.g. "Allow Bash: `pnpm test`?".
  final String prompt;

  /// Optional bold line above the prompt (`.t` 15.5 / 500).
  final String? title;
  final String allowLabel;
  final String denyLabel;
  final VoidCallback? onAllow;
  final VoidCallback? onDeny;

  /// false: no Allow / Deny (a device that may not answer, like the desktop's
  /// view-only card), [note] in their place if given.
  final bool actions;

  /// The line shown instead of the buttons when [actions] is false, e.g.
  /// "View only: answer on the computer.".
  final String? note;

  ChatBlock block() => ChatBlock(this, top: 8, bottom: 8);

  @override
  Widget build(BuildContext context) {
    final pvStyle = MdStyle.chat.text(size: PdFontSize.s13_5).copyWith(height: PdLineHeight.preview);
    return SnapBox(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: PdColors.warnC, borderRadius: BorderRadius.circular(PdRadius.r16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) ...[
            Text(
              title!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MdStyle.chat.text(size: PdFontSize.s15_5, weight: FontWeight.w500).copyWith(height: null),
            ),
            const SizedBox(height: 6),
          ],
          MarkdownInline(
            prompt,
            style: pvStyle,
            mdStyle: MdStyle.chat.copyWith(inlineCodeColor: PdColors.text),
          ),
          if (actions) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ChatButton(label: allowLabel, filled: true, onTap: onAllow),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChatButton(label: denyLabel, onTap: onDeny),
                ),
              ],
            ),
          ] else if (note != null) ...[
            const SizedBox(height: 8),
            Text(note!, style: pvStyle.copyWith(color: PdColors.muted)),
          ],
        ],
      ),
    );
  }
}

/// `.btn` (36px, radius 18, 14px 500): outlined (--outline border, --primary
/// text) or [filled] (--primary, --on-primary text).
class ChatButton extends StatelessWidget {
  const ChatButton({super.key, required this.label, this.filled = false, this.onTap});

  final String label;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(PdRadius.r18),
      side: filled ? BorderSide.none : const BorderSide(color: PdColors.outline),
    );
    return Material(
      color: filled ? PdColors.primary : Colors.transparent,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: PdSize.button,
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              style: MdStyle.chat
                  .text(
                    size: PdFontSize.s14,
                    weight: FontWeight.w500,
                    color: filled ? PdColors.onPrimary : PdColors.primary,
                  )
                  .copyWith(height: null),
            ),
          ),
        ),
      ),
    );
  }
}

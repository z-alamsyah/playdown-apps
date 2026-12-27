// The scrolling chat (`.chat`): List<ChatItem> → blocks with collapsed
// margins → a lazily built ListView.
//
// Phone (P4, P4e, P1b…):   ChatList(items: …)                       padding 6 16
// Tablet centred (T3, T3c): ChatList.centered(items: …, maxWidth: 740)
//                           = padding 12 0, column max 740, side padding 20
// Tablet split (T3c left, T4): ChatList(items: …, padding: EdgeInsets.symmetric(
//                           horizontal: 16, vertical: 12))  (T4 uses vertical 10)

import 'package:flutter/widgets.dart';

import '../../data/models.dart';
import 'blocks.dart';
import 'css_box.dart';
import 'markdown.dart';
import 'messages.dart';

/// Turns chat items into layout blocks (margins from the mockup CSS).
///
/// [extra] blocks are appended after the items (e.g. a [PermissionCard] via
/// `PermissionCard(...).block()`).
List<ChatBlock> chatBlocks(
  List<ChatItem> items, {
  MdStyle markdownStyle = MdStyle.chat,
  MdLinkTap? onTapLink,
  void Function(ToolCall call)? onTapTool,
  List<ChatBlock> extra = const [],
}) {
  final out = <ChatBlock>[];
  for (final item in items) {
    switch (item) {
      case UserMessage(:final text, :final time):
        out.add(UserBubble(text).block());
        if (time != null) out.add(UserTime(time).block());
      case ToolCall():
        out.add(ToolRow.fromItem(item, onTap: onTapTool == null ? null : () => onTapTool(item)).block());
      case AssistantMarkdown(:final markdown):
        out.addAll(markdownBlocks(markdown, style: markdownStyle, onTapLink: onTapLink));
      case MetaLine(:final text):
        out.add(MetaText(text).block());
    }
  }
  out.addAll(extra);
  return out;
}

/// Scrollable chat transcript. Only the visible blocks are built.
class ChatList extends StatelessWidget {
  const ChatList({
    super.key,
    required this.items,
    this.extra = const [],
    this.padding = phonePadding,
    this.maxWidth,
    this.contentPadding = EdgeInsets.zero,
    this.controller,
    this.physics,
    this.shrinkWrap = false,
    this.markdownStyle = MdStyle.chat,
    this.onTapLink,
    this.onTapTool,
  });

  /// Tablet single panel (T3 / T3d / T3e): `.chat` padding 12 0 with a
  /// centred column (`max-width: 740px` T3/T3e, 800px T3d) and side padding 20.
  const ChatList.centered({
    super.key,
    required this.items,
    this.extra = const [],
    this.maxWidth = 740,
    this.controller,
    this.physics,
    this.shrinkWrap = false,
    this.markdownStyle = MdStyle.chat,
    this.onTapLink,
    this.onTapTool,
  }) : padding = const EdgeInsets.symmetric(vertical: 12),
       contentPadding = const EdgeInsets.symmetric(horizontal: 20);

  final List<ChatItem> items;

  /// Blocks appended after [items] (permission card, typing row…).
  final List<ChatBlock> extra;

  /// `.chat` padding (phone: 6 16).
  final EdgeInsets padding;

  /// Centre the transcript in a column at most this wide.
  final double? maxWidth;

  /// Padding inside the centred column.
  final EdgeInsets contentPadding;
  final ScrollController? controller;
  final ScrollPhysics? physics;
  final bool shrinkWrap;
  final MdStyle markdownStyle;
  final MdLinkTap? onTapLink;
  final void Function(ToolCall call)? onTapTool;

  /// `.chat { padding: 6px 16px }`.
  static const phonePadding = EdgeInsets.symmetric(horizontal: 16, vertical: 6);

  @override
  Widget build(BuildContext context) {
    final blocks = chatBlocks(
      items,
      markdownStyle: markdownStyle,
      onTapLink: onTapLink,
      onTapTool: onTapTool,
      extra: extra,
    );
    final gaps = collapsedGaps(blocks);
    return ListView.builder(
      controller: controller,
      physics: physics,
      shrinkWrap: shrinkWrap,
      padding: padding,
      // No per-item layers: SnapBox needs absolute paint offsets to snap.
      addRepaintBoundaries: false,
      itemCount: blocks.length,
      itemBuilder: (context, i) {
        Widget child = Padding(
          padding: EdgeInsets.only(top: gaps[i], bottom: i == blocks.length - 1 ? gaps.last : 0),
          // Blocks have fractional (CSS) heights; paint them pixel-snapped.
          child: SnapBox(child: blocks[i].child),
        );
        if (contentPadding != EdgeInsets.zero) child = Padding(padding: contentPadding, child: child);
        if (maxWidth != null) {
          child = Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth!),
              child: SizedBox(width: double.infinity, child: child),
            ),
          );
        }
        return KeyedSubtree(key: blocks[i].key, child: child);
      },
    );
  }
}

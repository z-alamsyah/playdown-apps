// Vertical block layout with CSS-style margin collapsing.
//
// The mockup lays chat content out as normal HTML blocks: every block has a
// top and bottom margin, and the gap between two siblings is the larger of
// the two margins (CSS margin collapsing). For example in `.chat`:
//   .ububble margin 4/4, .utime 0/8, .tool 8/8, p 0/8, table.md 2/10.
// Matching the reference pixel for pixel needs the same rule, so every chat
// widget is described as a [ChatBlock] and laid out with [collapsedGaps].

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'css_box.dart';

/// One vertical block plus its CSS margins.
@immutable
class ChatBlock {
  const ChatBlock(this.child, {this.top = 0, this.bottom = 0, this.key});

  final Widget child;

  /// CSS margin-top.
  final double top;

  /// CSS margin-bottom.
  final double bottom;

  /// Optional key for the list item (keeps state when items are inserted).
  final Key? key;

  ChatBlock copyWith({Widget? child, double? top, double? bottom}) =>
      ChatBlock(child ?? this.child, top: top ?? this.top, bottom: bottom ?? this.bottom, key: key);
}

/// Gap before each block (collapsed with the previous block's bottom margin),
/// plus the trailing gap after the last block, as `gaps[0..n]`.
///
/// [keepOuter] keeps the first block's top margin and the last block's bottom
/// margin (a parent with padding, like `.chat`, does not collapse them).
List<double> collapsedGaps(List<ChatBlock> blocks, {bool keepOuter = true}) {
  if (blocks.isEmpty) return const [0];
  final gaps = <double>[keepOuter ? blocks.first.top : 0];
  for (var i = 1; i < blocks.length; i++) {
    gaps.add(math.max(blocks[i - 1].bottom, blocks[i].top));
  }
  gaps.add(keepOuter ? blocks.last.bottom : 0);
  return gaps;
}

/// Lays [blocks] out in a column with collapsed margins.
///
/// When [keepOuter] is false the outer margins are dropped and handed to the
/// parent instead (see [BlockColumn.asBlock]).
class BlockColumn extends StatelessWidget {
  const BlockColumn(this.blocks, {super.key, this.keepOuter = true});

  final List<ChatBlock> blocks;
  final bool keepOuter;

  /// Wraps [blocks] into a single block whose margins are the first block's
  /// top and the last block's bottom (margins collapse through a parent with
  /// no padding or border), each at least [top]/[bottom].
  static ChatBlock asBlock(List<ChatBlock> blocks, {double top = 0, double bottom = 0}) {
    if (blocks.isEmpty) return ChatBlock(const SizedBox.shrink(), top: top, bottom: bottom);
    return ChatBlock(
      BlockColumn(blocks, keepOuter: false),
      top: math.max(top, blocks.first.top),
      bottom: math.max(bottom, blocks.last.bottom),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gaps = collapsedGaps(blocks, keepOuter: keepOuter);
    final children = <Widget>[];
    for (var i = 0; i < blocks.length; i++) {
      if (gaps[i] > 0) children.add(SizedBox(height: gaps[i]));
      children.add(SnapBox(child: blocks[i].child));
    }
    if (gaps.last > 0) children.add(SizedBox(height: gaps.last));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

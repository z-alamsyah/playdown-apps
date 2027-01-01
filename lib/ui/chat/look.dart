// The look of the chat where it is not the phone's. Playdown for the Mac draws
// its chats with this code and sets these before the first one; on phones and
// tablets all of them stay null and the chat looks as it does here.

import 'package:flutter/gestures.dart' show GestureRecognizer;
import 'package:flutter/widgets.dart';

import '../../app/theme/tokens.dart';
import 'markdown.dart' show MdStyle;
import 'pictures.dart' show BubbleAttachments;

abstract final class ChatLook {
  /// In the place of [MdStyle.chat] wherever markdown is drawn with it.
  static MdStyle? markdown;

  /// Makes another style of one that the chat draws text with.
  static TextStyle Function(TextStyle style)? text;

  /// Splits words that have to be drawn with more than one font.
  static List<TextSpan>? Function(String words, TextStyle style, GestureRecognizer? tap)? words;

  /// The box around your own message.
  static BoxDecoration Function(BuildContext context)? bubble;
  static EdgeInsets? bubblePadding;

  /// The pictures and files in it.
  static Widget Function(BuildContext context, BubbleAttachments all)? attachments;

  /// Holding a message opens its menu. Not with a mouse: there one holds and
  /// moves to select words, and the menu has a button of its own.
  static bool holdForMenu = true;

  /// Your message with more than [over] lines shows the first [show] and "…";
  /// a click shows all of it, the next one folds it again. Null: never.
  static ({int over, int show})? fold;

  /// Around everything with words to select that scrolls.
  static Widget Function(Widget scrollable)? scrolls;
  static Widget scrolling(Widget scrollable) => scrolls?.call(scrollable) ?? scrollable;

  /// The colour of a window, in the place of the blue: on "Send", the caret,
  /// what is open in the composer, and the composer's border ([edge]; null: as
  /// it is here). Links and the marks of what runs stay blue.
  static ChatAccent Function(BuildContext context)? accent;
  static ChatAccent accentOf(BuildContext context) => accent?.call(context) ?? const ChatAccent();

  /// "Latest" scrolls to the end and a card that is gone to is scrolled to;
  /// else they are there at once.
  static bool glides = false;

  static TextStyle of(TextStyle style) => text?.call(style) ?? style;

  static TextSpan span(String words, TextStyle style, [GestureRecognizer? tap]) =>
      switch (ChatLook.words?.call(words, style, tap)) {
        final parts? => TextSpan(style: style, children: parts),
        null => TextSpan(text: words, style: style, recognizer: tap),
      };
}

class ChatAccent {
  const ChatAccent({
    this.main = PdColors.primary,
    this.onMain = PdColors.onBadge,
    this.soft = PdColors.sc,
    this.onSoft = PdColors.onPc,
    this.edge,
  });

  final Color main, onMain, soft, onSoft;
  final Color? edge;
}

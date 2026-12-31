// The look of the chat where it is not the phone's. Playdown for the Mac draws
// its chats with this code and sets these before the first one; on phones and
// tablets all of them stay null and the chat looks as it does here.

import 'package:flutter/gestures.dart' show GestureRecognizer;
import 'package:flutter/widgets.dart';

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
  static BoxDecoration? bubble;
  static EdgeInsets? bubblePadding;

  /// The pictures and files in it.
  static Widget Function(BuildContext context, BubbleAttachments all)? attachments;

  static TextStyle of(TextStyle style) => text?.call(style) ?? style;

  static TextSpan span(String words, TextStyle style, [GestureRecognizer? tap]) =>
      switch (ChatLook.words?.call(words, style, tap)) {
        final parts? => TextSpan(style: style, children: parts),
        null => TextSpan(text: words, style: style, recognizer: tap),
      };
}

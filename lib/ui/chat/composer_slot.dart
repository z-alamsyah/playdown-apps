// Where the live composer plugs into a live chat ([LiveChatBody]).
//
// The chat (W3-A) owns what is around the composer: the text field's
// controller and focus, the send / stop rules, the mode and model pills. The
// composer itself (attachments, @path, slash list, drafts, voice) is the
// composer unit's (W3-B). Until it is plugged in through
// [ComposerSlot], the chat shows the plain [Composer].
//
// Contract for the builder: build a composer for [LiveComposerInput.chat]
// that sends through [LiveComposerInput.send] (text + files; returns false
// when it was not sent, e.g. Claude is busy or the device may only look) and
// uses [LiveComposerInput.text] / [LiveComposerInput.focus] as its field, so
// the chat can clear it after a send and keep the keyboard.

import 'package:flutter/widgets.dart';

import '../../app/di/di.dart';
import '../../data/sync/chat_sync.dart' show ChatRef;
import '../../data/sync/models.dart';
import 'composer.dart';

@immutable
class LiveComposerInput {
  const LiveComposerInput({
    required this.chat,
    required this.view,
    required this.text,
    required this.focus,
    required this.modeLabel,
    required this.modelLabel,
    required this.bypass,
    required this.enabled,
    required this.sendMode,
    required this.margin,
    required this.send,
    required this.onStop,
    required this.flash,
    this.maxWidth,
    this.onMode,
    this.onModel,
  });

  final ChatRef chat;

  /// The chat as drawn now (`meta`: busy, effort, levels; `commands`).
  final ChatView view;
  final TextEditingController text;
  final FocusNode focus;
  final String modeLabel;
  final String modelLabel;
  final bool bypass;

  /// False on a device that may only look (or while Playdown is closed).
  final bool enabled;

  /// Send / not now / ■ Stop, for what is typed in [text] now.
  final ComposerSendMode sendMode;
  final EdgeInsets margin;
  final double? maxWidth;

  /// Sends a message (shown at once; [text] is cleared by the chat). False
  /// when nothing was sent.
  final bool Function(String text, {List<SendFile> files}) send;

  /// ■ while Claude works.
  final VoidCallback onStop;

  /// A short message in the chat's status bar (3.5 s).
  final void Function(String message) flash;

  /// The mode / model pills (null on a device that may only look).
  final VoidCallback? onMode;
  final VoidCallback? onModel;
}

typedef LiveComposerBuilder = Widget Function(BuildContext context, LiveComposerInput input);

/// The live composer; null = the plain [Composer].
class ComposerSlot extends Held<LiveComposerBuilder?> {
  const ComposerSlot(super.it);
}

void registerChatComposerSlot(Deps deps) {
  deps.lazy<ComposerSlot>((deps) => ComposerSlot(null));
}

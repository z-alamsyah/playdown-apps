// A synced turn (the desktop's flat turn object, remote.ts `simpleTurn`) as
// chat blocks, the same pieces the mock transcript uses:
//
//   u / c          your message (.ububble: pictures + files on it, a command
//                  in the code font), then the time row (.utime) with the
//                  copy button (✓ for 1.5 s after a copy), as on the desktop
//   div            a divider line (local replies such as /compact)
//   rows  text     markdown (parsed here, once per turn version)
//         think    "Thinking…" / "Thought for 4s" (.meta look)
//         note     a notice (.meta look, --danger for errors)
//         compact  "Conversation compacted"
//         tool     tool row (.tool) that opens (tool_card.dart), or the
//                  Workflow card (workflow_card.dart)
//         tl       a background task that ended (tool row look)
//   d + ms         "14:01 · 28s · $0.42 total" (.meta) with a copy button
//
// Holding a message opens its menu ([ChatUiState.onPress]).
//
// A message typed on this phone that has no turn yet ([PendingSend]) is drawn
// with exactly the blocks of the user part of a turn, so the real turn takes
// its place without a visible change: same bubble, and a status row with the
// height of the time row under it.

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/models.dart' show Dot;
import '../../data/sync/chat_sync.dart' show PictureError;
import '../../data/sync/models.dart';
import 'blocks.dart';
import 'chat_scope.dart';
import 'live_format.dart';
import 'look.dart';
import 'markdown.dart';
import 'messages.dart';
import 'pictures.dart';
import 'tool_card.dart';
import 'workflow_card.dart';

/// "14:01" (local time, 24 h) for a time in ms since 1970.
String turnClock(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}';
}

/// tools.ts `fmtDuration`: "28s", "3m 4s".
String turnDuration(int ms) {
  final s = (ms / 1000).round();
  if (s < 60) return '${s}s';
  return '${s ~/ 60}m ${s % 60}s';
}

/// lib.ts `shortDur`: "28s", "3m", "1h 2m".
String shortDuration(int ms) {
  final s = (ms / 1000).round();
  if (s < 60) return '${s}s';
  final m = s ~/ 60;
  return m < 60 ? '${m}m' : '${m ~/ 60}h ${m % 60}m';
}

/// The text of your message bubble: pictures and files first, then the text.
String bubbleText({required String text, int pics = 0, List<String> files = const [], String? command}) {
  final parts = <String>[
    if (pics > 0) pics == 1 ? 'Picture' : '$pics pictures',
    if (files.isNotEmpty) files.join(', '),
  ];
  final said = command == null ? text : '/$command${text.isEmpty ? '' : ' $text'}';
  if (said.isNotEmpty) parts.add(said);
  return parts.join('\n');
}

int? _int(Object? v) => v is int ? v : (v is num ? v.round() : null);
String? _str(Object? v) => v is String ? v : null;

/// Blocks of one turn. [key] says where it is (its `ix`); the open state of
/// its tool cards is kept under it. With [from] / [to]: only those of its rows
/// (your message comes with the first, the line under the reply with the last).
/// [rowBlocks] gives a row's blocks when they are at hand already.
List<ChatBlock> turnBlocks(
  Json t, {
  MdStyle style = MdStyle.chat,
  MdLinkTap? onTapLink,
  String? key,
  int from = 0,
  int? to,
  List<ChatBlock> Function(Json row, String key)? rowBlocks,
}) {
  final out = <ChatBlock>[];
  final k = key ?? _str(t['k']) ?? '';
  final u = _str(t['u']);
  // The command name, without its "/" (some senders include it).
  final c0 = _str(t['c']);
  final c = c0 != null && c0.startsWith('/') ? c0.substring(1) : c0;
  if (from == 0 && (u != null || c != null)) {
    var said = u ?? '';
    if (c != null && said.startsWith('/$c')) said = said.substring(c.length + 1).trimLeft();
    final files = t['fl'] is List ? [for (final f in t['fl'] as List) '$f'] : const <String>[];
    final pics = _int(t['i']) ?? 0;
    final ims = t['ims'] is List ? t['ims'] as List : const [];
    out.add(
      ChatBlock(
        TurnBubble(
          text: said,
          command: c,
          turnKey: _str(t['k']) ?? '',
          copyKey: k,
          copyText: c == null && (u ?? '').trim().isNotEmpty ? u : null,
          pictures: [for (var n = 0; n < pics; n++) safePicBytes(n < ims.length ? ims[n] : null)],
          files: files,
        ),
        top: UserBubble.margin,
        bottom: UserBubble.margin,
      ),
    );
    final ts = _int(t['ts']);
    out.add(
      ChatBlock(
        TurnTime(
          ts == null ? '' : turnClock(ts),
          copyKey: k,
          copyText: c == null && (u ?? '').trim().isNotEmpty ? u : null,
        ),
        bottom: TimeRow.bottom,
      ),
    );
  }
  final div = _str(t['div']);
  if (div != null) {
    out.add(ChatDivider(div).block());
    return out;
  }
  if (t['rows'] is List) {
    final rows = t['rows'] as List;
    // Rows left out at the start count, so a row keeps its place and its key
    // when they come.
    final cut = _int(t['cut']) ?? 0;
    final all = cut + rows.length;
    final end = to == null || to > all ? all : to;
    if (from == 0 && cut > 0) out.add(EarlierSteps(count: cut, turn: int.tryParse(k)).block());
    for (var i = math.max(from, cut); i < end; i++) {
      final r = rows[i - cut];
      if (r is! Map) continue;
      final row = r is Json ? r : r.cast<String, dynamic>();
      out.addAll(rowBlocks?.call(row, '$k:$i') ?? liveRowBlocks(row, '$k:$i', style, onTapLink));
    }
    if (end < all) return out;
  }
  if (t['d'] == true) {
    final te = _int(t['te']), ms = _int(t['ms']);
    final cost = t['cost'] is num ? (t['cost'] as num).toDouble() : null;
    final line = [
      if (te != null) turnClock(te),
      if (ms != null && ms > 0) turnDuration(ms),
      if (ms != null && ms > 0 && cost != null && cost > 0) '\$${cost.toStringAsFixed(2)} total',
    ].join(' · ');
    final said = replyText(t);
    if (said.isNotEmpty) {
      out.add(ChatBlock(ReplyMeta(line, copyKey: '$k:r', copyText: said)));
    } else if (line.isNotEmpty) {
      out.add(MetaText(line).block());
    }
  }
  return out;
}

/// What Claude wrote in turn [t] (markdown, without its tools).
String replyText(Json t) => [
  if (t['rows'] is List)
    for (final r in t['rows'] as List)
      if (r is Map && r['t'] == 'text' && r['x'] is String && (r['x'] as String).trim().isNotEmpty) (r['x'] as String).trim(),
].join('\n\n');

/// The row of your messages the pin at the top may show (not a command or a
/// divider), as the desktop's `.cu-user[data-turn]`; null = none.
String? pinText(Json t) {
  if (t['u'] is! String || t['c'] != null || t['div'] != null) return null;
  final said = (t['u'] as String).trim();
  return said.isNotEmpty ? said : ((_int(t['i']) ?? 0) > 0 ? '🖼 Picture' : 'Attached files');
}

/// Copies [text]; the ✓ shows at [copyKey].
Future<void> copyMessage(ChatUiState? ui, String text, String copyKey) async {
  try {
    if (ui?.onWholeReply case final whole?) {
      final all = await whole(copyKey, text);
      if (all == null) return ui?.showFlash('Could not load all of it. Nothing was copied.');
      text = all;
    }
    await Clipboard.setData(ClipboardData(text: text));
    ui?.markCopied(copyKey);
  } catch (_) {
    ui?.showFlash('Could not copy.');
  }
}

/// At the top of a very long turn that came without its first [count] rows:
/// a tap brings them.
class EarlierSteps extends StatefulWidget {
  const EarlierSteps({super.key, required this.count, required this.turn});

  final int count;

  /// The turn's `ix`.
  final int? turn;

  ChatBlock block() => ChatBlock(this, top: 4, bottom: 4);

  @override
  State<EarlierSteps> createState() => _EarlierStepsState();
}

class _EarlierStepsState extends State<EarlierSteps> {
  bool _busy = false;

  Future<void> _load() async {
    final ui = ChatScope.maybeOf(context), ix = widget.turn;
    if (_busy || ix == null || ui?.onLoadWhole == null) return;
    if (!ui!.isOnline()) return ui.showFlash('Not connected.');
    setState(() => _busy = true);
    final ok = await ui.onLoadWhole!(ix);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) ui.showFlash('Could not load the earlier steps.');
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _load,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          _busy ? 'Loading…' : 'Show ${widget.count} earlier ${widget.count == 1 ? 'step' : 'steps'}',
          style: _small(_busy ? PdColors.faint : PdColors.primary),
        ),
      ),
    ),
  );
}

/// Blocks of one row of a turn (also a subagent's rows inside a tool card).
/// [key] is the row's place, for the open state of its card.
List<ChatBlock> liveRowBlocks(Json r, String key, MdStyle style, MdLinkTap? onTapLink) {
  switch (r['t']) {
    case 'text':
      return markdownBlocks(_str(r['x']) ?? '', style: style, onTapLink: onTapLink);
    case 'think':
      final ms = _int(r['ms']) ?? 0;
      final s = r['on'] == true
          ? 'Thinking…'
          : ms > 0
          ? 'Thought for ${(ms / 1000).round().clamp(1, 1 << 30)}s'
          : 'Thought';
      return [ChatNote(s).block()];
    case 'note':
      return [ChatNote(_str(r['x']) ?? '', error: r['l'] == 'error').block()];
    case 'compact':
      return [const ChatDivider('Conversation compacted').block()];
    case 'tool':
      if (r['n'] == 'Workflow' && r['wf'] is Map) return [WorkflowCard(row: r, rowKey: key).block()];
      return [LiveToolRow(row: r, rowKey: key, style: style, onTapLink: onTapLink).block()];
    case 'tl':
      final n = _str(r['n']);
      return [
        ToolRow(
          name: _str(r['w']) ?? '',
          detail: n == null || n.isEmpty ? '' : '“$n”',
          dot: r['ok'] == true ? Dot.ok : Dot.ask,
          trailing: _str(r['e']),
        ).block(),
      ];
  }
  return const [];
}

/// Your message in a live chat: pictures (tap to open), files, a command,
/// the text; holding it opens its menu.
class TurnBubble extends StatefulWidget {
  const TurnBubble({
    super.key,
    required this.text,
    this.command,
    this.turnKey = '',
    this.copyKey = '',
    this.copyText,
    this.pictures = const [],
    this.files = const [],
    this.onOpenPicture,
    this.send,
  });

  final String text;
  final String? command;

  /// The message while it has no turn yet.
  final PendingSend? send;

  /// The turn's `k` (`ui_pic` asks by it).
  final String turnKey;

  /// Where the ✓ shows after a copy ([TurnTime.copyKey]).
  final String copyKey;

  /// What the menu copies; null = nothing to copy (a command, pictures only).
  final String? copyText;
  final List<Uint8List?> pictures;
  final List<String> files;

  /// Overrides opening the viewer (messages still on their way).
  final void Function(int n, Uint8List? thumb)? onOpenPicture;

  @override
  State<TurnBubble> createState() => _TurnBubbleState();
}

class _TurnBubbleState extends State<TurnBubble> {
  ChatUiState? _ui;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _forget();
    _ui = ChatScope.maybeOf(context);
    if (widget.copyKey.isNotEmpty) _ui?.bubbles[widget.copyKey] = context;
  }

  void _forget() {
    if (_ui?.bubbles[widget.copyKey] == context) _ui!.bubbles.remove(widget.copyKey);
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  void _held(LongPressStartDetails d) {
    final w = widget;
    final text = w.copyText ?? '';
    final open = _ui?.onPress;
    if (open == null) {
      if (text.isNotEmpty) unawaited(copyMessage(_ui, text, w.copyKey));
      return;
    }
    open(
      context,
      ChatPress(
        at: d.globalPosition,
        mine: true,
        turnKey: w.command == null ? w.turnKey : '',
        text: text,
        send: w.send,
        copyKey: w.copyKey,
      ),
    );
  }

  void _open(BuildContext context, int n, Uint8List? thumb) {
    final ui = ChatScope.read(context);
    final load = ui?.onLoadPicture;
    showPictureViewer(
      context,
      thumb: thumb,
      load: () => load == null ? Future.error(const PictureError('offline')) : load(widget.turnKey, n),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final atts = w.pictures.isEmpty && w.files.isEmpty
        ? null
        : BubbleAttachments(
            pictures: w.pictures,
            files: w.files,
            onOpen: w.onOpenPicture ?? (n, thumb) => _open(context, n, thumb),
          );
    final hold = w.command == null && ChatLook.holdForMenu ? _held : null;
    final ui = _ui;
    if (ui == null || ChatLook.fold == null || w.command != null) {
      return UserBubble(w.text, attachments: atts, command: w.command, onLongPressStart: hold);
    }
    final key = 'fold:${w.copyKey}';
    return ListenableBuilder(
      listenable: ui,
      builder: (context, _) {
        final open = ui.unfolded || ui.isOpen(key, false);
        void flip() => ui.flip(key, open);
        return UserBubble(
          w.text,
          attachments: atts,
          onLongPressStart: hold,
          open: open,
          onFold: () => ui.unfolded || (ui.hasSelection?.call() ?? false)
              ? null
              : () => ui.keepTop == null ? flip() : ui.keepTop!(this.context, flip, show: open),
        );
      },
    );
  }
}

/// The copy button by a message's time (desktop CopyButton.svelte): two
/// sheets, a ✓ for 1.5 s after a copy.
class CopyButton extends StatelessWidget {
  const CopyButton({super.key, required this.text, required this.copyKey, this.end = false});

  final String text;
  final String copyKey;

  /// The free room for the finger goes to the right (before a time on the
  /// left edge), else to the left.
  final bool end;

  @override
  Widget build(BuildContext context) {
    final ui = ChatScope.maybeOf(context);
    Widget icon(bool done) => Semantics(
      button: true,
      label: done ? 'Copied' : 'Copy message',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(copyMessage(ui, text, copyKey)),
        child: SizedBox(
          width: 36,
          height: TimeRow.height,
          child: Align(
            alignment: end ? Alignment.centerLeft : Alignment.centerRight,
            child: Icon(done ? PdIcons.check : PdIcons.copy, size: 13, color: done ? PdColors.primary : PdColors.faint),
          ),
        ),
      ),
    );
    if (ui == null) return icon(false);
    return ValueListenableBuilder<String?>(
      valueListenable: ui.copied,
      builder: (context, copied, _) => icon(copied == copyKey && copyKey.isNotEmpty),
    );
  }
}

/// Under Claude's reply: the copy button, then "14:01 · 28s · $0.42 total"
/// (the order of the row under your message).
class ReplyMeta extends StatelessWidget {
  const ReplyMeta(this.text, {super.key, required this.copyKey, required this.copyText});

  final String text;
  final String copyKey;
  final String copyText;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: TimeRow.height,
    child: Stack(
      alignment: Alignment.centerLeft,
      children: [
        if (text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 18),
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: _small(PdColors.faint)),
          ),
        CopyButton(text: copyText, copyKey: copyKey, end: true),
      ],
    ),
  );
}

/// The `.utime` row of a live turn ([TimeRow]) with the copy button.
class TurnTime extends StatelessWidget {
  const TurnTime(this.time, {super.key, this.copyKey = '', this.copyText});

  final String time;
  final String copyKey;

  /// Null = nothing to copy.
  final String? copyText;

  @override
  Widget build(BuildContext context) {
    if (copyText == null) return TimeRow(time);
    return SizedBox(
      height: TimeRow.height,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          CopyButton(text: copyText!, copyKey: copyKey),
          if (time.isNotEmpty) ...[
            const SizedBox(width: 5),
            Text(time, maxLines: 1, style: _small(PdColors.faint)),
          ],
        ],
      ),
    );
  }
}

/// Blocks of a message that has no turn yet: the bubble the turn will have,
/// and [SendStatus] where the turn has its time row.
List<ChatBlock> pendingBlocks(PendingSend p, {VoidCallback? onRetry, VoidCallback? onCancel}) {
  final pics = <Uint8List?>[];
  final files = <String>[];
  for (final f in p.files) {
    if (f.mime.startsWith('image/')) {
      pics.add(f.thumb);
    } else {
      files.add(f.name);
    }
  }
  return [
    ChatBlock(
      TurnBubble(
        text: p.text,
        pictures: pics,
        files: files,
        onOpenPicture: (_, _) {},
        copyKey: 's:${p.cid}',
        copyText: p.text.trim().isEmpty ? null : p.text,
        send: p,
      ),
      top: UserBubble.margin,
      bottom: UserBubble.margin,
    ),
    SendStatus(p, onRetry: onRetry, onCancel: onCancel).block(),
  ];
}

TextStyle _small(Color color) => MdStyle.chat.text(size: PdFontSize.s12, color: color);

/// The `.utime` row of a turn: right aligned 12px --faint, one line in a row
/// a finger can hit. Empty when the turn has no time (it keeps the height, so
/// a turn looks the same with and without one).
class TimeRow extends StatelessWidget {
  const TimeRow(this.time, {super.key});

  final String time;

  static const height = 26.0;
  static const bottom = 4.0;

  ChatBlock block() => ChatBlock(this, bottom: bottom);

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Align(
      alignment: Alignment.centerRight,
      child: Text(time, maxLines: 1, style: _small(PdColors.faint)),
    ),
  );
}

/// Under a message still on its way: a small spinner (sending / waiting for
/// the connection), "Sends when Claude is done · Cancel", or "Not sent · Retry". Same box as [TimeRow].
class SendStatus extends StatelessWidget {
  const SendStatus(this.send, {super.key, this.onRetry, this.onCancel});

  final PendingSend send;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;

  static String queued(String agent) => 'Sends when $agent is done';

  ChatBlock block() => ChatBlock(this, bottom: TimeRow.bottom);

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (send.state == SendState.failed) {
      child = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Not sent · ', style: _small(PdColors.danger)),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onRetry,
            child: Text('Retry', style: _small(PdColors.primary).copyWith(fontWeight: FontWeight.w500)),
          ),
        ],
      );
    } else if (send.state == SendState.queued) {
      child = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${queued(ChatScope.maybeOf(context)?.agent ?? 'Claude')} · ', style: _small(PdColors.faint)),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onCancel,
            child: Text('Cancel', style: _small(PdColors.primary).copyWith(fontWeight: FontWeight.w500)),
          ),
        ],
      );
    } else {
      child = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (send.state == SendState.waiting) ...[
            Text('Waiting for connection', style: _small(PdColors.faint)),
            const SizedBox(width: 6),
          ] else if (send.progress case final p? when p < 1) ...[
            Text('Uploading ${(p * 100).floor()}%', style: _small(PdColors.faint)),
            const SizedBox(width: 6),
          ],
          const SizedBox.square(
            dimension: 10,
            child: CircularProgressIndicator(strokeWidth: 1.5, color: PdColors.faint),
          ),
        ],
      );
    }
    return SizedBox(
      height: TimeRow.height,
      child: Align(alignment: Alignment.centerRight, child: child),
    );
  }
}

/// A line across the chat with a label in the middle (local replies,
/// "Conversation compacted"). 12px --faint, margin 8 0.
class ChatDivider extends StatelessWidget {
  const ChatDivider(this.text, {super.key});

  final String text;

  ChatBlock block() => ChatBlock(this, top: 8, bottom: 8);

  /// A day divider ("Today", "Mon, 22 Dec"): more room above it.
  ChatBlock dayBlock() => ChatBlock(this, top: 18, bottom: 8);

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Expanded(child: Divider(height: 1, thickness: 1, color: PdColors.border)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Text(text, style: _small(PdColors.faint)),
      ),
      const Expanded(child: Divider(height: 1, thickness: 1, color: PdColors.border)),
    ],
  );
}

/// Thinking / notice line: the `.meta` look ([error] in --danger), margin
/// 0 0 8 like a paragraph.
class ChatNote extends StatelessWidget {
  const ChatNote(this.text, {super.key, this.error = false});

  final String text;
  final bool error;

  ChatBlock block() => ChatBlock(this, bottom: 8);

  @override
  Widget build(BuildContext context) => Text(text, style: _small(error ? PdColors.danger : PdColors.faint));
}

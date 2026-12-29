// What sits between a live chat's transcript and its composer (PhoneChat.svelte
// `#cerr`, `#wfpill`, `#cbar`), in the design's tokens:
//
//   ChatErrorBox     the session's error (`meta.err`)
//   BackgroundPill   "2 agents running" (desktop AgentsPill); opens the sheet
//   BackgroundSheet  "Running in the background": workflows with their agents,
//                    agents, commands; a tap goes to the card in the chat
//   ChatStatusBar    "Working…" / "Waiting for your answer" / "web-app ·
//                    12.3k tokens · $0.42" with a small picture before it
//                    (status_mark.dart), or a short message for 3.5 s
//                    ("Copied", "Not connected…")

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../chrome/fetch_line.dart';
import '../chrome/sheet.dart';
import 'live_format.dart';
import 'markdown.dart';
import 'status_mark.dart';
import 'tool_card.dart' show ChatLiveColors;
import 'turns.dart' show shortDuration;

TextStyle _t(double size, {FontWeight weight = FontWeight.w400, Color color = PdColors.text}) =>
    MdStyle.chat.text(size: size, weight: weight, color: color).copyWith(height: 1.35);

Widget _centred(double? maxWidth, Widget child) => maxWidth == null
    ? child
    : Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: SizedBox(width: double.infinity, child: child),
        ),
      );

Widget _dot(Color color) => Container(
  width: PdSize.dot,
  height: PdSize.dot,
  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
);

/// The session's error line (`meta.err`).
class ChatErrorBox extends StatelessWidget {
  const ChatErrorBox(this.text, {super.key, this.maxWidth});

  final String text;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) => _centred(
    maxWidth,
    Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: ChatLiveColors.errBg,
        border: Border.all(color: ChatLiveColors.errBorder),
        borderRadius: BorderRadius.circular(PdRadius.r8),
      ),
      child: Text(text, style: _t(PdFontSize.s12_5, color: ChatLiveColors.errText)),
    ),
  );
}

/// "1 workflow running (3 agents) · 2 agents running" above the composer.
class BackgroundPill extends StatelessWidget {
  const BackgroundPill({super.key, required this.background, this.onTap});

  final ChatBackground background;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
    child: Center(
      child: Semantics(
        button: true,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
            decoration: BoxDecoration(
              color: PdColors.elev,
              border: Border.all(color: PdColors.border),
              borderRadius: BorderRadius.circular(PdRadius.r16),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                background.spinning ? const ChatStatusMark(ChatStatusKind.starting, size: 12) : _dot(PdColors.ok),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    background.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(PdFontSize.s13, color: PdColors.softText),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// "Running in the background" (PhoneChat.svelte sheet `wf`). [onPick] gets
/// the id of the card to go to (a workflow's or a task's tool id).
class BackgroundSheet extends StatelessWidget {
  const BackgroundSheet({super.key, required this.background, this.onPick});

  static const title = 'Running in the background';

  final ChatBackground background;
  final ValueChanged<String>? onPick;

  Widget _tap(String id, Widget child) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onPick == null ? null : () => onPick!(id),
    child: child,
  );

  Widget _task(String id, {required Color dot, required String name, required String sub, String? time}) => _tap(
    id,
    Padding(
      padding: const EdgeInsets.fromLTRB(34, 7, 24, 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 6), child: _dot(dot)),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(name, style: _t(PdFontSize.s14, weight: FontWeight.w600)),
                if (sub.isNotEmpty)
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(PdFontSize.s12_5, color: PdColors.muted)),
              ],
            ),
          ),
          if (time != null) ...[
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(time, style: _t(PdFontSize.s12, color: PdColors.faint)),
            ),
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final b = background;
    final rows = <Widget>[
      for (final w in b.workflows) ...[
        _tap(
          w.id,
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 6),
            child: Row(
              children: [
                Expanded(child: Text(w.name, style: _t(PdFontSize.s14_5, weight: FontWeight.w700))),
                const SizedBox(width: 8),
                Text('${w.agents.length} active', style: _t(PdFontSize.s12_5, color: PdColors.muted)),
              ],
            ),
          ),
        ),
        if (w.agents.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(34, 7, 24, 7),
            child: Text('Between agents…', style: _t(PdFontSize.s13, color: PdColors.muted)),
          ),
        for (final (label, step) in w.agents) _task(w.id, dot: PdColors.primary, name: label, sub: step),
      ],
      for (final a in b.agents)
        _task(a.id, dot: PdColors.primary, name: a.name, sub: a.detail, time: shortDuration(a.elapsed ?? 0)),
      for (final c in b.commands)
        _task(c.id, dot: PdColors.ok, name: c.name, sub: 'command', time: shortDuration(c.elapsed ?? 0)),
    ];
    final maxH = MediaQuery.sizeOf(context).height * .85;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: PdSheet(
        title: title,
        bottomPadding: PdSpace.s26 + MediaQuery.paddingOf(context).bottom,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: rows),
            ),
          ),
        ],
      ),
    );
  }
}

/// The line above the composer: [flash] while it has a message, else
/// [status]. Nothing when both are empty.
class ChatStatusBar extends StatelessWidget {
  const ChatStatusBar({
    super.key,
    required this.status,
    required this.flash,
    this.kind = ChatStatusKind.idle,
    this.maxWidth,
    this.fetching = false,
  });

  static const updating = 'Updating…';

  final String status;

  /// The picture before [status].
  final ChatStatusKind kind;
  final ValueListenable<String?> flash;
  final double? maxWidth;

  /// Asking the computer for what is new: said in place of [status], which is
  /// of before.
  final bool fetching;

  @override
  Widget build(BuildContext context) =>
      PdFetching(active: fetching, builder: (context, shown) => _line(shown ? updating : status, shown ? ChatStatusKind.starting : kind));

  Widget _line(String status, ChatStatusKind kind) => ValueListenableBuilder<String?>(
    valueListenable: flash,
    builder: (context, msg, _) {
      final text = msg ?? status;
      if (text.isEmpty) return const SizedBox.shrink();
      return _centred(
        maxWidth,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
          child: Row(
            children: [
              // A short message is not about what the chat does.
              if (msg == null) ...[ChatStatusMark(kind), const SizedBox(width: 6)],
              Expanded(
                child: Text(
                  text,
                  key: const ValueKey('chat-status'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: msg == null && kind != ChatStatusKind.idle
                      ? _t(PdFontSize.s12_5, weight: FontWeight.w600, color: PdColors.softText)
                      : _t(PdFontSize.s12, color: PdColors.faint),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

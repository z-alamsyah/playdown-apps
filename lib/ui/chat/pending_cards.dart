// What Claude waits on, in a live chat (Perm.svelte, page.html `permNode()`),
// in the look of the design's permission card (`.card.ask`: --warn-c,
// radius 16, padding 12 14, `.btn` buttons):
//
//   question    "Claude has a question": every question (header, question,
//               answers with their descriptions; one pick, or several for a
//               multi-select), "Submit answers" once each has a pick, "Skip".
//   plan        "Ready to code? Claude's plan:", the plan, then
//               "Yes, auto-accept edits" / "Yes, ask before each edit" /
//               "No, keep planning".
//   permission  "Allow Bash?", the command / diff, "Yes", "Yes, <always>",
//               "No", and a reason for the No.
//
// A device that may only look gets no buttons (and the desktop's note).

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import 'blocks.dart';
import 'chat_scope.dart';
import 'css_box.dart';
import 'live_format.dart';
import 'markdown.dart';
import 'tool_card.dart' show ChatCodeBlock, ChatDiffBlock;

/// Yes to a request (see [ChatSync.allow]).
typedef PendingAllow = void Function(String req, {bool always, String? mode, Map<String, String>? answers});

/// No to a request, with an optional reason (see [ChatSync.deny]).
typedef PendingDeny = void Function(String req, {String? message});

TextStyle _t(double size, {FontWeight weight = FontWeight.w400, Color color = PdColors.text, double height = 1.4}) =>
    MdStyle.chat.text(size: size, weight: weight, color: color).copyWith(height: height);

/// Texts of the cards (Perm.svelte).
abstract final class PendingTexts {
  static String question(String agent) => '$agent has a question';
  static const submit = 'Submit answers';
  static const skip = 'Skip';
  static String planTitle(String agent) => "Ready to code? $agent's plan:";
  static const planAuto = 'Yes, auto-accept edits';
  static const planAsk = 'Yes, ask before each edit';
  static const planNo = 'No, keep planning';
  static const yes = 'Yes';
  static const no = 'No';
  static const reason = 'Reason, if No (optional)';
  static const viewOnly = 'View only: answer on the computer.';
}

class LivePendingCard extends StatefulWidget {
  const LivePendingCard({super.key, required this.request, this.onAllow, this.onDeny, this.readOnly = false, this.note});

  final PendingRequest request;

  /// Null (with [onDeny]) on a device that may not answer.
  final PendingAllow? onAllow;
  final PendingDeny? onDeny;

  /// No buttons at all: the card as text, [note] below.
  final bool readOnly;
  final String? note;

  ChatBlock block() => ChatBlock(this, top: 8, bottom: 8, key: ValueKey('p:${request.req}'));

  @override
  State<LivePendingCard> createState() => _LivePendingCardState();
}

class _LivePendingCardState extends State<LivePendingCard> {
  ChatUiState? _ui;
  ChatUiState? _own;

  ChatUiState get ui => _ui!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final u = ChatScope.maybeOf(context) ?? (_own ??= ChatUiState());
    if (u != _ui) {
      _ui?.removeListener(_changed);
      _ui = u..addListener(_changed);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ui?.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  PendingRequest get p => widget.request;
  bool get _ro => widget.readOnly;

  @override
  Widget build(BuildContext context) {
    final children = switch (p.kind) {
      PendingKind.question => _question(),
      PendingKind.plan => _plan(),
      PendingKind.permission => _permission(),
    };
    if (_ro && widget.note != null) {
      children
        ..add(const SizedBox(height: 8))
        ..add(Text(widget.note!, style: _t(PdFontSize.s13_5, color: PdColors.muted)));
    }
    return SnapBox(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: PdColors.warnC, borderRadius: BorderRadius.circular(PdRadius.r16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  Widget _title(String text, {String? small}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(text: text),
          if (small != null && small.isNotEmpty)
            TextSpan(text: ' $small', style: _t(PdFontSize.s13_5, color: PdColors.muted)),
        ],
      ),
      style: _t(PdFontSize.s15_5, weight: FontWeight.w500, height: 1.3),
    ),
  );

  List<Widget> _question() {
    final out = <Widget>[_title(PendingTexts.question(ui.agent))];
    for (var qi = 0; qi < p.questions.length; qi++) {
      final q = p.questions[qi];
      final picks = ui.picks(p.req, qi);
      out.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (q.header.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    q.header.toUpperCase(),
                    style: _t(PdFontSize.s11, weight: FontWeight.w700, color: PdColors.muted).copyWith(letterSpacing: 0.66),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(q.question, style: _t(PdFontSize.s13_5, weight: FontWeight.w600)),
              ),
              for (final (label, desc) in q.options)
                _Option(
                  label: label,
                  description: desc,
                  on: picks.contains(label),
                  onTap: _ro ? null : () => ui.pick(p.req, qi, label, multi: q.multi),
                ),
            ],
          ),
        ),
      );
    }
    if (!_ro) {
      final answers = p.answers((qi) => ui.picks(p.req, qi));
      out.add(
        _buttons([
          _CardButton(
            PendingTexts.submit,
            filled: true,
            onTap: answers == null || widget.onAllow == null ? null : () => widget.onAllow!(p.req, answers: answers),
          ),
          _CardButton(PendingTexts.skip, danger: true, onTap: widget.onDeny == null ? null : () => widget.onDeny!(p.req)),
        ]),
      );
    }
    return out;
  }

  List<Widget> _plan() {
    final allow = widget.onAllow, deny = widget.onDeny;
    return [
      _title(PendingTexts.planTitle(ui.agent)),
      Container(
        constraints: const BoxConstraints(maxHeight: 220),
        decoration: BoxDecoration(
          color: PdColors.bg,
          border: Border.all(color: PdColors.border),
          borderRadius: BorderRadius.circular(PdRadius.r8),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: BlockColumn(markdownBlocks(p.plan ?? '', onTapLink: ui.onOpenLink), keepOuter: false),
        ),
      ),
      if (!_ro) ...[
        const SizedBox(height: 10),
        _buttons([
          _CardButton(PendingTexts.planAuto, filled: true, onTap: allow == null ? null : () => allow(p.req, mode: 'acceptEdits')),
          _CardButton(PendingTexts.planAsk, onTap: allow == null ? null : () => allow(p.req, mode: 'default')),
          _CardButton(PendingTexts.planNo, danger: true, onTap: deny == null ? null : () => deny(p.req)),
        ]),
      ],
    ];
  }

  List<Widget> _permission() {
    final allow = widget.onAllow, deny = widget.onDeny;
    final cmd = p.cmd;
    final out = <Widget>[
      _title(p.title, small: cmd == null || cmd.isEmpty ? p.detail : null),
      if (cmd != null && cmd.isNotEmpty) ...[ChatCodeBlock('\$ $cmd', maxHeight: 160), const SizedBox(height: 8)],
      if (p.diff.isNotEmpty) ...[ChatDiffBlock(p.diff, maxHeight: 160), const SizedBox(height: 8)],
    ];
    if (_ro) return out;
    final reason = ui.reasonFor(p.req);
    out
      ..add(const SizedBox(height: 2))
      ..add(
        _buttons([
          _CardButton(PendingTexts.yes, filled: true, onTap: allow == null ? null : () => allow(p.req)),
          if (p.alwaysLabel != null)
            _CardButton(p.alwaysLabel!, onTap: allow == null ? null : () => allow(p.req, always: true)),
          _CardButton(PendingTexts.no, danger: true, onTap: deny == null ? null : () => deny(p.req, message: reason.text)),
        ]),
      )
      ..add(const SizedBox(height: 8))
      ..add(
        TextField(
          key: ValueKey('reason-${p.req}'),
          controller: reason,
          enabled: deny != null,
          maxLines: 1,
          style: _t(PdFontSize.s14),
          cursorColor: PdColors.primary,
          decoration: InputDecoration(
            isDense: true,
            hintText: PendingTexts.reason,
            hintStyle: _t(PdFontSize.s14, color: PdColors.faint),
            filled: true,
            fillColor: PdColors.bg,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(PdRadius.r10),
              borderSide: const BorderSide(color: PdColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(PdRadius.r10),
              borderSide: const BorderSide(color: PdColors.primary),
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(PdRadius.r10),
              borderSide: const BorderSide(color: PdColors.border),
            ),
          ),
        ),
      );
    return out;
  }

  /// Two buttons per row, an odd last one across the whole width (Tauri
  /// `.acts` `flex: 1 1 40%`).
  static Widget _buttons(List<Widget> buttons) {
    final rows = <Widget>[];
    for (var i = 0; i < buttons.length; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 8));
      rows.add(
        i + 1 < buttons.length
            ? Row(children: [Expanded(child: buttons[i]), const SizedBox(width: 8), Expanded(child: buttons[i + 1])])
            : buttons[i],
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: rows);
  }
}

/// An answer of a question card: a row to pick (picked: --sc, --primary border).
class _Option extends StatelessWidget {
  const _Option({required this.label, required this.description, required this.on, this.onTap});

  final String label;
  final String description;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: on ? PdColors.pc : PdColors.highest,
            border: Border.all(color: on ? PdColors.primary : PdColors.border),
            borderRadius: BorderRadius.circular(PdRadius.r12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: _t(PdFontSize.s14, color: on ? PdColors.onPc : PdColors.text)),
              if (description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(description, style: _t(PdFontSize.s12, color: PdColors.muted)),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// `.btn` of a card (36 high, radius 18, 14px 500): [filled] --primary, else
/// outlined; [danger] text for No / Skip. Without [onTap] it is greyed out.
class _CardButton extends StatelessWidget {
  const _CardButton(this.label, {this.filled = false, this.danger = false, this.onTap});

  final String label;
  final bool filled;
  final bool danger;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: filled ? PdColors.primary : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PdRadius.r18),
        side: filled ? BorderSide.none : const BorderSide(color: PdColors.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: PdSize.button),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          alignment: Alignment.center,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: _t(
              PdFontSize.s14,
              weight: FontWeight.w500,
              height: 1.25,
              color: filled
                  ? PdColors.onPrimary
                  : danger
                  ? PdColors.danger
                  : PdColors.primary,
            ),
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: onTap == null ? Opacity(opacity: .4, child: button) : button,
    );
  }
}

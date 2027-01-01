// Composer (`.composer`): text field on top, then the button row
// `+ · Mode · Model · (space) · mic · send`.
//
// Mockup CSS (final overrides applied):
//   .composer  margin 0 12 6, border 1 --border, radius 22, padding 14 10 8 14
//              (top 14 instead of 10: user decision 2026-12-26)
//   .ph        15px --faint, margin-bottom 8 (line box 18px)
//   .cr        flex, gap 6, align center
//   .cb        36x36 circle --highest, icon 18 --muted; .send --primary, icon
//              white; + in the text colour (user decision 2026-12-26)
//   .model     36 high pill --highest, padding 0 11, 13.5px 600
//   mode       an icon button (user decision 2026-12-25; was a text pill), the
//              icon of the mode, red while it is Bypass
//   .open      --sc background, --on-pc text   (sheet for that pill is open)
//   .dim       opacity .45                      (pills while recording)
//   voice on   red border, row [● 0:07 · wave · Listening…] (gap 10, 26 high),
//              live transcript (tentative words --muted), ✕ instead of +,
//              red ■ (.cb.rec) instead of mic (P4e)
//   bypass     red border (P4c note: "composer gets a red line")
//   .attach    chips 40 high (a finger fits on ✕; mockup: 30), radius 10,
//              --highest, 12.5px, gap 6

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import 'look.dart';

/// Live voice state shown in the composer (P4e).
@immutable
class ComposerVoice {
  const ComposerVoice({
    required this.timer,
    required this.wave,
    this.listeningLabel = 'Listening…',
    this.transcript = '',
    this.tentative = '',
    this.live = false,
    this.language,
    this.onLanguage,
  });

  /// e.g. "● 0:07" (the dot is part of the label).
  final String timer;

  /// Bar heights in px (max 26), oldest first.
  final List<double> wave;
  final String listeningLabel;

  /// Final words so far.
  final String transcript;

  /// Words not settled yet, drawn in --muted after [transcript].
  final String tentative;

  /// A recording in progress: the waveform shows its newest bars.
  final bool live;

  /// The language listened for ("Indonesia"), a button when [onLanguage] is
  /// set; null = not shown.
  final String? language;
  final VoidCallback? onLanguage;
}

/// An attached image/file chip above the text (`.attach span`).
@immutable
class ComposerAttachment {
  const ComposerAttachment({required this.label, this.icon = PdIcons.photo, this.thumb, this.onRemove, this.onOpen});

  /// The file's name; the chip shows [shortLabel] of it.
  final String label;
  final IconData icon;

  /// A picture's bytes: drawn as a small thumbnail in place of [icon].
  final Uint8List? thumb;
  final VoidCallback? onRemove;

  /// Shows what is attached (pictures only).
  final VoidCallback? onOpen;

  static const maxLabel = 8;

  /// At most [maxLabel] characters of the name, then "…".
  String get shortLabel {
    final c = label.characters;
    return c.length <= maxLabel ? label : '${c.take(maxLabel)}…';
  }
}

/// Which composer control is highlighted because its sheet is open (`.open`).
enum ComposerOpen { none, attach, mode, model }

/// What the round button at the right does (the Tauri app's `sendBtn`).
enum ComposerSendMode {
  /// Send (--primary).
  send,

  /// Send, but not now (Claude is working or starting): --highest, --faint.
  disabled,

  /// Claude is working and nothing is typed: ■ stops it (--primary).
  stop,
}

class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.modeLabel,
    required this.modelLabel,
    this.placeholder = 'Message Claude…',
    this.controller,
    this.focusNode,
    this.modeIcon,
    this.open = ComposerOpen.none,
    this.bypass = false,
    this.voice,
    this.attachments = const [],
    this.enabled = true,
    this.sendMode = ComposerSendMode.send,
    this.margin = defaultMargin,
    this.maxWidth,
    this.onAttach,
    this.onMode,
    this.onModel,
    this.onMic,
    this.onSend,
    this.onStop,
    this.onVoiceCancel,
    this.onVoiceStop,
    this.onChanged,
  });

  /// The mode's name, e.g. "Manual": read out and shown on a long press.
  final String modeLabel;

  /// Model pill text, e.g. "Opus 5.5".
  final String modelLabel;
  final String placeholder;

  /// Text being typed. When null the composer keeps its own controller.
  final TextEditingController? controller;
  final FocusNode? focusNode;

  /// The mode's icon (null = the shield of Manual).
  final IconData? modeIcon;
  final ComposerOpen open;

  /// "Bypass permissions" mode active: red border.
  final bool bypass;

  /// Non-null = recording (P4e voice on).
  final ComposerVoice? voice;
  final List<ComposerAttachment> attachments;
  final bool enabled;

  /// Send / not now / stop (live chats; the mock screens always send).
  final ComposerSendMode sendMode;

  /// Outer margin: the same at the sides and below.
  final EdgeInsets margin;

  /// Centre the composer at most this wide (tablet: 740 in T3/T3e, 800 in T3d).
  final double? maxWidth;

  final VoidCallback? onAttach;
  final VoidCallback? onMode;
  final VoidCallback? onModel;
  final VoidCallback? onMic;

  /// Send pressed (while recording: stop and send). Receives the current text.
  final ValueChanged<String>? onSend;

  /// ■ pressed while Claude works ([ComposerSendMode.stop]).
  final VoidCallback? onStop;

  /// ✕ while recording: cancel and discard.
  final VoidCallback? onVoiceCancel;

  /// ■ while recording: stop, keep the text for editing.
  final VoidCallback? onVoiceStop;
  final ValueChanged<String>? onChanged;

  static const defaultMargin = EdgeInsets.fromLTRB(12, 0, 12, 12);

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  TextEditingController? _own;

  TextEditingController get _controller => widget.controller ?? (_own ??= TextEditingController());

  /// A shift key went down on a real keyboard. Some on-screen keyboards send
  /// their Enter with shift on (a capital comes next): that stays a new line.
  bool _shift = false;

  /// Shift+Enter on an external keyboard sends; Enter alone is a new line.
  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.shiftLeft || key == LogicalKeyboardKey.shiftRight) {
      if (!e.synthesized) _shift = e is! KeyUpEvent;
      return KeyEventResult.ignored;
    }
    if (key != LogicalKeyboardKey.enter && key != LogicalKeyboardKey.numpadEnter) return KeyEventResult.ignored;
    if (!_shift || !HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    final w = widget;
    // Never ■ Stop, and nothing when there is nothing to send. Held down, it
    // sends once.
    final something = _controller.text.trim().isNotEmpty || w.attachments.isNotEmpty;
    if (e is KeyDownEvent && w.enabled && something && w.sendMode == ComposerSendMode.send) {
      w.onSend?.call(_controller.text);
    }
    return KeyEventResult.handled;
  }

  /// Where a touch outside the composer went down, while the field has focus.
  Offset? _downOutside;

  /// A tap outside puts the keyboard away; a drag (scrolling the chat while
  /// writing) keeps it.
  void _tapUpOutside(PointerUpEvent e) {
    final down = _downOutside;
    _downOutside = null;
    if (down != null && (e.position - down).distance <= kTouchSlop) FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  TextStyle get _inputStyle => ChatLook.of(TextStyle(
    fontFamily: PdFonts.sans,
    fontSize: PdFontSize.s15,
    color: PdColors.text,
    height: 18 / 15, // CSS line-height: normal → 18px line box in the reference
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  ));

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final voice = w.voice;
    final red = voice != null || w.bypass, accent = ChatLook.accentOf(context);
    final above = <Widget>[
      if (w.attachments.isNotEmpty) ...[
        Wrap(spacing: 6, runSpacing: 6, children: [for (final a in w.attachments) _AttachChip(a)]),
        const SizedBox(height: 8),
      ],
      if (voice != null) ...[
        VoiceRow(timer: voice.timer, wave: voice.wave, listeningLabel: voice.listeningLabel, newestFirst: voice.live, language: voice.language, onLanguage: voice.onLanguage),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: voice.transcript),
              TextSpan(
                text: voice.tentative,
                style: const TextStyle(color: PdColors.muted),
              ),
            ],
          ),
          style: _inputStyle,
        ),
      ] else
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: TextField(
            controller: _controller,
            focusNode: w.focusNode,
            enabled: w.enabled,
            style: _inputStyle,
            cursorColor: accent.main,
            cursorHeight: 18,
            minLines: 1,
            maxLines: 6,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            onChanged: w.onChanged,
            onTapOutside: (e) => _downOutside = e.position,
            onTapUpOutside: _tapUpOutside,
            decoration: InputDecoration.collapsed(
              hintText: w.placeholder,
              hintStyle: _inputStyle.copyWith(color: PdColors.faint),
            ),
          ),
        ),
    ];
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: above,
        ),
      ),
      const SizedBox(height: 8),
      _buttonRow(voice),
    ];

    Widget box = Container(
      margin: w.margin,
      // The buttons sit 10 from the left, right and bottom edge.
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
      decoration: BoxDecoration(
        border: Border.all(color: red ? PdColors.danger : accent.edge ?? PdColors.border),
        borderRadius: BorderRadius.circular(PdRadius.r22),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
    if (w.maxWidth != null) {
      box = Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: w.maxWidth!),
          child: SizedBox(width: double.infinity, child: box),
        ),
      );
    }
    // Its own buttons keep the keyboard (Send, the chips).
    return TextFieldTapRegion(child: box);
  }

  Widget _buttonRow(ComposerVoice? voice) {
    final w = widget;
    final recording = voice != null;
    Widget dim(Widget child) => recording || !w.enabled ? Opacity(opacity: .45, child: child) : child;
    // A composer that takes nothing (view-only, Playdown closed) dims its
    // controls too, not only Send.
    Widget off(Widget child) => w.enabled ? child : Opacity(opacity: .45, child: child);
    return Row(
      children: [
        recording
            ? ComposerIconButton(icon: PdIcons.close, onTap: w.onVoiceCancel, tooltip: 'Cancel')
            : off(
                ComposerIconButton(
                  icon: PdIcons.plus,
                  bright: true,
                  open: w.open == ComposerOpen.attach,
                  onTap: w.onAttach,
                  tooltip: 'Add',
                ),
              ),
        const SizedBox(width: 6),
        dim(
          Tooltip(
            message: 'Mode: ${w.modeLabel}',
            excludeFromSemantics: true,
            child: ComposerIconButton(
              key: const ValueKey('composer-mode'),
              icon: w.modeIcon ?? PdIcons.shield,
              danger: w.bypass,
              open: w.open == ComposerOpen.mode,
              onTap: recording ? null : w.onMode,
              tooltip: 'Mode: ${w.modeLabel}',
            ),
          ),
        ),
        const SizedBox(width: 6),
        // The model pill keeps its natural width and shrinks (ellipsis) only
        // when the row is too narrow; the free space pushes mic + send right.
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: dim(
              ComposerPill(
                label: w.modelLabel,
                open: w.open == ComposerOpen.model,
                onTap: recording ? null : w.onModel,
              ),
            ),
          ),
        ),
        // gap 6 + .sp + gap 6
        const SizedBox(width: 12),
        recording
            ? ComposerIconButton(icon: PdIcons.stop, recording: true, onTap: w.onVoiceStop, tooltip: 'Stop')
            : off(ComposerIconButton(icon: PdIcons.mic, onTap: w.onMic, tooltip: 'Voice')),
        const SizedBox(width: 6),
        switch (recording ? ComposerSendMode.send : w.sendMode) {
          ComposerSendMode.send => ComposerIconButton(
            icon: PdIcons.up,
            send: true,
            tooltip: 'Send',
            onTap: w.onSend == null ? null : () => w.onSend!(_controller.text),
          ),
          ComposerSendMode.disabled => const ComposerIconButton(icon: PdIcons.up, disabled: true, tooltip: 'Send'),
          ComposerSendMode.stop => ComposerIconButton(icon: PdIcons.stop, send: true, tooltip: 'Stop', onTap: w.onStop),
        },
      ],
    );
  }
}

/// `.composer .cb`: 36px circle, 18px icon. [send] = --primary, [recording]
/// = --danger with a white icon (`.cb.rec`), [open] = --sc / --on-pc.
class ComposerIconButton extends StatelessWidget {
  const ComposerIconButton({
    super.key,
    required this.icon,
    this.send = false,
    this.recording = false,
    this.open = false,
    this.disabled = false,
    this.danger = false,
    this.bright = false,
    this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final bool send;
  final bool recording;
  final bool open;

  /// Not available now: --highest with a --faint icon, no tap.
  final bool disabled;

  /// A --danger icon (Bypass permissions is on).
  final bool danger;

  /// The icon in the text colour (white in the dark themes), not --muted.
  final bool bright;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final accent = ChatLook.accentOf(context);
    final (bg, fg) = disabled
        ? (PdColors.highest, PdColors.faint)
        : send
        ? (accent.main, accent.onMain)
        : recording
        ? (PdColors.danger, PdColors.onBadge)
        : open
        ? (accent.soft, accent.onSoft)
        : (PdColors.highest, danger ? PdColors.danger : (bright ? PdColors.text : PdColors.muted));
    return Semantics(
      button: true,
      label: tooltip,
      enabled: disabled ? false : null,
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: disabled ? null : onTap,
          child: SizedBox.square(
            dimension: PdSize.composerButton,
            child: Icon(icon, size: 18, color: fg),
          ),
        ),
      ),
    );
  }
}

/// `.composer .model`: 36 high pill, padding 0 11, 13.5px 600. [open] = --sc
/// / --on-pc.
class ComposerPill extends StatelessWidget {
  const ComposerPill({super.key, required this.label, this.open = false, this.onTap});

  final String label;
  final bool open;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: open ? ChatLook.accentOf(context).soft : PdColors.highest,
    borderRadius: BorderRadius.circular(PdRadius.r18),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Container(
        height: PdSize.composerButton,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: PdFonts.sans,
                  fontSize: PdFontSize.s13_5,
                  fontWeight: FontWeight.w600,
                  color: open ? ChatLook.accentOf(context).onSoft : PdColors.text,
                  letterSpacing: 0,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// P4e recording row: "● 0:07" (13px 600 --danger) · waveform · "Listening…"
/// (12px --muted). Gap 10, 26px high.
class VoiceRow extends StatelessWidget {
  const VoiceRow({
    super.key,
    required this.timer,
    required this.wave,
    this.listeningLabel = 'Listening…',
    this.newestFirst = false,
    this.language,
    this.onLanguage,
  });

  final String timer;
  final List<double> wave;
  final String listeningLabel;

  /// Live recording: draw the newest bars that fit (the wave moves left).
  final bool newestFirst;

  /// Shown as a button in place of [listeningLabel].
  final String? language;
  final VoidCallback? onLanguage;

  @override
  Widget build(BuildContext context) {
    // A leading "●" is drawn as a 10px disc: the reference font (SF) has a
    // large ● glyph, Roboto's fallback is about half that size.
    final dot = timer.startsWith('●');
    final label = dot ? timer.substring(1).trimLeft() : timer;
    return SizedBox(
      height: language == null ? 26 : 36,
      child: Row(
        children: [
          if (dot) ...[
            Container(
              width: 10,
              height: 10,
              decoration: const BoxDecoration(color: PdColors.danger, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontFamily: PdFonts.sans,
              fontSize: PdFontSize.s13,
              fontWeight: FontWeight.w600,
              color: PdColors.danger,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: VoiceWave(heights: wave, newest: newestFirst),
          ),
          const SizedBox(width: 10),
          if (language != null)
            Semantics(
              button: true,
              label: 'Voice language: $language',
              excludeSemantics: true,
              onTap: onLanguage,
              child: Material(
                color: PdColors.highest,
                borderRadius: BorderRadius.circular(PdRadius.r18),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('voice-language'),
                  onTap: onLanguage,
                  child: Container(
                    height: 36,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(PdIcons.globe, size: 16, color: PdColors.muted),
                        const SizedBox(width: 6),
                        Text(
                          language!,
                          style: TextStyle(
                            fontFamily: PdFonts.sans,
                            fontSize: PdFontSize.s12_5,
                            fontWeight: FontWeight.w600,
                            color: PdColors.text,
                            letterSpacing: 0,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            Text(
              listeningLabel,
              style: TextStyle(
                fontFamily: PdFonts.sans,
                fontSize: PdFontSize.s12,
                color: PdColors.muted,
                letterSpacing: 0,
              ),
            ),
        ],
      ),
    );
  }
}

/// `.wave`: 3px bars, gap 3, radius 2, --danger, vertically centred in 26px.
/// Bars that do not fit are not drawn.
class VoiceWave extends StatelessWidget {
  const VoiceWave({super.key, required this.heights, this.color = PdColors.danger, this.newest = false});

  final List<double> heights;
  final Color color;

  /// Draw the last bars that fit instead of the first ones.
  final bool newest;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _WavePainter(heights, color, newest), size: const Size(double.infinity, 26));
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.heights, this.color, this.newest);

  final List<double> heights;
  final Color color;
  final bool newest;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const bar = 3.0, gap = 3.0;
    var heights = this.heights;
    if (newest) {
      final fit = ((size.width + gap) / (bar + gap)).floor();
      if (fit >= 0 && heights.length > fit) heights = heights.sublist(heights.length - fit);
    }
    for (var i = 0; i < heights.length; i++) {
      final x = i * (bar + gap);
      if (x + bar > size.width) break;
      final h = heights[i].clamp(0.0, size.height);
      final top = (size.height - h) / 2;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, top, bar, h), const Radius.circular(1.5)), paint);
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.heights != heights || old.color != color || old.newest != newest;
}

class _AttachChip extends StatelessWidget {
  const _AttachChip(this.a);

  final ComposerAttachment a;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: EdgeInsets.only(right: a.onRemove == null ? 10 : 0),
      decoration: BoxDecoration(color: PdColors.highest, borderRadius: BorderRadius.circular(PdRadius.r10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Semantics(
              button: a.onOpen != null,
              label: a.label,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: a.onOpen,
                child: SizedBox(
                  height: 40,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 8),
                      if (a.thumb != null)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: Image.memory(
                            a.thumb!,
                            width: 26,
                            height: 26,
                            fit: BoxFit.cover,
                            cacheWidth: 78,
                            gaplessPlayback: true,
                            errorBuilder: (_, _, _) => Icon(a.icon, size: 16, color: PdColors.muted),
                          ),
                        )
                      else
                        Icon(a.icon, size: 16, color: PdColors.muted),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          a.shortLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: PdFonts.sans,
                            fontSize: PdFontSize.s12_5,
                            color: PdColors.text,
                            letterSpacing: 0,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (a.onRemove != null)
            Semantics(
              button: true,
              label: 'Remove',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: a.onRemove,
                child: const SizedBox(
                  width: 44,
                  height: 40,
                  child: Icon(PdIcons.close, size: 18, color: PdColors.text),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

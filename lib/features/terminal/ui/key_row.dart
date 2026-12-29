// The extra keys row under a terminal (T4: `display:flex; gap:6px;
// padding:8px 10px` of `.btn.sm` keys). Ctrl / Alt are sticky: an armed one
// shows tonal until the next key uses it. The phone adds paste, links and
// A− / A+ after the keys (Tauri key bar).
//
// Owner: W3-C (terminal).

import 'package:material_ui/material_ui.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';

/// A button after the keys (paste, links, A−, A+).
class TerminalRowAction {
  const TerminalRowAction(this.label, {this.icon, this.onPressed, this.tooltip});

  final String label;

  /// Drawn instead of [label] when set.
  final IconData? icon;
  final VoidCallback? onPressed;
  final String? tooltip;
}

class TerminalKeyRow extends StatelessWidget {
  const TerminalKeyRow({
    super.key,
    required this.keys,
    required this.onKey,
    this.armed = const {},
    this.enabled = true,
    this.actions = const [],
    this.scroll = true,
  });

  /// Labels, in order (`esc`, `ctrl`, `↑`, `^C`, …).
  final List<String> keys;
  final ValueChanged<String> onKey;

  /// The modifier labels that are armed (`ctrl`, `alt`).
  final Set<String> armed;

  /// Off while the device may not type (view-only, offline): keys dimmed.
  final bool enabled;
  final List<TerminalRowAction> actions;

  /// Scrolls sideways when the keys do not fit (phone).
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      for (final k in keys)
        TerminalKeyButton(k, armed: armed.contains(k), compact: scroll, onPressed: enabled ? () => onKey(k) : null),
      for (final a in actions)
        TerminalKeyButton(a.label, icon: a.icon, tooltip: a.tooltip, compact: scroll, onPressed: a.onPressed),
    ];
    // Phone: tighter keys and gaps, so the default nine keys (through ^C)
    // fit a portrait screen; paste / Links / A− / A+ scroll in after them.
    final gap = scroll ? PdSpace.s4 : PdSpace.s6;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          children[i],
        ],
      ],
    );
    final pad = EdgeInsets.symmetric(horizontal: scroll ? PdSpace.s6 : PdSpace.s10, vertical: PdSpace.s8);
    final body = Opacity(opacity: enabled ? 1 : .5, child: row);
    if (!scroll) return Padding(padding: pad, child: Align(alignment: Alignment.centerLeft, child: body));
    return SingleChildScrollView(scrollDirection: Axis.horizontal, padding: pad, child: body);
  }
}

/// One key: `.btn.sm` (outlined pill, 32 px, primary text); armed = tonal.
/// Arrow keys are drawn as icons (Roboto has no glyph for them).
class TerminalKeyButton extends StatelessWidget {
  const TerminalKeyButton(
    this.label, {
    super.key,
    this.onPressed,
    this.armed = false,
    this.icon,
    this.tooltip,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool armed;
  final IconData? icon;
  final String? tooltip;

  /// Narrower side padding (phone key row).
  final bool compact;

  static const _arrows = {
    '↑': PdIcons.up,
    '↓': PdIcons.arrowDown,
    '←': Icons.arrow_back,
    '→': Icons.arrow_forward,
    '↵': Icons.keyboard_return,
  };

  @override
  Widget build(BuildContext context) {
    final glyph = icon ?? _arrows[label];
    final fg = armed ? PdColors.onPc : PdColors.primary;
    final Widget content = glyph == null
        ? Text(label, style: PdText.buttonSmall.copyWith(color: fg), maxLines: 1, softWrap: false)
        // The arrow glyph of the references is 10px wide at 13px.
        : SizedBox(width: 10, child: OverflowBox(maxWidth: 16, child: Icon(glyph, size: 14, color: fg)));
    final box = Container(
      height: PdSize.buttonSmall,
      padding: EdgeInsets.symmetric(horizontal: compact ? PdSpace.s8 : PdSpace.s12),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: armed ? PdColors.sc : null,
        borderRadius: BorderRadius.circular(PdSize.buttonSmall / 2),
        border: Border.all(color: armed ? const Color(0x00000000) : PdColors.outline),
      ),
      child: content,
    );
    return Semantics(
      button: true,
      label: tooltip ?? label,
      toggled: label == 'ctrl' || label == 'alt' ? armed : null,
      excludeSemantics: true,
      child: PdTap(onTap: onPressed, radius: PdSize.buttonSmall / 2, child: box),
    );
  }
}

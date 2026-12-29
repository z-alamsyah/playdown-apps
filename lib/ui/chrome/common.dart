// Small shared chrome pieces: tap wrapper, status dot, "UI" badge, avatar,
// the ✕ glyph, inline "parts" lines (icon + text + dot), meter colours.
//
// Mockup CSS: .d, .badge, .av, .av.term, .av .st, .where, .sep.
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/models.dart';

/// CSS `line-height: normal` of the reference monospace (SF Mono, 1.19).
/// Roboto Mono's own normal line height is 1.32, which would make every
/// mono line ~1.6px taller than the design; mono labels set this instead.
const double pdMonoLineHeight = 1.19;

/// Colour of a status dot (.d / .st / .sic i).
Color pdDotColor(Dot dot) => switch (dot) {
      Dot.ok => PdColors.dotOk,
      Dot.run => PdColors.dotRun,
      Dot.ask => PdColors.dotAsk,
      Dot.off => PdColors.dotOff,
    };

/// Dot for a session status (needs you = ask, working = run, finished = ok).
Dot pdDotForStatus(SessionStatus s) => switch (s) {
      SessionStatus.needsYou => Dot.ask,
      SessionStatus.working => Dot.run,
      SessionStatus.finished => Dot.ok,
      SessionStatus.idle => Dot.off,
    };

/// Meter colour band: green < 60, amber 60–85, red > 85 (P7b legend).
Color pdMeterColor(num percent) => switch (meterLevel(percent.round())) {
      MeterLevel.normal => PdColors.ok,
      MeterLevel.busy => PdColors.warn,
      MeterLevel.high => PdColors.danger,
    };

/// Tap target without layout side effects. Draws an ink ripple clipped to
/// [radius] when [onTap] is set; returns [child] untouched otherwise.
class PdTap extends StatelessWidget {
  const PdTap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius = 0,
    this.borderRadius,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    if (onTap == null && onLongPress == null) return child;
    final br = borderRadius ?? BorderRadius.circular(radius);
    return Material(
      type: MaterialType.transparency,
      // Keep the inherited text style; Material would reset it to bodyMedium.
      textStyle: DefaultTextStyle.of(context).style,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: br,
        customBorder: RoundedRectangleBorder(borderRadius: br),
        child: child,
      ),
    );
  }
}

/// `.d`: 8px status dot.
class PdDot extends StatelessWidget {
  const PdDot(this.dot, {super.key, this.size = PdSize.dot, this.color});

  final Dot dot;
  final double size;

  /// Overrides the colour picked from [dot].
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color ?? pdDotColor(dot), shape: BoxShape.circle),
      );
}

/// `.badge`: small blue label after a session title ("UI").
class PdBadge extends StatelessWidget {
  const PdBadge(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s5, vertical: PdSpace.s1),
        decoration: BoxDecoration(
          color: PdColors.badge,
          borderRadius: BorderRadius.circular(PdRadius.r5),
        ),
        child: Text(label, style: PdText.badge, maxLines: 1),
      );
}

/// The ✕ glyph used on chips, banners and tabs (Material `close`; the
/// reference fonts draw U+2715, which Roboto does not have).
class PdCloseGlyph extends StatelessWidget {
  const PdCloseGlyph({super.key, this.size = 14, this.color = PdColors.faint});

  /// Font size of the ✕ in the mockup. The Material glyph is drawn a bit
  /// larger so the cross itself has the same size.
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size * 0.85,
        height: size,
        child: OverflowBox(
          maxWidth: size * 1.3,
          maxHeight: size * 1.3,
          child: Icon(PdIcons.close, size: size * 1.15, color: color),
        ),
      );
}

/// Status of the small circle on an avatar (`.av .st`).
enum PdAvatarStatus { none, idle, run, ok, ask }

/// `.av`: 40px round avatar with a chat / terminal / computer / folder icon
/// and an optional status circle at the bottom right.
class PdAvatar extends StatelessWidget {
  const PdAvatar({
    super.key,
    required this.icon,
    this.terminal = false,
    this.status = PdAvatarStatus.none,
    this.size = PdSize.avatar,
    this.iconSize = PdSize.avatarIcon,
    this.background,
    this.foreground,
    this.ringColor = PdColors.elev,
  });

  /// Avatar for a session: chat icon on blue, or terminal icon on grey.
  factory PdAvatar.session({
    Key? key,
    required SessionKind kind,
    PdAvatarStatus status = PdAvatarStatus.none,
    double size = PdSize.avatar,
    double iconSize = PdSize.avatarIcon,
    Color ringColor = PdColors.elev,
  }) =>
      PdAvatar(
        key: key,
        icon: kind == SessionKind.agent ? PdIcons.chat : PdIcons.term,
        terminal: kind == SessionKind.terminal,
        status: status,
        size: size,
        iconSize: iconSize,
        ringColor: ringColor,
      );

  final IconData icon;

  /// `.av.term`: grey (--highest) background, muted icon.
  final bool terminal;
  final PdAvatarStatus status;
  final double size;
  final double iconSize;
  final Color? background;
  final Color? foreground;

  /// Border colour of the status circle: the surface behind the avatar
  /// (--elev on cards, --warn-c on "needs you" cards, --high on banners).
  final Color ringColor;

  static Color statusColor(PdAvatarStatus s) => switch (s) {
        PdAvatarStatus.run => PdColors.primary,
        PdAvatarStatus.ok => PdColors.ok,
        PdAvatarStatus.ask => PdColors.warn,
        _ => PdColors.faint,
      };

  @override
  Widget build(BuildContext context) {
    final bg = background ?? (terminal ? PdColors.highest : PdColors.pc);
    final fg = foreground ?? (terminal ? PdColors.muted : PdColors.onPc);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            child: Icon(icon, size: iconSize, color: fg),
          ),
          if (status != PdAvatarStatus.none)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: PdSize.avatarStatus,
                height: PdSize.avatarStatus,
                decoration: BoxDecoration(
                  color: statusColor(status),
                  shape: BoxShape.circle,
                  border: Border.all(color: ringColor, width: 2.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A one-line row of inline parts with a fixed gap, like the mockup's flex
/// lines `.where`, `.appbar .tt div:last-child`, `.crumbs`.
///
/// Each part may be a [String] (text in [style]), an [IconData] (icon of
/// [iconSize] in the text colour), a [Dot] (8px status dot) or any [Widget].
class PdInlineParts extends StatelessWidget {
  const PdInlineParts(
    this.parts, {
    super.key,
    required this.style,
    this.iconSize = 13,
    this.gap = PdSpace.s5,
    this.iconColor,
  });

  final List<Object> parts;
  final TextStyle style;
  final double iconSize;
  final double gap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) children.add(SizedBox(width: gap));
      final p = parts[i];
      final last = i == parts.length - 1;
      if (p is String) {
        final t = Text(p, style: style, maxLines: 1, overflow: TextOverflow.clip, softWrap: false);
        children.add(last ? Flexible(child: t) : t);
      } else if (p is IconData) {
        children.add(Icon(p, size: iconSize, color: iconColor ?? style.color));
      } else if (p is Dot) {
        children.add(PdDot(p));
      } else if (p is Widget) {
        children.add(p);
      }
    }
    return Row(mainAxisSize: MainAxisSize.min, children: children);
  }
}

/// `.where`: "computer · folder" line under a card title. With
/// [faintSeparators] every " · " is drawn as a separate faint `.sep` item
/// (P1 cards); without, the text is one run (T1 cards, banners).
class PdWhere extends StatelessWidget {
  const PdWhere(
    this.text, {
    super.key,
    this.icon = PdIcons.pc,
    this.dot,
    this.faintSeparators = false,
    this.style,
    this.mono = false,
  });

  final String text;
  final IconData? icon;

  /// Status dot instead of an icon (P6 computer cards).
  final Dot? dot;
  final bool faintSeparators;
  final TextStyle? style;

  /// Path lines on folder cards use the mono font.
  final bool mono;

  @override
  Widget build(BuildContext context) {
    var s = style ?? PdText.where;
    if (mono) {
      s = s.copyWith(
          fontFamily: PdFonts.mono, fontFamilyFallback: PdFonts.monoFallback, height: pdMonoLineHeight);
    }
    final parts = <Object>[
      ?dot,
      if (dot == null && icon != null) icon!,
    ];
    if (faintSeparators) {
      final bits = text.split(' · ');
      for (var i = 0; i < bits.length; i++) {
        if (i > 0) parts.add(Text('·', style: s.copyWith(color: PdColors.faint)));
        parts.add(bits[i]);
      }
    } else {
      parts.add(text);
    }
    return PdInlineParts(parts, style: s, iconSize: 13, gap: PdSpace.s5);
  }
}

// Cards: the generic `.card` surface and the session card used on P1
// (with Allow / Deny on "needs you") and T1 (tablet: no buttons).
//
// Mockup CSS: .card, .card.ask, .card.cur, .av, .t, .badge, .where, .pv,
// .pv code, .pv.m, .acts, .time, .prog.
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/models.dart';
import 'buttons.dart';
import 'common.dart';
import 'meters.dart';

/// `.card`: --elev surface, radius 16, padding `12px 14px`, 8px below.
/// [ask] = `.card.ask` (--warn-c), [current] = `.card.cur` (2px --primary
/// inner outline, T5).
class PdCard extends StatelessWidget {
  const PdCard({
    super.key,
    required this.child,
    this.ask = false,
    this.current = false,
    this.padding = const EdgeInsets.symmetric(horizontal: PdSpace.s14, vertical: PdSpace.s12),
    this.margin = const EdgeInsets.only(bottom: PdSpace.s8),
    this.onTap,
    this.onLongPress,
    this.color,
    this.opacity = 1,
  });

  final Widget child;
  final bool ask;
  final bool current;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;

  /// Offline / recent cards are drawn at .75 / .8 opacity.
  final double opacity;

  @override
  Widget build(BuildContext context) {
    Widget card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? (ask ? PdColors.warnC : PdColors.elev),
        borderRadius: BorderRadius.circular(PdRadius.r16),
      ),
      foregroundDecoration: current
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(PdRadius.r16),
              border: Border.all(color: PdColors.primary, width: 2),
            )
          : null,
      child: child,
    );
    if (onTap != null || onLongPress != null) {
      card = PdTap(onTap: onTap, onLongPress: onLongPress, radius: PdRadius.r16, child: card);
    }
    if (opacity < 1) card = Opacity(opacity: opacity, child: card);
    return Padding(padding: margin, child: card);
  }
}

/// `.pv`: preview text where `backtick` runs become inline code chips
/// (mono 12.5, rgba(255,255,255,.07), padding 1px 5px, radius 4).
class PdPreviewText extends StatelessWidget {
  const PdPreviewText(this.text, {super.key, this.muted = false, this.style, this.maxLines});

  final String text;

  /// `.pv.m`: --muted text.
  final bool muted;
  final TextStyle? style;
  final int? maxLines;

  static List<InlineSpan> spans(String text, TextStyle base) {
    final out = <InlineSpan>[];
    final parts = text.split('`');
    for (var i = 0; i < parts.length; i++) {
      final p = parts[i];
      if (p.isEmpty) continue;
      if (i.isOdd) {
        out.add(WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: PdSpace.s5, vertical: PdSpace.s1),
            decoration: BoxDecoration(
              color: PdColors.inlineCodeBg,
              borderRadius: BorderRadius.circular(PdRadius.r4),
            ),
            child: Text(p, style: PdText.inlineCode.copyWith(color: base.color)),
          ),
        ));
      } else {
        out.add(TextSpan(text: p));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    var base = style ?? PdText.preview;
    if (muted) base = base.copyWith(color: PdColors.muted);
    return Text.rich(
      TextSpan(style: base, children: spans(text, base)),
      style: base,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}

/// `.t`: card title with an optional badge, one line with ellipsis.
class PdCardTitle extends StatelessWidget {
  const PdCardTitle(this.title, {super.key, this.badge, this.style});

  final String title;
  final String? badge;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Flexible(
            child: Text(title,
                style: style ?? PdText.cardTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false),
          ),
          if (badge != null) ...[const SizedBox(width: PdSpace.s6), PdBadge(badge!)],
        ],
      );
}

/// Session card (P1, T1).
///
/// Status picks the avatar dot and the surface: [SessionStatus.needsYou]
/// draws the yellow `.card.ask`. Pass [allowLabel] / [denyLabel] to show the
/// two full-width buttons (phone "needs you"); the tablet card has none.
class PdSessionCard extends StatelessWidget {
  const PdSessionCard({
    super.key,
    required this.title,
    required this.kind,
    required this.status,
    required this.where,
    this.badge,
    this.faintSeparators = true,
    this.preview,
    this.previewMuted = false,
    this.progress,
    this.time,
    this.allowLabel,
    this.denyLabel,
    this.onAllow,
    this.onDeny,
    this.onTap,
    this.current = false,
    this.margin = const EdgeInsets.only(bottom: PdSpace.s8),
  });

  final String title;
  final SessionKind kind;
  final SessionStatus status;

  /// "MacBook Kerja · web-app".
  final String where;
  final String? badge;

  /// Draw " · " as faint separators (phone P1); T1 uses one muted run.
  final bool faintSeparators;

  /// May contain `inline code`.
  final String? preview;
  final bool previewMuted;

  /// 0..1 progress bar (`.prog`).
  final double? progress;

  /// Right-aligned time ("now", "2m").
  final String? time;
  final String? allowLabel;
  final String? denyLabel;
  final VoidCallback? onAllow;
  final VoidCallback? onDeny;
  final VoidCallback? onTap;
  final bool current;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final ask = status == SessionStatus.needsYou;
    final avatarStatus = switch (status) {
      SessionStatus.needsYou => PdAvatarStatus.ask,
      SessionStatus.working => PdAvatarStatus.run,
      SessionStatus.finished => PdAvatarStatus.ok,
      SessionStatus.idle => PdAvatarStatus.idle,
    };
    return PdCard(
      ask: ask,
      current: current,
      margin: margin,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PdAvatar.session(
            kind: kind,
            status: avatarStatus,
            ringColor: ask ? PdColors.warnC : PdColors.elev,
          ),
          const SizedBox(width: PdSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PdCardTitle(title, badge: badge),
                const SizedBox(height: PdSpace.s2),
                PdWhere(where, icon: PdIcons.pc, faintSeparators: faintSeparators),
                if (preview != null) ...[
                  const SizedBox(height: PdSpace.s6),
                  PdPreviewText(preview!, muted: previewMuted),
                ],
                if (allowLabel != null || denyLabel != null) ...[
                  const SizedBox(height: PdSpace.s10),
                  Row(
                    children: [
                      if (allowLabel != null)
                        Expanded(child: PdButton.fill(allowLabel!, onPressed: onAllow, expand: true)),
                      if (allowLabel != null && denyLabel != null) const SizedBox(width: PdSpace.s8),
                      if (denyLabel != null)
                        Expanded(child: PdButton(denyLabel!, onPressed: onDeny, expand: true)),
                    ],
                  ),
                ],
                if (progress != null) ...[
                  const SizedBox(height: PdSpace.s8),
                  PdProgressBar(progress!),
                ],
              ],
            ),
          ),
          if (time != null) ...[
            const SizedBox(width: PdSpace.s12),
            Padding(
              padding: const EdgeInsets.only(top: PdSpace.s2),
              child: Text(time!, style: PdText.time),
            ),
          ],
        ],
      ),
    );
  }
}

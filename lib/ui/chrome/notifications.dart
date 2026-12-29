// In-app notifications: the banner (phone: top of screen, no buttons, ✕;
// tablet: top-right toast with a green timer line for "finished"), the
// "+1 more" pill and the tablet toast stack.
//
// Mockup CSS: .toast, .toast .timer, .toast-more (P1b, T3e).
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/models.dart';
import 'common.dart';
import 'session_card.dart';

/// `.toast`: banner with a 36px session avatar, title, "computer · folder",
/// optional preview (with `inline code`), ✕, and an optional timer line.
class PdBanner extends StatelessWidget {
  const PdBanner({
    super.key,
    required this.title,
    required this.where,
    required this.kind,
    required this.status,
    this.preview,
    this.timerProgress,
    this.wrapTitle = false,
    this.closeSize = PdFontSize.s15,
    this.onTap,
    this.onClose,
    this.width,
  });

  /// Build from an [InAppNotification] model.
  factory PdBanner.fromNotification(
    InAppNotification n, {
    Key? key,
    bool wrapTitle = false,
    double closeSize = PdFontSize.s15,
    VoidCallback? onTap,
    VoidCallback? onClose,
    double? width,
  }) =>
      PdBanner(
        key: key,
        title: n.title,
        where: n.where,
        kind: n.kind,
        status: n.status,
        preview: n.preview,
        timerProgress: n.timerProgress,
        wrapTitle: wrapTitle,
        closeSize: closeSize,
        onTap: onTap,
        onClose: onClose,
        width: width,
      );

  final String title;
  final String where;
  final SessionKind kind;
  final SessionStatus status;
  final String? preview;

  /// 0..1 remaining time (green line at the bottom, "finished" banners).
  final double? timerProgress;

  /// Phone banner lets the title wrap (`white-space: normal`); the tablet
  /// toast keeps one line with ellipsis.
  final bool wrapTitle;

  /// Font size of the ✕ (phone 15, tablet 16).
  final double closeSize;
  final VoidCallback? onTap;
  final VoidCallback? onClose;

  /// Tablet toasts are 360 wide.
  final double? width;

  @override
  Widget build(BuildContext context) {
    final avatarStatus = switch (status) {
      SessionStatus.needsYou => PdAvatarStatus.ask,
      SessionStatus.finished => PdAvatarStatus.ok,
      SessionStatus.working => PdAvatarStatus.run,
      SessionStatus.idle => PdAvatarStatus.idle,
    };
    final hasTimer = timerProgress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: width,
        decoration: BoxDecoration(
          color: PdColors.high,
          border: Border.all(color: PdColors.border),
          borderRadius: BorderRadius.circular(PdRadius.r18),
          boxShadow: const [BoxShadow(color: PdColors.shadow60, blurRadius: PdShadowBlur.css32, offset: Offset(0, 12))],
        ),
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                  PdSpace.s14, PdSpace.s12, PdSpace.s14, hasTimer ? 16 : PdSpace.s12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PdAvatar.session(
                    kind: kind,
                    status: avatarStatus,
                    size: 36,
                    iconSize: 18,
                    ringColor: PdColors.high,
                  ),
                  const SizedBox(width: PdSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: PdText.cardTitle.copyWith(fontSize: PdFontSize.s14_5),
                            maxLines: wrapTitle ? null : 1,
                            softWrap: wrapTitle,
                            overflow: wrapTitle ? null : TextOverflow.ellipsis),
                        const SizedBox(height: PdSpace.s2),
                        PdWhere(where,
                            icon: PdIcons.pc, style: PdText.where.copyWith(fontSize: PdFontSize.s12)),
                        if (preview != null) ...[
                          const SizedBox(height: PdSpace.s4),
                          PdPreviewText(preview!,
                              style: PdText.preview.copyWith(fontSize: PdFontSize.s13)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: PdSpace.s12),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onClose,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s4, vertical: PdSpace.s2),
                      child: PdCloseGlyph(size: closeSize, color: PdColors.faint),
                    ),
                  ),
                ],
              ),
            ),
            if (hasTimer)
              Positioned(
                left: PdSpace.s14,
                right: PdSpace.s14,
                bottom: PdSpace.s5,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(PdRadius.r2),
                  child: Container(
                    height: 3,
                    color: PdColors.highest,
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: timerProgress!.clamp(0.0, 1.0),
                      heightFactor: 1,
                      child: const ColoredBox(color: PdColors.ok),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// `.toast-more`: 30px pill under the phone banner ("+1 more · Release notes
/// finished").
class PdMorePill extends StatelessWidget {
  const PdMorePill(this.label, {super.key, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s14),
        decoration: BoxDecoration(
          color: PdColors.high,
          border: Border.all(color: PdColors.border),
          borderRadius: BorderRadius.circular(15),
          boxShadow: const [BoxShadow(color: PdColors.shadow50, blurRadius: PdShadowBlur.css16, offset: Offset(0, 6))],
        ),
        child: Center(
          widthFactor: 1,
          child: Text(label, style: PdText.where, maxLines: 1, softWrap: false),
        ),
      ),
    );
  }
}

/// Tablet toast stack: newest first, right-aligned, [gap] apart, each
/// [width] wide (T3e: 360, right 12, top 38 from the screen top). Shows at
/// most [max] banners.
class PdToastStack extends StatelessWidget {
  const PdToastStack({
    super.key,
    required this.children,
    this.gap = PdSpace.s6,
    this.max = 3,
  });

  final List<Widget> children;
  final double gap;
  final int max;

  @override
  Widget build(BuildContext context) {
    final shown = children.take(max).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0) SizedBox(height: gap),
          shown[i],
        ],
      ],
    );
  }
}

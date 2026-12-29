// Local tablet toast for T3e. Same look as the chrome PdBanner, but with the
// mockup's line boxes: `.t` 14.5px / normal, `.where` 12px / normal with a
// 2px gap, `.pv` 13px / 1.4 with a 4px gap. PdBanner's lines come out 5px
// taller in total (see the report for the shared change request).
// Owner: tablet_b screen builder.

import 'package:material_ui/material_ui.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/models.dart';
import '../../../ui/chrome/chrome.dart';
import 'glyphs.dart' show cssBlur;

/// CSS `line-height: normal` of system-ui (San Francisco) in the references.
const double _normal = 1.19;

class WsToast extends StatelessWidget {
  const WsToast({
    super.key,
    required this.notification,
    this.timerProgress,
    this.onTap,
    this.onClose,
  });

  final InAppNotification notification;
  final double? timerProgress;
  final VoidCallback? onTap;
  final VoidCallback? onClose;

  static Widget _line(double height, Widget child) =>
      SizedBox(height: height, child: Align(alignment: Alignment.centerLeft, child: child));

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final status = switch (n.status) {
      SessionStatus.needsYou => PdAvatarStatus.ask,
      SessionStatus.finished => PdAvatarStatus.ok,
      SessionStatus.working => PdAvatarStatus.run,
      SessionStatus.idle => PdAvatarStatus.idle,
    };
    final hasTimer = timerProgress != null;
    final title = PdText.cardTitle.copyWith(fontSize: PdFontSize.s14_5, fontWeight: FontWeight.w600, height: 1);
    final where = PdText.where.copyWith(fontSize: PdFontSize.s12, height: 1);
    final preview = PdText.body.copyWith(fontSize: PdFontSize.s13, height: 1);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: PdSize.toastWidth,
        decoration: BoxDecoration(
          color: PdColors.high,
          border: Border.all(color: PdColors.border),
          borderRadius: BorderRadius.circular(PdRadius.r18),
          // `0 12px 32px`: CSS blur 32 = Flutter blurRadius 26.9 (see cssBlur).
          boxShadow: [BoxShadow(color: PdColors.shadow60, blurRadius: cssBlur(32), offset: const Offset(0, 12))],
        ),
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(14, 12, 14, hasTimer ? 16 : 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PdAvatar.session(
                    kind: n.kind,
                    status: status,
                    size: 36,
                    // `svg 18px`: the sprite glyphs leave more margin in the
                    // 24 box than Material chat / terminal, so these sizes
                    // give the same drawn size (13-16px) as the references.
                    iconSize: n.kind == SessionKind.terminal ? 15 : 17,
                    ringColor: PdColors.high,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _line(14.5 * _normal,
                            Text(n.title, style: title, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)),
                        const SizedBox(height: 2),
                        _line(
                          12 * _normal,
                          Row(children: [
                            const Icon(PdIcons.pc, size: 13, color: PdColors.muted),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(n.where,
                                  style: where, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis),
                            ),
                          ]),
                        ),
                        if (n.preview != null) ...[
                          const SizedBox(height: 4),
                          _line(13 * 1.4, Text(n.preview!, style: preview, maxLines: 1, overflow: TextOverflow.ellipsis)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onClose,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8, top: 2, bottom: 2),
                      child: const PdCloseGlyph(size: 16, color: PdColors.faint),
                    ),
                  ),
                ],
              ),
            ),
            if (hasTimer)
              Positioned(
                left: 14,
                right: 14,
                bottom: 5,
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

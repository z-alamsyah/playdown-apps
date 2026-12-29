// Phone app bar (.appbar, .appbar.back, .appbar h2, .appbar .tt, .ib).
//
//   PdAppBar(title: 'Sessions', actions: [PdIconButton(PdIcons.gear)])        // P1, P6
//   PdAppBar(onBack: .., title: 'Settings')                                    // P9
//   PdAppBar(onBack: .., title: 'Wave 2 build', badge: 'UI',
//            chevron: PdTitleChevron.closed,
//            subtitle: [PdIcons.pc, 'MacBook Kerja · web-app'],
//            actions: [...])                                                   // P4, P5
//
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import 'buttons.dart';
import 'common.dart';

/// The ⌄ after a session title: hidden, closed (muted) or open (rotated,
/// --primary, P4a).
enum PdTitleChevron { none, closed, open }

class PdAppBar extends StatelessWidget {
  const PdAppBar({
    super.key,
    required this.title,
    this.onBack,
    this.subtitle,
    this.badge,
    this.chevron = PdTitleChevron.none,
    this.onTitleTap,
    this.actions = const [],
    this.large,
  });

  final String title;

  /// Shows the back arrow (`.appbar.back`, left padding 4).
  final VoidCallback? onBack;

  /// Second line: parts for [PdInlineParts] (String, IconData 13px, Dot).
  final List<Object>? subtitle;

  /// Blue label after the title ("UI").
  final String? badge;
  final PdTitleChevron chevron;
  final VoidCallback? onTitleTap;

  /// Trailing `.ib` buttons.
  final List<Widget> actions;

  /// 22px one-line title (`h2`). Defaults to true when there is no
  /// [subtitle]; the two-line title (`.tt`) uses 18px.
  final bool? large;

  @override
  Widget build(BuildContext context) {
    final isLarge = large ?? subtitle == null;
    final Widget titleWidget;
    if (isLarge) {
      titleWidget = Text(title,
          style: PdText.appBarTitle, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false);
    } else {
      titleWidget = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(title,
                    style: PdText.appBarTitleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false),
              ),
              if (badge != null) ...[const SizedBox(width: PdSpace.s6), PdBadge(badge!)],
              if (chevron != PdTitleChevron.none) ...[
                const SizedBox(width: PdSpace.s6),
                RotatedBox(
                  quarterTurns: chevron == PdTitleChevron.open ? 2 : 0,
                  child: Icon(PdIcons.down,
                      size: 18,
                      color: chevron == PdTitleChevron.open ? PdColors.primary : PdColors.muted),
                ),
              ],
            ],
          ),
          if (subtitle != null)
            PdInlineParts(subtitle!, style: PdText.appBarSubtitle, iconSize: 13, gap: PdSpace.s5),
        ],
      );
    }
    final children = <Widget>[
      if (onBack != null) PdIconButton(PdIcons.back, onPressed: onBack, tooltip: 'Back'),
      Expanded(
        child: onTitleTap == null
            ? titleWidget
            : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTitleTap, child: titleWidget),
      ),
      ...actions,
    ];
    return Container(
      height: PdSize.appBar,
      padding: EdgeInsets.only(left: onBack != null ? PdSpace.s4 : PdSpace.s16, right: PdSpace.s8),
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: PdSpace.s2),
            children[i],
          ],
        ],
      ),
    );
  }
}

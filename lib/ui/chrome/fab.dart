// Floating action buttons and the bottom navigation bar.
//
// Mockup CSS: .fab, .fab.x, .fabmenu, .fabmenu .mi, .nav, .nav a, .pill, .bdg.
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';


const _fabShadow = [BoxShadow(color: PdColors.shadow45, blurRadius: PdShadowBlur.css18, offset: Offset(0, 6))];

/// `.fab`: extended FAB ("New session", "Add computer"). 56px, radius 16,
/// --pc background, 24px icon, 15px medium label.
class PdFab extends StatelessWidget {
  const PdFab({super.key, required this.label, this.icon = PdIcons.plus, this.onPressed});

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(PdRadius.r16),
        boxShadow: _fabShadow,
      ),
      child: Material(
        color: PdColors.pc,
        borderRadius: BorderRadius.circular(PdRadius.r16),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(PdRadius.r16),
          child: Container(
            height: PdSize.fab,
            padding: const EdgeInsets.only(left: PdSpace.s16, right: PdSpace.s20),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 24, color: PdColors.onPc),
                const SizedBox(width: PdSpace.s10),
                Text(label, style: PdText.fab),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `.fab.x`: square 56px FAB on --primary (P7c, the ✕ that closes the FAB
/// menu). [icon] defaults to close.
class PdFabIcon extends StatelessWidget {
  const PdFabIcon({
    super.key,
    this.icon = PdIcons.close,
    this.onPressed,
    this.background = PdColors.primary,
    this.foreground = PdColors.onPrimary,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(PdRadius.r16),
        boxShadow: _fabShadow,
      ),
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(PdRadius.r16),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(PdRadius.r16),
          child: SizedBox(
            width: PdSize.fab,
            height: PdSize.fab,
            child: Icon(icon, size: 24, color: foreground),
          ),
        ),
      ),
    );
  }
}

/// One `.fabmenu .mi` entry.
class PdFabMenuItem {
  const PdFabMenuItem({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
}

/// `.fabmenu`: right-aligned column of 48px pills (gap 10) above the FAB.
/// Place it with `Positioned(right: 16, bottom: 96)` (bottom measured from
/// the screen edge in the mockup, gesture bar included).
class PdFabMenu extends StatelessWidget {
  const PdFabMenu({super.key, required this.items});

  final List<PdFabMenuItem> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: PdSpace.s10),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(PdRadius.r16),
              boxShadow: _fabShadow,
            ),
            child: Material(
              color: PdColors.high,
              borderRadius: BorderRadius.circular(PdRadius.r16),
              child: InkWell(
                onTap: items[i].onTap,
                borderRadius: BorderRadius.circular(PdRadius.r16),
                child: Container(
                  height: PdSize.fabMenuItem,
                  padding: const EdgeInsets.only(left: PdSpace.s14, right: PdSpace.s18),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(items[i].icon, size: 20, color: PdColors.onPc),
                      const SizedBox(width: PdSpace.s10),
                      Text(items[i].label, style: PdText.menuItem),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// One bottom-nav destination.
class PdNavDestination {
  const PdNavDestination({required this.icon, required this.label, this.badge});

  final IconData icon;
  final String label;

  /// Red count on the pill (`.bdg`); null hides it.
  final int? badge;
}

/// `.nav`: 80px bottom navigation on --low with 96px items, a 64x32 pill
/// (tonal when selected) and a red count badge.
class PdBottomNav extends StatelessWidget {
  const PdBottomNav({
    super.key,
    required this.destinations,
    required this.selected,
    this.onSelect,
  });

  final List<PdNavDestination> destinations;
  final int selected;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: PdSize.navBar,
      color: PdColors.low,
      padding: const EdgeInsets.only(bottom: PdSpace.s4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (var i = 0; i < destinations.length; i++)
            _NavItem(
              d: destinations[i],
              on: i == selected,
              onTap: onSelect == null ? null : () => onSelect!(i),
            ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.d, required this.on, this.onTap});

  final PdNavDestination d;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: PdSize.navItemWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: PdSize.navPillWidth,
                  height: PdSize.navPillHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: on ? PdColors.sc : null,
                    borderRadius: BorderRadius.circular(PdSize.navPillHeight / 2),
                  ),
                  child: Icon(d.icon, size: 22, color: on ? PdColors.onPc : PdColors.muted),
                ),
                if (d.badge != null)
                  Positioned(top: 1, right: 12, child: PdCountBadge(d.badge!)),
              ],
            ),
            const SizedBox(height: PdSpace.s4),
            Text(d.label,
                style: PdText.navLabel.copyWith(color: on ? PdColors.text : PdColors.muted)),
          ],
        ),
      ),
    );
  }
}

/// Red 16px count badge (`.bdg`, `.rail .ri .rb`).
class PdCountBadge extends StatelessWidget {
  const PdCountBadge(this.count, {super.key, this.fontSize = PdFontSize.s10_5});

  final int count;

  /// `.bdg` 10.5px, `.rail .rb` 10px.
  final double fontSize;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: PdSize.navBadge),
        height: PdSize.navBadge,
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s4),
        decoration: BoxDecoration(
          color: PdColors.danger,
          borderRadius: BorderRadius.circular(PdSize.navBadge / 2),
        ),
        child: Center(
          widthFactor: 1,
          child: Text('$count', style: PdText.navBadge.copyWith(fontSize: fontSize, height: 1)),
        ),
      );
}

// Bottom sheets: scrim, sheet surface with drag handle + title + subtitle,
// full-width buttons, the attachment tiles (P4b), plus a helper that opens
// a sheet as a modal route.
//
// Mockup CSS: .scrim, .sheet, .handle, .sheet h3, .sheet h3 .r, .sub, .full,
// .full.two, .tiles, .tile.
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import 'buttons.dart';

/// `.scrim`: rgba(0,0,0,.55) over the screen (P7c uses .35:
/// [PdColors.scrimLight]).
class PdScrim extends StatelessWidget {
  const PdScrim({super.key, this.color = PdColors.scrim, this.onTap});

  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ColoredBox(color: color, child: const SizedBox.expand()),
      );
}

/// `.handle`: 32x4 drag handle, margin `4px auto 14px`.
class PdSheetHandle extends StatelessWidget {
  const PdSheetHandle({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: PdSize.sheetHandleWidth,
          height: PdSize.sheetHandleHeight,
          margin: const EdgeInsets.only(top: PdSpace.s4, bottom: PdSpace.s14),
          decoration: BoxDecoration(
            color: PdColors.outline,
            borderRadius: BorderRadius.circular(PdRadius.r2),
          ),
        ),
      );
}

/// `.sheet`: --elev, top radius 28, padding `10px 0 26px`, with the handle,
/// a 22px title (optional --primary [action] on the right, "Reset"), an
/// optional muted [subtitle] and the [children] below. Children that do not
/// fit scroll under the title, a last [PdFullButtons] stays in place; a sheet
/// that places its own list brings a [Flexible] child and is left alone.
///
/// To show it as a route use [showPdSheet]. In a static picture (golden),
/// put it in a `Stack` over [PdScrim] with `Positioned(left:0,right:0,bottom:0)`.
class PdSheet extends StatelessWidget {
  const PdSheet({
    super.key,
    this.title,
    this.action,
    this.onAction,
    this.subtitle,
    this.children = const [],
    this.height,
    this.titleStyle,
    this.bottomPadding,
    this.notice,
  });

  final String? title;
  final String? action;
  final VoidCallback? onAction;
  final String? subtitle;
  final List<Widget> children;

  /// Fixed height (P8 Outline sheet: 440).
  final double? height;

  /// P8 uses an 18px title.
  final TextStyle? titleStyle;

  /// Under the last row; null = [pdSheetBottom].
  final double? bottomPadding;

  /// Above the pinned buttons and outside the scrolling rows, so it is always
  /// in view (why a start failed).
  final Widget? notice;

  List<Widget> _body() {
    if (children.isEmpty || children.any((c) => c is Flexible)) return [...children, ?notice];
    final pinned = children.length > 1 && children.last is PdFullButtons ? children.last : null;
    return [
      Flexible(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: pinned == null ? children : children.sublist(0, children.length - 1),
          ),
        ),
      ),
      ?notice,
      ?pinned,
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      padding: EdgeInsets.only(top: PdSpace.s10, bottom: bottomPadding ?? pdSheetBottom(context)),
      decoration: const BoxDecoration(
        color: PdColors.elev,
        borderRadius: BorderRadius.vertical(top: Radius.circular(PdRadius.r28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PdSheetHandle(),
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(PdSpace.s24, 0, PdSpace.s24, PdSpace.s4),
              child: Row(
                children: [
                  Expanded(child: Text(title!, style: titleStyle ?? PdText.sheetTitle)),
                  if (action != null)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onAction,
                      child: Text(action!, style: PdText.sheetAction),
                    ),
                ],
              ),
            ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(PdSpace.s24, 0, PdSpace.s24, PdSpace.s10),
              child: Text(subtitle!, style: PdText.sheetSub),
            ),
          ..._body(),
        ],
      ),
    );
  }
}

/// The space under a sheet's last row: the mockup's 26 has the gesture bar in
/// it; the three system buttons are taller, so the rows end clear above them.
double pdSheetBottom(BuildContext context) {
  final system = MediaQuery.paddingOf(context).bottom;
  return system <= PdSize.gestureBar ? PdSpace.s26 : system + PdSpace.s20;
}

/// The most of the screen a sheet takes (above the keyboard).
const pdSheetMaxHeight = .8;

/// Opens [builder] (usually a [PdSheet]) as a modal bottom sheet with the
/// mockup scrim. The sheet draws its own surface and radius. It is at most
/// [pdSheetMaxHeight] of the screen, on phone and tablet.
Future<T?> showPdSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0x00000000),
    barrierColor: PdColors.scrim,
    elevation: 0,
    useSafeArea: false,
    builder: (context) {
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      final room = MediaQuery.sizeOf(context).height - keyboard;
      return ConstrainedBox(
        // The sheets lift themselves above the keyboard, inside this height.
        constraints: BoxConstraints(maxHeight: room * pdSheetMaxHeight + keyboard),
        child: builder(context),
      );
    },
  );
}

/// `.full`: full-width 48px buttons with padding `18px 24px 0`, stacked
/// with 8px gap, or side by side when [row] (`.full.two`).
class PdFullButtons extends StatelessWidget {
  const PdFullButtons({
    super.key,
    required this.children,
    this.row = false,
    this.padding = const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s18, PdSpace.s24, 0),
  });

  /// One full-width fill button ("Show 3 sessions", "Start agent").
  PdFullButtons.primary(
    String label, {
    Key? key,
    VoidCallback? onPressed,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s18, PdSpace.s24, 0),
  }) : this(
          key: key,
          padding: padding,
          children: [
            PdButton.fill(label, onPressed: onPressed, size: PdButtonSize.large, expand: true),
          ],
        );

  /// Usually [PdButton]s with `size: PdButtonSize.large, expand: true`.
  final List<Widget> children;
  final bool row;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    if (row) {
      return Padding(
        padding: padding,
        child: Row(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(width: PdSpace.s8),
              Expanded(child: children[i]),
            ],
          ],
        ),
      );
    }
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: PdSpace.s8),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// One `.tile`.
class PdTileItem {
  const PdTileItem({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
}

/// `.tiles`: grid of 60px rounded icon tiles with a label under each
/// (P4b "Photos / Camera / File").
class PdTiles extends StatelessWidget {
  const PdTiles({
    super.key,
    required this.items,
    this.columns = 4,
    this.padding = const EdgeInsets.fromLTRB(PdSpace.s20, PdSpace.s4, PdSpace.s20, PdSpace.s6),
  });

  final List<PdTileItem> items;
  final int columns;

  /// Default `padding: 4px 20px 6px`. P4b adds `margin: 14px 0 6px`.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var r = 0; r < items.length; r += columns) {
      final cells = <Widget>[];
      for (var c = 0; c < columns; c++) {
        if (c > 0) cells.add(const SizedBox(width: PdSpace.s8));
        final i = r + c;
        cells.add(Expanded(child: i < items.length ? _Tile(items[i]) : const SizedBox()));
      }
      if (rows.isNotEmpty) rows.add(const SizedBox(height: PdSpace.s8));
      rows.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: cells));
    }
    return Padding(padding: padding, child: Column(mainAxisSize: MainAxisSize.min, children: rows));
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.item);

  final PdTileItem item;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: item.onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: PdSize.tile,
            height: PdSize.tile,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: PdColors.highest,
              borderRadius: BorderRadius.circular(PdRadius.r18),
            ),
            child: Icon(item.icon, size: 26, color: PdColors.onPc),
          ),
          const SizedBox(height: PdSpace.s8),
          Text(item.label, textAlign: TextAlign.center, style: PdText.where.copyWith(color: PdColors.text)),
        ],
      ),
    );
  }
}

// Popup menu (⋮), dialogs (tablet .dialog, confirm dialog, the Android
// permission dialog from P0) and helpers that open them as routes.
//
// Mockup CSS: .menu, .menu div, .menu hr, .menu .red, .dialog, .dialog h3,
// .sysdlg, .sysdlg h4, .sysdlg .sb, .sysdlg .sb.p.
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import 'buttons.dart';
import 'common.dart';
import 'sheet.dart';

/// One entry of a [PdMenu]: an item or a divider.
class PdMenuEntry {
  const PdMenuEntry.item({
    required this.icon,
    required this.label,
    this.danger = false,
    this.onTap,
  }) : divider = false;

  const PdMenuEntry.divider()
      : icon = null,
        label = '',
        danger = false,
        onTap = null,
        divider = true;

  final IconData? icon;
  final String label;

  /// `.menu .red`: --danger text and icon.
  final bool danger;
  final VoidCallback? onTap;
  final bool divider;
}

/// `.menu`: 230px popup on --high, radius 6, 44px items with a 20px muted
/// icon, `hr` dividers with 6px margins.
class PdMenu extends StatelessWidget {
  const PdMenu({super.key, required this.entries, this.width = PdSize.menuWidth, this.onItemTap});

  final List<PdMenuEntry> entries;
  final double width;

  /// Called before the entry's own onTap (used by [showPdMenu] to close).
  final VoidCallback? onItemTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(vertical: PdSpace.s6),
      decoration: BoxDecoration(
        color: PdColors.high,
        borderRadius: BorderRadius.circular(PdRadius.r6),
        boxShadow: const [BoxShadow(color: PdColors.shadow50, blurRadius: PdShadowBlur.css24, offset: Offset(0, 8))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final e in entries)
            if (e.divider)
              Container(
                height: 1,
                margin: const EdgeInsets.symmetric(vertical: PdSpace.s6),
                color: PdColors.border,
              )
            else
              PdTap(
                onTap: (e.onTap == null && onItemTap == null)
                    ? null
                    : () {
                        onItemTap?.call();
                        e.onTap?.call();
                      },
                child: Container(
                  height: PdSize.menuItem,
                  padding: const EdgeInsets.symmetric(horizontal: PdSpace.s14),
                  child: Row(
                    children: [
                      if (e.icon != null) ...[
                        Icon(e.icon, size: 20, color: e.danger ? PdColors.danger : PdColors.muted),
                        const SizedBox(width: PdSpace.s12),
                      ],
                      Expanded(
                        child: Text(e.label,
                            style: PdText.menuItem
                                .copyWith(color: e.danger ? PdColors.danger : PdColors.text)),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// Opens a [PdMenu] anchored by its top-right corner ([right], [top] from
/// the screen edges; the mockup's session menu is right 10, top 76 from the
/// phone screen top, status bar included).
Future<void> showPdMenu(
  BuildContext context, {
  required List<PdMenuEntry> entries,
  double right = 10,
  double top = 76,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close menu',
    barrierColor: const Color(0x00000000),
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (ctx, _, _) => Stack(
      children: [
        Positioned(
          right: right,
          top: top,
          child: PdMenu(entries: entries, onItemTap: () => Navigator.of(ctx).pop()),
        ),
      ],
    ),
    transitionBuilder: (ctx, anim, _, child) => FadeTransition(opacity: anim, child: child),
  );
}

/// Opens a [PdMenu] where the screen was held ([at], global), moved to fit.
Future<void> showPdMenuAt(BuildContext context, Offset at, List<PdMenuEntry> entries) {
  final screen = MediaQuery.sizeOf(context), pad = MediaQuery.paddingOf(context);
  final height =
      entries.fold<double>(0, (h, e) => h + (e.divider ? 1 + 2 * PdSpace.s6 : PdSize.menuItem)) + 2 * PdSpace.s6;
  double fit(double v, double lo, double hi) => v > hi ? (hi < lo ? lo : hi) : (v < lo ? lo : v);
  final left = fit(at.dx, PdSpace.s8, screen.width - PdSize.menuWidth - PdSpace.s8);
  final top = fit(at.dy, pad.top + PdSpace.s8, screen.height - pad.bottom - height - PdSpace.s8);
  return showPdMenu(context, entries: entries, right: screen.width - left - PdSize.menuWidth, top: top);
}

/// `.dialog`: tablet dialog (--elev, radius 28, padding `22px 0`, 22px
/// title with padding `0 24px 6px`). Default width 460 (T2 uses 580).
class PdDialog extends StatelessWidget {
  const PdDialog({
    super.key,
    this.title,
    required this.children,
    this.width = PdSize.dialogWidth,
  });

  final String? title;
  final List<Widget> children;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(vertical: PdSpace.s22),
      decoration: BoxDecoration(
        color: PdColors.elev,
        borderRadius: BorderRadius.circular(PdRadius.r28),
        boxShadow: const [BoxShadow(color: PdColors.shadow60, blurRadius: PdShadowBlur.css50, offset: Offset(0, 20))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(PdSpace.s24, 0, PdSpace.s24, PdSpace.s6),
              child: Text(title!, style: PdText.sheetTitle),
            ),
          ...children,
        ],
      ),
    );
  }
}

/// A button of a [PdConfirmDialog]; [value] is returned when tapped.
class PdDialogAction<T> {
  const PdDialogAction(this.label, this.value, {this.style = PdButtonStyle.outlined, this.danger = false});

  final String label;
  final T value;
  final PdButtonStyle style;

  /// Red text (e.g. "Stop session", "Don't save").
  final bool danger;
}

/// Confirm dialog built from [PdDialog]: title, muted message and full-width
/// 48px buttons (side by side for two, stacked for three: "Save / Don't
/// save / Cancel", "Keep running / Stop session").
class PdConfirmDialog<T> extends StatelessWidget {
  const PdConfirmDialog({
    super.key,
    required this.title,
    this.message,
    required this.actions,
    this.width = PdSize.dialogWidth,
    this.onAction,
  });

  final String title;
  final String? message;
  final List<PdDialogAction<T>> actions;
  final double width;

  /// Defaults to popping the route with the action value.
  final ValueChanged<T>? onAction;

  @override
  Widget build(BuildContext context) {
    void tap(T v) => onAction != null ? onAction!(v) : Navigator.of(context).pop(v);
    final buttons = [
      for (final a in actions)
        PdButton(
          a.label,
          style: a.style,
          size: PdButtonSize.large,
          expand: true,
          foreground: a.danger ? PdColors.danger : null,
          onPressed: () => tap(a.value),
        ),
    ];
    return PdDialog(
      title: title,
      width: width,
      children: [
        if (message != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24),
            child: Text(message!, style: PdText.sheetSub.copyWith(height: PdLineHeight.preview)),
          ),
        PdFullButtons(row: actions.length <= 2, children: buttons),
      ],
    );
  }
}

/// Shows any dialog widget centred over the mockup scrim.
Future<T?> showPdDialog<T>(BuildContext context, WidgetBuilder builder,
    {bool dismissible = true}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: 'Close',
    barrierColor: PdColors.scrim,
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (ctx, _, _) => Center(
      child: Material(
        type: MaterialType.transparency,
        textStyle: PdText.body,
        child: builder(ctx),
      ),
    ),
    transitionBuilder: (ctx, anim, _, child) => FadeTransition(opacity: anim, child: child),
  );
}

/// Shows a [PdConfirmDialog] and returns the tapped action's value.
Future<T?> showPdConfirm<T>(
  BuildContext context, {
  required String title,
  String? message,
  required List<PdDialogAction<T>> actions,
  double width = PdSize.dialogWidth,
}) {
  return showPdDialog<T>(
    context,
    (ctx) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(ctx).width - 2 * PdSpace.s24),
      child: PdConfirmDialog<T>(title: title, message: message, actions: actions, width: width),
    ),
  );
}

/// One `.sysdlg .sb` button.
class PdSystemDialogButton {
  const PdSystemDialogButton(this.label, {this.primary = false, this.onTap});

  final String label;

  /// `.sb.p`: --primary fill.
  final bool primary;
  final VoidCallback? onTap;
}

/// `.sysdlg`: the Android-style permission dialog (P0). #2a2f36, radius
/// 28, centred 26px icon, 20px title (line height 1.35) and 44px pill
/// buttons. Place with `Positioned(left: 24, right: 24, top: 210)`.
class PdSystemDialog extends StatelessWidget {
  const PdSystemDialog({
    super.key,
    required this.icon,
    required this.title,
    required this.buttons,
  });

  final IconData icon;

  /// Title runs; use a semibold [TextSpan] for the app name.
  final List<InlineSpan> title;
  final List<PdSystemDialogButton> buttons;

  @override
  Widget build(BuildContext context) {
    final titleStyle = PdText.body.copyWith(fontSize: PdFontSize.s20, height: PdLineHeight.dialogTitle);
    return Container(
      padding: const EdgeInsets.fromLTRB(PdSpace.s22, PdSpace.s24, PdSpace.s22, PdSpace.s18),
      decoration: BoxDecoration(
        color: PdColors.sysDialog,
        borderRadius: BorderRadius.circular(PdRadius.r28),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The inline svg sits on the text baseline: its line box is the
          // icon plus the strut descent (29px in the reference).
          SizedBox(
            height: 29,
            child: Align(
              alignment: Alignment.topCenter,
              child: Icon(icon, size: 26, color: PdColors.onPc),
            ),
          ),
          const SizedBox(height: PdSpace.s12),
          Text.rich(TextSpan(style: titleStyle, children: title),
              style: titleStyle, textAlign: TextAlign.center),
          const SizedBox(height: PdSpace.s20),
          for (var i = 0; i < buttons.length; i++) ...[
            if (i > 0) const SizedBox(height: PdSpace.s8),
            PdTap(
              onTap: buttons[i].onTap,
              radius: PdSize.sysDialogButton / 2,
              child: Container(
                height: PdSize.sysDialogButton,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: buttons[i].primary ? PdColors.primary : PdColors.highest,
                  borderRadius: BorderRadius.circular(PdSize.sysDialogButton / 2),
                ),
                child: Text(buttons[i].label,
                    style: PdText.menuItem.copyWith(
                        fontWeight: FontWeight.w500,
                        color: buttons[i].primary ? PdColors.onPrimary : PdColors.onPc)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

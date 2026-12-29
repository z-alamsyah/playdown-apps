// Small helpers shared by the phone_c screens (P6 P7 P7b P7c P8 P9).
// Owner: phone_c screen builder.

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/tokens.dart';

/// Route locations (same strings as `Routes` in lib/app/router.dart). Kept
/// here so phone_c files do not import the router, which imports every
/// screen group (a broken file in another group would break our tests).
abstract final class PcRoutes {
  static const welcome = '/welcome';
  static const sessions = '/';
  static String session(String id) => '/session/$id';
  static const computers = '/computers';
  static String computer(String id, {bool meters = false}) =>
      '/computers/$id${meters ? '?tab=meters' : ''}';
  static String files(String folderId, {String? path}) =>
      '/files/$folderId${path == null ? '' : '?path=${Uri.encodeQueryComponent(path)}'}';
  static String edit(String folderId, String path) =>
      '/files/$folderId/edit?path=${Uri.encodeQueryComponent(path)}';
  static const settings = '/settings';
}

/// Pushes [location] when a router is present (golden tests have none).
void pcPush(BuildContext context, String location) =>
    GoRouter.maybeOf(context)?.push(location);

/// Back arrow: pops the route, or goes to [fallback] when there is nothing
/// to pop (deep link / cold start on this screen).
void pcBack(BuildContext context, String fallback) {
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    Navigator.maybeOf(context)?.maybePop();
    return;
  }
  if (router.canPop()) {
    router.pop();
  } else {
    router.go(fallback);
  }
}

/// Phone page body: --bg background, content starts under the status bar and
/// ends above the system's buttons or gesture handle (nothing scrolls behind
/// them: they are see-through).
/// [overlays] are stacked over the whole screen (scrims, sheets, menus).
class PcPage extends StatelessWidget {
  const PcPage({
    super.key,
    required this.content,
    this.overlays = const [],
  });

  /// Column content under the status bar (use Expanded for the scroller).
  final List<Widget> content;
  final List<Widget> overlays;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return PcSurface(
      color: PdColors.bg,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: pad.top),
              ...content,
              SizedBox(height: pad.bottom),
            ],
          ),
          ...overlays,
        ],
      ),
    );
  }
}

/// A Material (ink + text field host) whose default text style has no
/// line height. A bare Material uses the theme's bodyMedium, whose M3
/// default height (1.43) leaks into every Text that sets no height; CSS
/// `line-height: normal` is the font's own height, so reset it here.
class PcSurface extends StatelessWidget {
  const PcSurface({super.key, required this.child, this.color});

  final Widget child;

  /// null = transparent.
  final Color? color;

  @override
  Widget build(BuildContext context) => Material(
    type: color == null ? MaterialType.transparency : MaterialType.canvas,
    color: color,
    child: DefaultTextStyle(style: PdText.body, child: child),
  );
}

/// Tap target that does not add a Material of its own (see [PcSurface]);
/// the ripple uses the nearest [PcSurface].
class PcTap extends StatelessWidget {
  const PcTap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius = 0,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (onTap == null && onLongPress == null) return child;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(radius),
      child: child,
    );
  }
}

/// Line height of CSS `line-height: normal` in the reference renders
/// (Chrome, San Francisco): ascent and descent are each rounded to whole
/// pixels, so e.g. 15.5px text has a 19px line where Roboto gives 18px.
double pcCssLine(double fontSize) =>
    (fontSize * .952).roundToDouble() + (fontSize * .241).roundToDouble();

/// [style] with the reference's `line-height: normal` (see [pcCssLine]).
TextStyle pcCss(TextStyle style) {
  final fs = style.fontSize ?? 15;
  return style.copyWith(height: pcCssLine(fs) / fs);
}

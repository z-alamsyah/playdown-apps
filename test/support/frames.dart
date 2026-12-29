// Device frames for golden tests, reproducing design/mockup.html:
//
//   .phone  360x760, border 8px #20252c, radius 34 (inner 26), bg --bg
//   .tablet 1180x720, border 10px #20252c, radius 26 (inner 16)
//   .status 30px tall, padding 0 20px (tablet 0 24px), clock left, ▼ ◢ ▮ right
//   .gesture 18px tall, bar 108x4 r2 #c9d1d9 at 0.7 (phone only)
//
// The app content fills the whole screen area (inside the bezel) and gets a
// MediaQuery with that size and padding top 30 (status bar) / bottom 18
// (gesture bar, phone only). The clock/glyphs and the gesture bar are painted
// ON TOP of the app, like a real system bar. Where the mockup's scrim covers
// the status bar (sheets/dialogs), pass statusScrim so the glyphs are dimmed
// the same way.
//
// Owner: foundation.

import 'package:material_ui/material_ui.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';

import 'frame_glyphs.dart';

class FrameMetrics {
  const FrameMetrics({
    required this.size,
    required this.bezel,
    required this.radius,
    required this.statusPadding,
    required this.gestureBar,
  });

  final Size size;
  final double bezel;
  final double radius;
  final double statusPadding;
  final bool gestureBar;

  Size get screen => Size(size.width - 2 * bezel, size.height - 2 * bezel);
  double get innerRadius => radius - bezel;
  EdgeInsets get padding => EdgeInsets.only(
        top: PdSize.statusBar,
        bottom: gestureBar ? PdSize.gestureBar : 0,
      );

  MediaQueryData mediaQuery() => MediaQueryData(
        size: screen,
        devicePixelRatio: 1,
        padding: padding,
        viewPadding: padding,
        textScaler: TextScaler.noScaling,
        platformBrightness: Brightness.dark,
      );

  static const phone = FrameMetrics(
    size: Size(PdSize.phoneWidth, PdSize.phoneHeight),
    bezel: PdSize.phoneBezel,
    radius: PdRadius.r34,
    statusPadding: 20,
    gestureBar: true,
  );

  static const tablet = FrameMetrics(
    size: Size(PdSize.tabletWidth, PdSize.tabletHeight),
    bezel: PdSize.tabletBezel,
    radius: PdRadius.r26,
    statusPadding: 24,
    gestureBar: false,
  );
}

/// Phone frame (360x760). [child] gets a 344x744 MediaQuery.
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.child, this.time = '14:04', this.statusScrim = 0});

  final Widget child;
  final String time;
  final double statusScrim;

  @override
  Widget build(BuildContext context) =>
      DeviceFrame(metrics: FrameMetrics.phone, time: time, statusScrim: statusScrim, child: child);
}

/// Tablet frame (1180x720). [child] gets a 1160x700 MediaQuery.
class TabletFrame extends StatelessWidget {
  const TabletFrame({super.key, required this.child, this.time = '14:04', this.statusScrim = 0});

  final Widget child;
  final String time;
  final double statusScrim;

  @override
  Widget build(BuildContext context) =>
      DeviceFrame(metrics: FrameMetrics.tablet, time: time, statusScrim: statusScrim, child: child);
}

class DeviceFrame extends StatelessWidget {
  const DeviceFrame({
    super.key,
    required this.metrics,
    required this.child,
    required this.time,
    required this.statusScrim,
  });

  final FrameMetrics metrics;
  final Widget child;
  final String time;
  final double statusScrim;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox.fromSize(
        size: m.size,
        child: Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: PdColors.page)),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: PdColors.bezel,
                  borderRadius: BorderRadius.circular(m.radius),
                ),
              ),
            ),
            Positioned(
              left: m.bezel,
              top: m.bezel,
              width: m.screen.width,
              height: m.screen.height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(m.innerRadius),
                child: Stack(
                  children: [
                    const Positioned.fill(child: ColoredBox(color: PdColors.bg)),
                    Positioned.fill(
                      child: MediaQuery(data: m.mediaQuery(), child: child),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      right: 0,
                      height: PdSize.statusBar,
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _StatusBarPainter(
                            time: time,
                            padding: m.statusPadding,
                            color: Color.lerp(PdColors.text, const Color(0xFF000000), statusScrim)!,
                          ),
                        ),
                      ),
                    ),
                    if (m.gestureBar)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: PdSize.gestureBar,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              width: 108,
                              height: 4,
                              decoration: BoxDecoration(
                                color: PdColors.gestureBar.withValues(alpha: .7),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBarPainter extends CustomPainter {
  _StatusBarPainter({required this.time, required this.padding, required this.color});

  final String time;
  final double padding;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final clock = clockGlyphs[time];
    if (clock != null) {
      clock.paint(canvas, Offset(padding + clock.dx, clock.dy.toDouble()), color);
    } else {
      // Not one of the mockup clocks: draw it as text in the same place.
      final tp = TextPainter(
        text: TextSpan(text: time, style: PdText.statusBar.copyWith(color: color)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(padding, (size.height - tp.height) / 2));
    }
    statusRight.paint(
      canvas,
      Offset(size.width - padding + statusRight.dx, statusRight.dy.toDouble()),
      color,
    );
  }

  @override
  bool shouldRepaint(_StatusBarPainter old) =>
      old.time != time || old.padding != padding || old.color != color;
}

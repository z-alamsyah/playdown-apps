// Browser-like line boxes and pixel snapping.
//
// The mockup is laid out by Chrome: fractional line boxes (14.5px × 1.5 =
// 21.75px per line, a 13px table cell is 19.5px) and edges snapped to device
// pixels when painted. Flutter's text engine rounds every line box to whole
// pixels (21.75 → 22, 19.5 → 20), so a chat drifts a few pixels against the
// reference (5 table rows = +2.5px). Two small render objects fix that:
//
//   CssText  – reports the exact CSS height of a paragraph (lines × the real
//              line height) instead of the rounded one.
//   SnapBox  – paints its decoration and child snapped to device pixels, the
//              way the browser paints fractional layout positions. Use it for
//              every block that has a background or border.

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../features/settings/theme/themed_color.dart' show PdPaletteRuntime;

/// Wraps a [Text]/[RichText] whose style has an explicit line height and
/// sizes it to `lines × lineHeight` (CSS) instead of the engine's
/// `lines × round(lineHeight)`.
class CssText extends SingleChildRenderObjectWidget {
  const CssText({super.key, required this.lineHeight, required Widget super.child});

  /// Exact line box height in logical px (fontSize × line-height factor).
  final double lineHeight;

  /// Wraps [text] when [style] has a line-height factor, otherwise returns it.
  static Widget wrap(TextStyle style, Widget text) {
    final h = style.height, f = style.fontSize;
    if (h == null || f == null) return text;
    final lh = h * f;
    if (lh == lh.roundToDouble()) return text;
    return CssText(lineHeight: lh, child: text);
  }

  @override
  RenderObject createRenderObject(BuildContext context) => RenderCssText(lineHeight);

  @override
  void updateRenderObject(BuildContext context, RenderCssText renderObject) {
    renderObject.lineHeight = lineHeight;
  }
}

class RenderCssText extends RenderProxyBox {
  RenderCssText(this._lineHeight);

  double _lineHeight;
  set lineHeight(double v) {
    if (v == _lineHeight) return;
    _lineHeight = v;
    markNeedsLayout();
  }

  /// The engine sometimes rounds each line box (a plain [Text]) and sometimes
  /// does not (spans under a root style). Only correct a height that is an
  /// exact multiple of the rounded line height; anything else (already exact,
  /// or a line made taller by an inline widget) is kept.
  double _exact(double engineHeight) {
    final rounded = _lineHeight.roundToDouble();
    if (rounded <= 0 || engineHeight <= 0 || rounded == _lineHeight) return engineHeight;
    final lines = math.max(1, (engineHeight / rounded).round());
    if ((engineHeight - lines * rounded).abs() > 0.01) return engineHeight;
    if ((engineHeight - lines * _lineHeight).abs() < 0.01) return engineHeight;
    return math.max(0, engineHeight + lines * (_lineHeight - rounded));
  }

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    c.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(Size(c.size.width, _exact(c.size.height)));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final c = child;
    if (c == null) return constraints.smallest;
    final s = c.getDryLayout(constraints);
    return constraints.constrain(Size(s.width, _exact(s.height)));
  }

  @override
  double computeMinIntrinsicHeight(double width) => _exact(super.computeMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) => _exact(super.computeMaxIntrinsicHeight(width));
}

/// Paints [decoration] and [child] snapped to device pixels. [padding] is
/// added inside the decoration's own padding (border widths), like
/// [Container] does.
class SnapBox extends StatelessWidget {
  const SnapBox({super.key, this.decoration, this.padding = EdgeInsets.zero, this.child});

  final BoxDecoration? decoration;
  final EdgeInsetsGeometry padding;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final pad = decoration == null ? padding : padding.add(decoration!.padding);
    return _SnapPaint(
      decoration: decoration,
      dpr: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1,
      child: pad == EdgeInsets.zero ? child : Padding(padding: pad, child: child),
    );
  }
}

class _SnapPaint extends SingleChildRenderObjectWidget {
  const _SnapPaint({this.decoration, required this.dpr, super.child});

  final Decoration? decoration;
  final double dpr;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSnap(decoration, dpr, createLocalImageConfiguration(context));

  @override
  void updateRenderObject(BuildContext context, _RenderSnap r) {
    r
      ..decoration = decoration
      ..dpr = dpr
      ..configuration = createLocalImageConfiguration(context);
  }
}

class _RenderSnap extends RenderProxyBox {
  _RenderSnap(this._decoration, this._dpr, this.configuration);

  Decoration? _decoration;
  double _dpr;
  ImageConfiguration configuration;
  BoxPainter? _painter;

  /// The palette [_painter] was made with: it keeps the colours it read.
  int _palette = 0;

  set decoration(Decoration? v) {
    if (v == _decoration) return;
    _painter?.dispose();
    _painter = null;
    _decoration = v;
    markNeedsPaint();
  }

  set dpr(double v) {
    if (v == _dpr) return;
    _dpr = v;
    markNeedsPaint();
  }

  double _s(double v) => (v * _dpr).roundToDouble() / _dpr;

  @override
  void detach() {
    _painter?.dispose();
    _painter = null;
    super.detach();
  }

  @override
  void dispose() {
    _painter?.dispose();
    _painter = null;
    super.dispose();
  }

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    c.layout(constraints, parentUsesSize: true);
    size = c.size;
  }

  // Browser snapping rounds each box from its own layout position. Painting a
  // child at the snapped offset shifts its whole subtree, so nested SnapBoxes
  // subtract the shift of their ancestors first. Paint is synchronous and
  // depth-first, so a static is enough; it is keyed by the PaintingContext so
  // a child layer (repaint boundary) starts from zero.
  static Offset _shift = Offset.zero;
  static PaintingContext? _shiftContext;

  @override
  void paint(PaintingContext context, Offset offset) {
    final inherited = identical(context, _shiftContext) ? _shift : Offset.zero;
    final layout = offset - inherited;
    final tl = Offset(_s(layout.dx), _s(layout.dy));
    final d = _decoration;
    if (d != null) {
      final br = Offset(_s(layout.dx + size.width), _s(layout.dy + size.height));
      if (_palette != PdPaletteRuntime.revision) {
        _palette = PdPaletteRuntime.revision;
        _painter?.dispose();
        _painter = null;
      }
      _painter ??= d.createBoxPainter(markNeedsPaint);
      _painter!.paint(context.canvas, tl, configuration.copyWith(size: Size(br.dx - tl.dx, br.dy - tl.dy)));
    }
    final c = child;
    if (c == null) return;
    final savedShift = _shift, savedContext = _shiftContext;
    _shift = tl - layout;
    _shiftContext = context;
    context.paintChild(c, tl);
    _shift = savedShift;
    _shiftContext = savedContext;
  }
}
